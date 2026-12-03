#!/usr/bin/env bash
# Starts a throw-away API server (DEV_AUTH on, its own temporary Postgres) from a checkout of the
# private duebar-api repository and runs the Swift sync tests against it. Needs Go; the first run
# downloads Postgres. DUEBAR_API_DIR defaults to ../duebar-api.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PORT="${PORT:-3391}"
API="${DUEBAR_API_DIR:-$ROOT/../duebar-api}"
[ -f "$API/tests/devserver/main.go" ] || { echo "duebar-api checkout not found at $API (set DUEBAR_API_DIR); skipping."; exit 0; }
command -v go >/dev/null || { echo "Go is not installed; skipping."; exit 0; }
TMP="$(mktemp -d)"
SERVER=
# The server stops its Postgres when asked to end, so wait for it.
trap '[ -z "$SERVER" ] || { kill "$SERVER" 2>/dev/null; wait "$SERVER" 2>/dev/null; } || true; rm -rf "$TMP"' EXIT
(cd "$API" && go build -o "$TMP/devserver" ./tests/devserver)
PORT="$PORT" "$TMP/devserver" >"$TMP/server.log" 2>&1 &
SERVER=$!
for _ in $(seq 1 600); do
  curl -fs "http://127.0.0.1:$PORT/health" >/dev/null && break
  kill -0 "$SERVER" 2>/dev/null || break
  sleep 0.2
done
curl -fs "http://127.0.0.1:$PORT/health" >/dev/null || { echo "the test server did not start:"; cat "$TMP/server.log"; exit 1; }
cd "$ROOT"
DUEBAR_TEST_SERVER="http://127.0.0.1:$PORT" swift test --filter SyncIntegrationTests
