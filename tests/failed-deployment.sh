#!/usr/bin/env bash
# Exercise the real release images and Compose dependency on disposable data.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
demo=${1:-"$root/../cicd-demo"}
stable=72d93226057e4c17541d8e29c4b0440968196dd0
candidate=653b257ef10102a05e8602c8b61f3317c0f1734a

command -v jq >/dev/null || { echo "Install jq first." >&2; exit 1; }
docker info >/dev/null
lab=$(mktemp -d "${TMPDIR:-/tmp}/catalog-drill-XXXXXXXXXX")
project=$(basename "$lab" | tr '[:upper:]' '[:lower:]')

# Never read a live project's .env or use its database credentials.
export DATABASE_URL='postgresql://catalog_app:catalog_app@db:5432/catalog?sslmode=disable'
export APP_IMAGE_TAG=$stable TEST_PROXY_CIDRS=127.0.0.1/32
compose() {
    docker compose --progress quiet --project-name "$project" --project-directory "$lab" \
        --env-file "$lab/.env" -f "$lab/compose.yml" -f "$lab/test.yml" "$@"
}
cleanup() {
    local status=$?
    if [[ -f "$lab/test.yml" ]]; then
        if (( status != 0 )); then
            compose ps -a >&2 || true
            compose logs --tail 10 app migrate >&2 || true
        fi
        if ! compose down --volumes --timeout 5; then
            echo "Check cleanup of $project in $lab" >&2
            exit 1
        fi
    fi
    rm -rf -- "$lab"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

cp "$root/project-templates/cicd-demo/compose.yml" "$lab/"
cp "$demo"/internal/database/{bootstrap,local-init}.sql "$lab/"
touch "$lab/.env" "$lab/postgres-ca.crt"
echo 'MIGRATION_DATABASE_URL=postgresql://catalog_migrator:catalog_migrator@db:5432/catalog?sslmode=disable' > "$lab/.env.migrate"
cp "$root/tests/failed-deployment.compose.yml" "$lab/test.yml"

sql() {
    compose exec -T db psql -X -U catalog -d catalog -Atq -v ON_ERROR_STOP=1 -c "$1"
}
request() {
    local path=$1
    shift
    compose exec -T db wget -T 3 -qO- "$@" "http://127.0.0.1:3003/api/$path"
}
expect() {
    if [[ "$1" != "$2" ]]; then
        echo "Expected '$2', got '$1'." >&2
        exit 1
    fi
}
deploy() {
    export APP_IMAGE_TAG=$1
    compose up -d --wait --wait-timeout 45
    request ready | jq -e --arg sha "$1" '.status == "ready" and .commit == $sha' >/dev/null
    request version | jq -e --arg sha "$1" '.commit == $sha' >/dev/null
}
create_service() {
    request services --header 'Content-Type: application/json' --post-data "{\"name\":\"$1\"}" | jq -er .id
}
expect_failed_deploy() {
    export APP_IMAGE_TAG=$candidate
    if compose up -d --wait --wait-timeout 30; then
        echo "Unexpectedly healthy deployment" >&2
        exit 1
    fi
}

echo "1. Start v0.2.0 and create a record"
compose up -d --wait --wait-timeout 45 db
deploy "$stable"
original=$(create_service billing)
expect "$(sql 'SELECT max(version_id) FROM catalog.goose_db_version')" 1

echo "2. Block migration 2 by changing the table owner in the test DB"
sql 'ALTER TABLE catalog.services OWNER TO catalog'
expect_failed_deploy
expect "$(compose ps -a --format '{{.ExitCode}}' migrate)" 1
compose logs migrate | grep -F 'must be owner of table services'
expect "$(compose ps -a --format '{{.State}}' app)" created
expect "$(sql 'SELECT max(version_id) FROM catalog.goose_db_version')" 1
expect "$(sql 'SELECT id FROM catalog.services')" "$original"
if request health >/dev/null 2>&1; then
    echo "The old API still responds. Check replacement behavior." >&2
    exit 1
fi

echo "3. Restore the owner and recover v0.2.0"
sql 'ALTER TABLE catalog.services OWNER TO catalog_migrator'
deploy "$stable"
expect "$(request services | jq -r '.[0].id')" "$original"

echo "4. Allow migration 2 but make API startup fail"
export TEST_PROXY_CIDRS=invalid
expect_failed_deploy
expect "$(compose ps -a --format '{{.ExitCode}}' migrate)" 0
compose logs --tail 1 app | grep -F 'invalid TRUSTED_PROXY_CIDRS'
expect "$(sql 'SELECT max(version_id) FROM catalog.goose_db_version')" 2
sql 'UPDATE catalog.services SET is_featured = true'
export TEST_PROXY_CIDRS=127.0.0.1/32
deploy "$stable"
second=$(create_service search)

echo "5. Test a running API that cannot log in to PostgreSQL"
sql 'ALTER ROLE catalog_app NOLOGIN'
expect_failed_deploy
expect "$(compose ps -a --format '{{.Health}}' app)" unhealthy
expect "$(request health | jq -r .status)" ok
if output=$(request ready -S 2>&1); then
    echo "Unexpected readiness success" >&2
    exit 1
fi
grep -E 'HTTP/[0-9.]+ 503 ' <<< "$output"
sql 'ALTER ROLE catalog_app LOGIN'

echo "6. Restore v0.3.0 and verify both records without rolling back SQL"
deploy "$candidate"
request services | jq -e --arg a "$original" --arg b "$second" '
    length == 2 and .[0].id == $a and .[0].is_featured == true
    and .[1].id == $b and .[1].is_featured == false' >/dev/null
echo "PASS: recovered both records, featured flags and release SHA"
