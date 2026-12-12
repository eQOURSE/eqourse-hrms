#!/usr/bin/env bash
set -euo pipefail

target=${1:?Expected a full commit SHA}
mode=${2:-deploy}
[[ "$target" =~ ^[0-9a-f]{40}$ ]]
[[ "$mode" == deploy || "$mode" == rollback ]]
cd /opt/eqourse-hrms
exec 9>/run/lock/eqourse-hrms-ci.lock
flock -n 9

baseline=/etc/horilla/ci-release-baseline
image_id() { docker inspect --format '{{.Image}}' "eqourse-hrms-$1-1"; }

previous=$(git rev-parse HEAD)
web_image=$(image_id web)
scheduler_image=$(image_id scheduler)
expected="$previous $web_image $scheduler_image"
if [[ ! -r "$baseline" || "$(cat "$baseline")" != "$expected" ]]; then
    echo "Running release differs from the reconciled CI baseline; no deployment performed." >&2
    exit 1
fi
if [[ -n "$(git status --porcelain)" ]]; then
    echo "Production checkout has local changes; no deployment performed." >&2
    exit 1
fi

git fetch --tags origin refs/heads/production:refs/remotes/origin/production
git cat-file -e "$target^{commit}"
if [[ "$mode" == deploy ]]; then
    if [[ "$target" != "$(git rev-parse refs/remotes/origin/production)" ]]; then
        echo "Production has moved to a different commit; no deployment performed." >&2
        exit 1
    fi
else
    if ! git tag --points-at "$target" --list 'web-prod-*' | grep -q .; then
        echo "Rollback requires a verified production release tag." >&2
        exit 1
    fi
fi

systemctl start horilla-backup.service
test "$(systemctl show horilla-backup.service -p Result --value)" = success

scratch=$(mktemp -d)
trap 'rm -f -- "$scratch/restore.yml" "$scratch/baseline"; rmdir -- "$scratch"' EXIT
docker image tag "$web_image" eqourse-hrms-ci-rollback:web
docker image tag "$scheduler_image" eqourse-hrms-ci-rollback:scheduler
cat > "$scratch/restore.yml" <<'YAML'
services:
  web:
    image: eqourse-hrms-ci-rollback:web
  scheduler:
    image: eqourse-hrms-ci-rollback:scheduler
YAML

restore_previous() {
    local status=$?
    trap - ERR
    echo "Deployment failed. Restoring the previous web and scheduler images." >&2
    local compose=(docker compose -f docker-compose.yml -f docker-compose.prod.yml)
    if [[ -f /etc/horilla/google-oidc-client-secret ]]; then
        compose+=(-f docker-compose.oidc.yml)
    fi
    compose+=(-f "$scratch/restore.yml")
    if git checkout --detach "$previous" &&
       "${compose[@]}" stop scheduler &&
       "${compose[@]}" up -d --no-build --wait --wait-timeout 240 web &&
       "${compose[@]}" up -d --force-recreate --no-deps nginx &&
       "${compose[@]}" up -d --no-build scheduler &&
       curl -fsS --retry 3 --max-time 10 https://work.eqourse.com/health/ >/dev/null; then
        echo "Previous images restored. Database migrations were left in place." >&2
    else
        echo "CRITICAL: previous image restore failed. Inspect the host." >&2
    fi
    exit "$status"
}

trap restore_previous ERR
git checkout --detach "$target"
bash deploy/deploy.sh
curl -fsS --retry 3 --max-time 10 https://work.eqourse.com/ready/ >/dev/null
printf '%s %s %s\n' "$target" "$(image_id web)" "$(image_id scheduler)" > "$scratch/baseline"
install -m 0600 "$scratch/baseline" "$baseline"
trap - ERR
printf 'Verified production commit %s\n' "$target"
