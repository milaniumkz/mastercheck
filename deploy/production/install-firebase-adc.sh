#!/usr/bin/env bash
set -euo pipefail
umask 077

if [[ $(id -u) -ne 0 ]]; then
  echo 'Run the Firebase ADC installer as root on the MasterCheck VPS.' >&2
  exit 1
fi

install -d -m 0700 /etc/mastercheck
candidate=$(mktemp /etc/mastercheck/.firebase-adc.XXXXXX)
trap 'rm -f -- "$candidate"' EXIT
cat > "$candidate"
python3 - "$candidate" <<'PY'
import json
import sys

try:
    with open(sys.argv[1], encoding="utf-8") as source:
        config = json.load(source)
    valid = (
        config.get("type") == "service_account"
        and config.get("project_id") == "milanium-mastercheck"
        and config.get("token_uri") == "https://oauth2.googleapis.com/token"
        and config.get("client_email", "").endswith("@milanium-mastercheck.iam.gserviceaccount.com")
        and config.get("private_key", "").startswith("-----BEGIN PRIVATE KEY-----")
    )
except (OSError, ValueError, AttributeError):
    valid = False
if not valid:
    sys.exit("Firebase ADC is invalid or belongs to another project.")
PY
chown 1000:1000 "$candidate"
chmod 0600 "$candidate"
mv -fT -- "$candidate" /etc/mastercheck/firebase-service-account.json
