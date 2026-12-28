#!/usr/bin/env bash
# Prepares the database copy from RDS to Cloud SQL. Run it in Google Cloud Shell.
# Passwords are created here, kept in Secret Manager, and never printed.
#
# Usage: bash bootstrap/database.sh login    creates the migration password and prints the command for src-app
#        bash bootstrap/database.sh connect  links Cloud SQL to the VPN, sets the postgres password
#                                            and creates the source connection profile
#        bash bootstrap/database.sh status   shows the instance, the profile and the migration jobs

set -euo pipefail

PROJECT_ID="aws-to-gcp-mig"
REGION="asia-south1"
AWS_REGION="ap-south-1"
INSTANCE="mig-orders"
ATTACHMENT="projects/${PROJECT_ID}/regions/${REGION}/networkAttachments/mig-dms-attachment"
PROFILE="aws-rds-orders"
DB_USER="dms_migration"
RAW="https://raw.githubusercontent.com/bikram-singh/aws-to-gcp-migration/main/app/db/prepare-source.ps1"
DMS="https://datamigration.googleapis.com/v1"
export CLOUDSDK_CORE_PROJECT="$PROJECT_ID"

stop() { echo "STOPPED: $1" >&2; exit 1; }

# Calls a Google API as you. The request body, if any, comes from standard input.
google() {
  local method="$1" url="$2" body=()
  [ "$method" = GET ] || body=(--data @-)
  curl -sS -X "$method" "$url" -H @<(printf 'Authorization: Bearer %s' "$(gcloud auth print-access-token)") \
    -H "x-goog-user-project: ${PROJECT_ID}" -H "Content-Type: application/json" "${body[@]}"
}

# Turns a Google error into readable lines, with the field that caused it.
explain() {
  jq -r '.error | .message // "no details", (.details[]? | (.fieldViolations[]? | "  field \(.field): \(.description)"), (select(.reason) | "  reason: \(.reason) \(.metadata // {} | tojson)"), (select(.message) | "  \(.message)"))'
}

# Creates a secret with a new random password, only if it does not exist yet.
new_secret() {
  if ! gcloud secrets describe "$1" >/dev/null 2>&1; then
    openssl rand -hex 24 | tr -d '\n' \
      | gcloud secrets create "$1" --replication-policy=user-managed --locations="$REGION" --data-file=- --quiet >/dev/null 2>&1 \
      || stop "Could not create the secret $1"
  fi
}
secret() { gcloud secrets versions access latest --secret="$1"; }
source_state() { gcloud storage cat "gs://${PROJECT_ID}-tfstate/aws-source/default.tfstate"; }

case "${1:-}" in
  login)
    new_secret dms-source-password
    arn="$(source_state | jq -r '[.resources[] | select(.type == "aws_db_instance") | .instances[0].attributes.master_user_secret[0].secret_arn][0] // empty')"
    [ -n "$arn" ] || stop "The database was not found. Is aws-source running?"
    # PostgreSQL stores this check value instead of the password. The password cannot be worked out from it.
    verifier="$(secret dms-source-password | python3 -c '
