#!/usr/bin/env bash
set -euo pipefail
umask 077

source_dir=${1:?Pass the unpacked release directory}
revision=$(cat "$source_dir/revision")
email=$(cat "$source_dir/acme-email")
[[ $revision =~ ^[a-f0-9]{40}$ ]]
acme_contact=(--register-unsafely-without-email)
if [[ -n $email ]]; then
  [[ $email =~ ^[^[:space:]@]+@[^[:space:]@]+$ ]]
  acme_contact=(--email "$email")
fi

for tool in docker nginx systemctl certbot curl flock; do
  command -v "$tool" >/dev/null
done
systemctl is-active --quiet nginx
docker compose version >/dev/null
install -d -m 0755 /opt/mastercheck
install -d -m 0700 /opt/mastercheck/releases
exec 9>/opt/mastercheck/deploy.lock
flock -n 9

public=mastercxhek.89.126.192.185.sslip.io
admin=mastercheck-admin.89.126.192.185.sslip.io
marker='# Managed by MasterCheck deployment'
prior=$(mktemp)
nginx_config=$(mktemp)
changed=0
had_vhost=0
probe=
cleanup() {
  local result=$?
  trap - EXIT
  if [[ $result != 0 && $changed == 1 ]]; then
    if [[ $had_vhost == 1 ]]; then install -m 0644 "$prior" "$vhost"; else rm -f -- "$vhost"; fi
    nginx -t && systemctl reload nginx || true
  fi
  if [[ -n $probe ]]; then rm -f -- "$probe"; fi
  rm -f -- "$prior" "$nginx_config"
  exit "$result"
}
trap cleanup EXIT

nginx -T > "$nginx_config"
if grep -Eq '^[[:space:]]*include[[:space:]]+/etc/nginx/conf\.d/\*\.conf[[:space:]]*;' "$nginx_config"; then
  vhost=/etc/nginx/conf.d/mastercheck-sslip.conf
elif grep -Eq '^[[:space:]]*include[[:space:]]+/etc/nginx/sites-enabled/\*([.]conf)?[[:space:]]*;' "$nginx_config"; then
  vhost=/etc/nginx/sites-enabled/mastercheck-sslip.conf
else
  echo 'Nginx has no supported include directory for a dedicated MasterCheck configuration.' >&2
  exit 1
fi

if [[ -e $vhost || -L $vhost ]]; then
  [[ -f $vhost && ! -L $vhost ]] && grep -Fxq "$marker" "$vhost" || {
    echo 'Refusing to replace an unmanaged Nginx configuration.' >&2
    exit 1
  }
  cp -- "$vhost" "$prior"
  had_vhost=1
fi
if awk -v owned="# configuration file $vhost:" -v public="$public" -v admin="$admin" '
  /^# configuration file / { ours = ($0 == owned) }
  !ours && /^[[:space:]]*server_name[[:space:]]/ && (index($0, public) || index($0, admin)) { found=1 }
  END { exit !found }
' "$nginx_config"; then
  echo 'The MasterCheck hostnames already belong to another Nginx configuration.' >&2
  exit 1
fi

release=$(mktemp -d "/opt/mastercheck/releases/$revision.XXXXXX")
cp -a -- "$source_dir/apps" "$source_dir/console" "$source_dir/contracts" "$source_dir/deploy" "$release/"
install -d -m 0700 /etc/mastercheck
provider_env=/etc/mastercheck/provider.env
if [[ ! -e $provider_env ]]; then
  (
    set -o noclobber
    printf 'MASTERCHECK_DB_PASSWORD=%s\nMASTERCHECK_AUTH_ENABLED=false\n' "$(openssl rand -hex 32)" > "$provider_env"
  )
fi
export MASTERCHECK_HOST_PORT=18790 MASTERCHECK_PUBLIC_TRIAL=true
cd "$release"
compose=(docker compose -p mastercheck-prod --env-file "$provider_env"
  -f deploy/staging/compose.yaml -f deploy/staging/compose.provider-auth.yaml)
if [[ -f /etc/mastercheck/firebase-service-account.json ]]; then
  compose+=(-f deploy/production/compose.firebase.yaml)
fi
"${compose[@]}" up -d --build --wait
curl --noproxy '*' -fsS http://127.0.0.1:18790/health >/dev/null

challenge_dir=/var/www/mastercheck-acme/.well-known/acme-challenge
install -d -m 0755 /var/www/mastercheck-acme /var/www/mastercheck-acme/.well-known "$challenge_dir"
probe=$(mktemp "$challenge_dir/mastercheck.XXXXXX")
printf '%s' mastercheck-acme-probe > "$probe"
chmod 0644 "$probe"
publish_vhost() {
  local candidate
  candidate=$(mktemp "${vhost%/*}/.mastercheck.XXXXXX")
  cat > "$candidate"
  chmod 0644 "$candidate"
  mv -- "$candidate" "$vhost"
  changed=1
  nginx -t
  nginx -T 2>/dev/null | grep -Fx "# configuration file $vhost:" >/dev/null
  systemctl reload nginx
}
{
  printf '%s\n' "$marker"
  if [[ $had_vhost == 1 ]]; then
    tail -n +2 "$prior"
  else
    awk '1; /^}$/ {exit}' deploy/production/mastercheck-nginx.conf
  fi
} > "$nginx_config"
publish_vhost < "$nginx_config"
for host in "$public" "$admin"; do
  [[ $(curl --noproxy '*' -fsS --retry 5 --retry-all-errors --retry-delay 1 --resolve "$host:80:127.0.0.1" "http://$host/.well-known/acme-challenge/${probe##*/}") == mastercheck-acme-probe ]]
done

certbot certonly --non-interactive --agree-tos "${acme_contact[@]}" --keep-until-expiring \
  --webroot -w /var/www/mastercheck-acme --cert-name mastercheck-sslip -d "$public" -d "$admin" \
  --deploy-hook 'nginx -t && systemctl reload nginx'
{
  printf '%s\n' "$marker"
  cat deploy/production/mastercheck-nginx.conf
} > "$nginx_config"
publish_vhost < "$nginx_config"
curl --noproxy '*' -fsS --retry 5 --retry-all-errors --retry-delay 1 --resolve "$public:443:127.0.0.1" "https://$public/mobile/" >/dev/null
curl --noproxy '*' -fsS --retry 5 --retry-all-errors --retry-delay 1 --resolve "$admin:443:127.0.0.1" "https://$admin/console/provider-auth.html" >/dev/null
ln -sfn -- "$release" /opt/mastercheck/current
