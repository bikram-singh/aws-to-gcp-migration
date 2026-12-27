#!/usr/bin/env bash
# Connects Migrate to Virtual Machines to AWS with no access key (workload identity federation).
# A Google service account proves its identity to AWS with OIDC, and AWS returns a login that ends by itself.
# The login is passed straight to the migration service. It is never printed or saved.
# Run it in Google Cloud Shell.
#
# Usage: bash bootstrap/m2vm-aws.sh setup                 creates the Google identity and prints its number
#        bash bootstrap/m2vm-aws.sh check  <aws-account>  tests the login to AWS, changes nothing
#        bash bootstrap/m2vm-aws.sh source <aws-account>  adds AWS as a source
#        bash bootstrap/m2vm-aws.sh renew  <aws-account>  gives the source a new login for 12 hours
#        bash bootstrap/m2vm-aws.sh status                shows the source and the servers it can see

set -euo pipefail

PROJECT_ID="aws-to-gcp-mig"
GCP_REGION="asia-south1"
AWS_REGION="ap-south-1"
SA_NAME="m2vm-aws"
SA_EMAIL="${SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"
ROLE_NAME="gcp-m2vm-migration"
AUDIENCE="aws-m2vm-migration"
SOURCE_ID="aws-mumbai"
HOURS=12
API="https://vmmigration.googleapis.com/v1"
SOURCES="${API}/projects/${PROJECT_ID}/locations/${GCP_REGION}/sources"

action="${1:-}"
account="${2:-}"

stop() { echo "STOPPED: $1" >&2; exit 1; }

need_account() {
  [[ "$account" =~ ^[0-9]{12}$ ]] || stop "Add the 12-digit AWS account number, for example: bash bootstrap/m2vm-aws.sh ${action} 123456789012"
}

# Calls a Google API as you. The request body, if any, comes from standard input.
google() {
  local method="$1" url="$2" body=()
  [ "$method" = GET ] || body=(--data @-)
  curl -sS -X "$method" "$url" \
    -H @<(printf 'Authorization: Bearer %s' "$(gcloud auth print-access-token)") \
    -H "x-goog-user-project: ${PROJECT_ID}" -H "Content-Type: application/json" "${body[@]}"
}

# Prints the AWS answer as JSON. Callers must pass it on and never show it.
aws_login() {
  local token reply
  reply="$(jq -n --arg a "$AUDIENCE" '{audience: $a}' \
    | google POST "https://iamcredentials.googleapis.com/v1/projects/-/serviceAccounts/${SA_EMAIL}:generateIdToken")"
  token="$(jq -r '.token // empty' <<<"$reply")"
  [ -n "$token" ] || stop "Google did not give a token: $(jq -r '.error.message // "no details"' <<<"$reply"). If you just ran setup, wait two minutes and try again."
  reply="$(curl -sS -X POST "https://sts.${AWS_REGION}.amazonaws.com/" -H "Accept: application/json" \
    --data-urlencode "Action=AssumeRoleWithWebIdentity" --data-urlencode "Version=2011-06-15" \
    --data-urlencode "RoleArn=arn:aws:iam::${account}:role/${ROLE_NAME}" \
    --data-urlencode "RoleSessionName=migrate-to-vms" --data-urlencode "DurationSeconds=$((HOURS * 3600))" \
    --data-urlencode "WebIdentityToken@"<(printf '%s' "$token"))"
  jq -e '.AssumeRoleWithWebIdentityResponse.AssumeRoleWithWebIdentityResult.Credentials' >/dev/null 2>&1 <<<"$reply" \
    || stop "AWS refused the login: $(jq -r '.Error | "\(.Code): \(.Message)"' <<<"$reply" 2>/dev/null || echo "no details")"
  jq -c '.AssumeRoleWithWebIdentityResponse.AssumeRoleWithWebIdentityResult' <<<"$reply"
}

creds_filter='{accessKeyId: .Credentials.AccessKeyId, secretAccessKey: .Credentials.SecretAccessKey, sessionToken: .Credentials.SessionToken}'