import base64, hashlib, hmac, os, sys
password, salt, rounds = sys.stdin.buffer.read(), os.urandom(16), 4096
salted = hashlib.pbkdf2_hmac("sha256", password, salt, rounds)
stored = hashlib.sha256(hmac.new(salted, b"Client Key", hashlib.sha256).digest()).digest()
server = hmac.new(salted, b"Server Key", hashlib.sha256).digest()
b64 = lambda value: base64.b64encode(value).decode()
print(f"SCRAM-SHA-256${rounds}:{b64(salt)}${b64(stored)}:{b64(server)}")')"
    echo "Run these three lines on src-app (Session Manager):"
    echo
    echo "[Net.ServicePointManager]::SecurityProtocol = 'Tls12'"
    echo "Invoke-WebRequest -UseBasicParsing '${RAW}' -OutFile C:\\setup\\prepare-source.ps1"
    echo "powershell -ExecutionPolicy Bypass -File C:\\setup\\prepare-source.ps1 -AdminSecret '${arn}' -Verifier '${verifier}'"
    echo
    echo "LOGIN READY"
    ;;

  connect)
    instance="$(gcloud sql instances describe "$INSTANCE" --format=json 2>/dev/null)" || stop "Cloud SQL ${INSTANCE} was not found. Apply gcp-database first."
    [ "$(jq -r .state <<<"$instance")" = RUNNABLE ] || stop "Cloud SQL is not ready yet: $(jq -r .state <<<"$instance")"

    echo "1/3 Link Cloud SQL to the replication subnet"
    if [ -n "$(jq -r '.settings.ipConfiguration.pscConfig.networkAttachmentUri // empty' <<<"$instance")" ]; then
      echo "    already linked"
    else
      echo "    this takes about 8 minutes"
      op="$(gcloud beta sql instances patch "$INSTANCE" --psc-network-attachment-uri="$ATTACHMENT" --async --quiet --format='value(name)' 2>/tmp/database.err)" \
        || stop "$(tail -n 5 /tmp/database.err)"
      gcloud beta sql operations wait "${op##*/}" --timeout=1800 --quiet >/dev/null 2>/tmp/database.err || stop "$(tail -n 5 /tmp/database.err)"
      linked="$(gcloud beta sql instances describe "$INSTANCE" --format=json | jq -r '.settings.ipConfiguration.pscConfig.networkAttachmentUri // empty')"
      [ -n "$linked" ] || stop "The link was not saved. Run this command again."
      echo "    linked"
    fi

    echo "2/3 Password for the postgres user"
    new_secret cloudsql-postgres-password
    secret cloudsql-postgres-password | jq -Rs '{name: "postgres", password: .}' \
      | google PUT "https://sqladmin.googleapis.com/v1/projects/${PROJECT_ID}/instances/${INSTANCE}/users?name=postgres" \
      | jq -e '.error' >/tmp/database.err && stop "$(jq -r .message /tmp/database.err)"
    echo "    set, and kept in Secret Manager as cloudsql-postgres-password"

    echo "3/3 Source connection profile"
    if gcloud database-migration connection-profiles describe "$PROFILE" --region="$REGION" >/dev/null 2>&1; then
      echo "    already there"
    else
      gcloud secrets describe dms-source-password >/dev/null 2>&1 || stop "Run the login command first."
      host="$(source_state | jq -r '.outputs.db_endpoint.value // empty')"
      [ -n "$host" ] || stop "The database address was not found."
      # The name of a private RDS database resolves to its private address.
      address="$(getent ahostsv4 "$host" | awk 'NR == 1 {print $1}')"
      [[ "$address" == 10.20.* ]] || stop "The database address is not private: ${address:-not found}"
      # The certificate authority that signs this database, so the copy checks who it talks to.
      rm -rf /tmp/rds-ca && mkdir /tmp/rds-ca
      curl -fsS "https://truststore.pki.rds.amazonaws.com/${AWS_REGION}/${AWS_REGION}-bundle.pem" \
        | awk -v dir=/tmp/rds-ca '/BEGIN CERT/ {n++} n {print > (dir "/" n ".pem")}'
      ca=""
      for file in /tmp/rds-ca/*.pem; do
        if openssl x509 -in "$file" -noout -subject | grep -q "Root CA RSA2048 G1"; then ca="$file"; fi
      done
      [ -n "$ca" ] || stop "The Amazon RDS certificate was not found."
      reply="$(jq -n --arg host "$address" --arg user "$DB_USER" --rawfile ca "$ca" --rawfile password <(secret dms-source-password) \
        '{displayName: "aws-rds-orders", state: "CREATING", postgresql: {host: $host, port: 5432, database: "postgres", username: $user, password: $password, ssl: {caCertificate: $ca}}}' \
        | google POST "${DMS}/projects/${PROJECT_ID}/locations/${REGION}/connectionProfiles?connectionProfileId=${PROFILE}&requestId=$(cat /proc/sys/kernel/random/uuid)")"
      op="$(jq -r '.name // empty' <<<"$reply")"
      [ -n "$op" ] || stop "$(explain <<<"$reply")"
      for ((n = 0; n < 60; n++)); do
        reply="$(google GET "${DMS}/${op}")"
        [ "$(jq -r '.done // false' <<<"$reply")" = true ] && break
        sleep "${POLL_SECONDS:-5}"
      done
      [ "$(jq -r '.done // false' <<<"$reply")" = true ] || stop "The profile is taking longer than usual. Run the status command later."
      ! jq -e '.error' >/dev/null <<<"$reply" || stop "$(explain <<<"$reply")"
      echo "    created: ${PROFILE}, host ${address}"
    fi
    echo
    echo "CONNECT COMPLETE"
    ;;

  status)
    gcloud beta sql instances describe "$INSTANCE" --format=json \
      | jq -r '"Cloud SQL:   \(.name)  \(.state)  \(.instanceType)\nOutbound:    \(.settings.ipConfiguration.pscConfig.networkAttachmentUri // "not linked")"'
    gcloud database-migration connection-profiles list --region="$REGION" --format="table(name.basename(),state,displayName)"
    gcloud database-migration migration-jobs list --region="$REGION" --format="table(name.basename(),state,phase,type)"
    ;;

  *) sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
