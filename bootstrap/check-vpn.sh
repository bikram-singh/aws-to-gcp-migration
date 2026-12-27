#!/bin/bash
# Checks the private path from Google Cloud to the AWS database. Run in Cloud Shell:
#   bash bootstrap/check-vpn.sh           tunnels, BGP sessions and learned routes (changes nothing)
#   bash bootstrap/check-vpn.sh database  also starts a tiny test VM in the replication subnet,
#                                         connects to the database port, then deletes the VM
set -euo pipefail

PROJECT_ID="aws-to-gcp-mig"
REGION="asia-south1"
ZONE="${REGION}-a"
ROUTER="mig-vpn-router"
VM="vpn-path-test"
export CLOUDSDK_CORE_PROJECT="$PROJECT_ID"

stop() { echo "STOPPED: $1" >&2; exit 1; }

echo "1. Tunnels (all four should say ESTABLISHED)"
gcloud compute vpn-tunnels list --filter="name~^mig-aws-tunnel" --sort-by=name --format="table(name,status,detailedStatus)"
up="$(gcloud compute vpn-tunnels list --filter="name~^mig-aws-tunnel AND status=ESTABLISHED" --format="value(name)" | wc -l)"

status="$(gcloud compute routers get-status "$ROUTER" --region="$REGION" --format=json)"
echo
echo "2. BGP sessions (all four should say Established)"
jq -r '.result.bgpPeerStatus // [] | sort_by(.name)[] | "\(.name)  \(.state)  routes learned: \(.numLearnedRoutes // 0)"' <<<"$status"
bgp="$(jq '[.result.bgpPeerStatus // [] | .[] | select(.status == "UP")] | length' <<<"$status")"

echo
echo "3. Networks learned from AWS"
jq -r '[.result.bestRoutesForRouter // [] | .[].destRange] | unique[]' <<<"$status"

echo
echo "Tunnels up: ${up} of 4. BGP sessions up: ${bgp} of 4."
if [ "$up" -ne 4 ] || [ "$bgp" -ne 4 ]; then
  stop "Not ready yet. New tunnels can need five minutes. Wait and run this again."
fi
[ "${1:-}" = database ] || { echo "VPN CHECK COMPLETE"; exit 0; }

echo
echo "4. Database port, from the replication subnet"
host="$(gcloud storage cat "gs://${PROJECT_ID}-tfstate/aws-source/default.tfstate" | jq -r '.outputs.db_endpoint.value // empty')"
[[ "$host" =~ ^[a-z0-9.-]+\.rds\.amazonaws\.com$ ]] || stop "The database address was not found. Is aws-source running?"

script="$(mktemp)"
cleanup() {
  rm -f "$script"
  if gcloud compute instances describe "$VM" --zone="$ZONE" >/dev/null 2>&1; then
    gcloud compute instances delete "$VM" --zone="$ZONE" --quiet >/dev/null 2>&1 \
      && echo "Test VM deleted." || echo "WARNING: delete the VM ${VM} yourself." >&2
  fi
}
trap cleanup EXIT

cat > "$script" <<SCRIPT
#!/bin/bash
host="${host}"
echo "PATH-TEST address: \$(getent hosts "\$host" | awk '{print \$1}')"
for n in 1 2 3 4 5 6; do
  if timeout 5 bash -c "exec 3<>/dev/tcp/\$host/5432" 2>/dev/null; then
    echo "PATH-TEST port 5432: OPEN"
    echo "PATH-TEST certificate: \$(timeout 10 openssl s_client -starttls postgres -connect "\$host:5432" </dev/null 2>/dev/null | openssl x509 -noout -issuer 2>/dev/null)"
    echo "PATH-TEST done"
    exit 0
  fi
  sleep 5
done
echo "PATH-TEST port 5432: CLOSED"
echo "PATH-TEST done"
SCRIPT

gcloud compute instances create "$VM" --zone="$ZONE" --machine-type=e2-micro --subnet=mig-dms --no-address \
  --no-service-account --no-scopes --image-family=debian-12 --image-project=debian-cloud \
  --shielded-secure-boot --metadata-from-file=startup-script="$script" --quiet >/dev/null 2>&1 \
  || stop "The test VM could not be created."
echo "Test VM started. This takes about a minute."

for ((n = 0; n < 30; n++)); do
  out="$(gcloud compute instances get-serial-port-output "$VM" --zone="$ZONE" 2>/dev/null | grep -o 'PATH-TEST.*' || true)"
  if grep -q "PATH-TEST done" <<<"$out"; then break; fi
  sleep "${POLL_SECONDS:-6}"
done
grep -v "PATH-TEST done" <<<"$out" | sed 's/^PATH-TEST /   /' || true
grep -q "OPEN" <<<"$out" || stop "The database port did not answer."
echo "DATABASE PATH CHECK COMPLETE"