show_login() {
  jq -r '"Signed in to AWS as: \(.AssumedRoleUser.Arn)\nThis login ends:     \(.Credentials.Expiration | if type == "number" then todate else . end)"'
}

wait_for() {
  local op="$1" reply n
  for ((n = 0; n < 60; n++)); do
    reply="$(google GET "${API}/${op}")"
    if [ "$(jq -r '.done // false' <<<"$reply")" = true ]; then
      jq -e '.error' >/dev/null <<<"$reply" && stop "$(jq -r '.error.message' <<<"$reply")"
      return 0
    fi
    sleep "${POLL_SECONDS:-5}"
  done
  stop "This is taking longer than five minutes. Run the status command later."
}

send() {
  local reply op
  reply="$(cat)"
  op="$(jq -r '.name // empty' <<<"$reply")"
  [ -n "$op" ] || stop "$(jq -r '.error.message // "The migration service gave no details"' <<<"$reply")"
  wait_for "$op"
}

status() {
  local reply
  reply="$(google GET "${SOURCES}/${SOURCE_ID}")"
  jq -e '.error' >/dev/null <<<"$reply" && stop "$(jq -r '.error.message' <<<"$reply")"
  jq -r '"Source:      \(.name | split("/") | last)\nAWS region:  \(.aws.awsRegion)\nState:       \(.aws.state // "PENDING")", (if .aws.error then "Problem:     \(.aws.error.message)" else empty end)' <<<"$reply"
  if [ "$(jq -r '.aws.state // ""' <<<"$reply")" = ACTIVE ]; then
    echo "Servers it can see:"
    google GET "${SOURCES}/${SOURCE_ID}:fetchInventory?forceRefresh=true" \
      | jq -r 'if .error then "  not ready: \(.error.message)" else ((.awsVms.details // []) | if length == 0 then "  none yet" else .[] | "  \(.displayName)  \(.vmId)  \(.powerState)  \(.osDescription // "")" end) end'
  fi
}

case "$action" in
  setup)
    gcloud services enable vmmigration.googleapis.com iamcredentials.googleapis.com --project="$PROJECT_ID" --quiet
    if ! gcloud iam service-accounts describe "$SA_EMAIL" --project="$PROJECT_ID" >/dev/null 2>&1; then
      gcloud iam service-accounts create "$SA_NAME" --project="$PROJECT_ID" --display-name="Signs in to AWS for the server migration" --quiet
      sleep "${WAIT_SECONDS:-15}"
    fi
    # It gets no role on the project. You may only ask for its identity token.
    gcloud iam service-accounts add-iam-policy-binding "$SA_EMAIL" --project="$PROJECT_ID" \
      --member="user:$(gcloud config get-value account 2>/dev/null)" --role=roles/iam.serviceAccountOpenIdTokenCreator --condition=None --quiet >/dev/null
    echo
    echo "SETUP COMPLETE"
    echo "GoogleServiceAccountId = $(gcloud iam service-accounts describe "$SA_EMAIL" --project="$PROJECT_ID" --format='value(uniqueId)')"
    ;;
  check)
    need_account
    login="$(aws_login)"
    show_login <<<"$login"
    echo "CHECK COMPLETE"
    ;;
  source)
    need_account
    login="$(aws_login)"
    show_login <<<"$login"
    jq -c --arg region "$AWS_REGION" "{description: \"EC2 servers in Mumbai\", aws: {awsRegion: \$region, inventoryTagList: [{key: \"migrate\", value: \"true\"}], accessKeyCreds: ${creds_filter}}}" <<<"$login" \
      | google POST "${SOURCES}?sourceId=${SOURCE_ID}" | send
    echo "SOURCE CREATED"
    status
    ;;
  renew)
    need_account
    login="$(aws_login)"
    show_login <<<"$login"
    jq -c --arg region "$AWS_REGION" "{aws: {awsRegion: \$region, accessKeyCreds: ${creds_filter}}}" <<<"$login" \
      | google PATCH "${SOURCES}/${SOURCE_ID}?updateMask=aws.accessKeyCreds" | send
    echo "LOGIN RENEWED"
    status
    ;;
  status) status ;;
  *) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
