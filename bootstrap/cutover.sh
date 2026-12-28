#!/usr/bin/env bash
# Helps with the cutover. Run it in Google Cloud Shell.
#
# Usage: bash bootstrap/cutover.sh check       is everything ready? (changes nothing)
#        bash bootstrap/cutover.sh dns         points app and db to Google Cloud, after both servers are cut over
#        bash bootstrap/cutover.sh verify      asks the new web server where each tier runs (changes nothing)
#        bash bootstrap/cutover.sh dns-remove  deletes the two names (clean-up)

set -euo pipefail

export CLOUDSDK_CORE_PROJECT="aws-to-gcp-mig"
REGION="asia-south1"
ZONE="${REGION}-a"
DNS_ZONE="mig-internal"
DOMAIN="shopdemo.internal"
JOB="orders-to-cloudsql"

stop() { echo "STOPPED: $1" >&2; exit 1; }

# Creates a name, or changes it if it already exists.
set_name() {
  local action=create
  if [ -n "$(gcloud dns record-sets list --zone="$DNS_ZONE" --name="$1.${DOMAIN}." --type=A --format='value(name)')" ]; then action=update; fi
  gcloud dns record-sets "$action" "$1.${DOMAIN}." --zone="$DNS_ZONE" --type=A --ttl=30 --rrdatas="$2" --quiet >/dev/null
  echo "    $1.${DOMAIN} -> $2"
}

case "${1:-}" in
  check)
    ready=yes
    note() { echo "    $1: $2  $3"; [ "$3" = OK ] || ready=no; }
    job="$(gcloud database-migration migration-jobs describe "$JOB" --region="$REGION" --format='value(state,phase)' | tr '\t' ' ')"
    note "Database copy" "$job" "$([ "$job" = "RUNNING CDC" ] && echo OK || echo "expected RUNNING CDC")"
    up="$(gcloud compute vpn-tunnels list --filter="name~^mig-aws-tunnel AND status=ESTABLISHED" --format='value(name)' | wc -l)"
    note "VPN tunnels up" "$up of 4" "$([ "$up" -eq 4 ] && echo OK || echo "expected 4")"
    source="$(bash "$(dirname "$0")/m2vm-aws.sh" status 2>/dev/null | awk '/^State:/ {print $2}' || true)"
    note "AWS server copy" "${source:-not found}" "$([ "$source" = ACTIVE ] && echo OK || echo "run: bash bootstrap/m2vm-aws.sh renew <aws-account>")"
    old="$(gcloud compute instances list --filter="name=(mig-web mig-app)" --format='value(name)' | wc -l)"
    note "Names mig-web and mig-app" "$old in use" "$([ "$old" -eq 0 ] && echo OK || echo "delete the test clones first")"
    echo
    [ "$ready" = yes ] || stop "Not ready. See the lines without OK."
    echo "READY FOR CUTOVER"
    ;;

  dns)
    app="$(gcloud compute instances describe mig-app --zone="$ZONE" --format='value(networkInterfaces[0].networkIP)' 2>/dev/null || true)"
    [[ "$app" == 10.50.1.* ]] || stop "mig-app was not found. Finish the cut-over of src-app first."
    db="$(gcloud compute addresses describe mig-orders-endpoint --region="$REGION" --format='value(address)' 2>/dev/null || true)"
    [[ "$db" == 10.50.2.* ]] || stop "The address of Cloud SQL was not found."
    set_name app "$app"
    set_name db "$db"
    echo "DNS COMPLETE"
    ;;

  verify)
    out="$(gcloud compute ssh mig-web --zone="$ZONE" --tunnel-through-iap --quiet \
      --command="curl -s -m 10 localhost/web-info.json; echo; curl -s -m 60 localhost/api/status" 2>/dev/null)" || stop "Could not sign in to mig-web. Wait two minutes and try again."
    jq -rs '"    Web tier:   \(.[0].cloud)  (\(.[0].host))", (.[1] | if .error then "    App tier:   \(.error)" else "    App tier:   \(.app_cloud)  (\(.app_host))", "    Database:   \(.db_cloud)  PostgreSQL \(.db_version)", "    Orders:     \(.orders)  Last order: \(.last_order)" end)' <<<"$out" 2>/dev/null \
      || stop "The app tier did not answer properly. Windows may still be starting. Wait two minutes and try again."
    jq -es '.[0].cloud == "Google Cloud" and .[1].app_cloud == "Google Cloud" and (.[1].db_cloud // "" | startswith("Google Cloud"))' <<<"$out" >/dev/null \
      || stop "Not every tier runs on Google Cloud yet."
    echo "ALL THREE TIERS RUN ON GOOGLE CLOUD"
    ;;

  dns-remove)
    for name in app db; do
      gcloud dns record-sets delete "${name}.${DOMAIN}." --zone="$DNS_ZONE" --type=A --quiet >/dev/null 2>&1 && echo "    deleted ${name}.${DOMAIN}" || echo "    ${name}.${DOMAIN} was not there"
    done
    ;;

  *) sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
