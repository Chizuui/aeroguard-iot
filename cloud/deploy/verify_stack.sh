#!/usr/bin/env bash
# Smoke test for the 3-node stack. Run on the VM from any directory.
#   ./verify_stack.sh [API_BASE] [MQTT_CONTAINER]
set -uo pipefail

API="${1:-http://localhost:3000}"
MQTT_CONTAINER="${2:-aeroguard_node_c_mqtt}"
EMAIL="${AUTH_EMAIL:-teknisi@aeroguard.id}"
PASSWORD="${AUTH_PASSWORD:-aeroguard123}"

pass=0
fail=0
check() {
  local label="$1" ok="$2" detail="${3:-}"
  if [ "$ok" = "1" ]; then
    printf '  \033[32mPASS\033[0m %s %s\n' "$label" "$detail"
    pass=$((pass + 1))
  else
    printf '  \033[31mFAIL\033[0m %s %s\n' "$label" "$detail"
    fail=$((fail + 1))
  fi
}

echo "== Kontainer =="
for c in aeroguard_node_a_backend aeroguard_node_b_db aeroguard_node_c_mqtt aeroguard_node_c_backup; do
  state=$(docker inspect -f '{{.State.Status}}' "$c" 2>/dev/null || echo missing)
  [ "$state" = "running" ] && check "$c" 1 || check "$c" 0 "(status: $state)"
done

echo "== REST API =="
health=$(curl -s --max-time 5 "$API/api/v1/health")
echo "$health" | grep -q '"status":"ok"' && check "health" 1 "$health" || check "health" 0 "$health"

token=$(curl -s --max-time 5 -X POST "$API/api/v1/auth/login" \
  -H 'Content-Type: application/json' \
  -d "{\"email\":\"$EMAIL\",\"password\":\"$PASSWORD\"}" \
  | sed -n 's/.*"token":"\([^"]*\)".*/\1/p')
[ -n "$token" ] && check "login" 1 || check "login" 0 "(cek AUTH_EMAIL/AUTH_PASSWORD di .env)"

if [ -n "$token" ]; then
  auth="Authorization: Bearer $token"

  code=$(curl -s -o /dev/null -w '%{http_code}' -H "$auth" "$API/api/v1/telemetry/history?range=24h")
  [ "$code" = "200" ] && check "history" 1 || check "history" 0 "(HTTP $code)"

  code=$(curl -s -o /dev/null -w '%{http_code}' -H "$auth" "$API/api/v1/telemetry/summary")
  [ "$code" = "200" ] && check "summary" 1 || check "summary" 0 "(HTTP $code)"

  curl -s -H "$auth" "$API/api/v1/telemetry/export-csv?range=24h" -o /tmp/aeroguard_export.csv
  if head -1 /tmp/aeroguard_export.csv | grep -q '^Timestamp,'; then
    rows=$(wc -l < /tmp/aeroguard_export.csv)
    check "export-csv" 1 "($rows baris)"
  else
    check "export-csv" 0 "(header tidak sesuai)"
  fi

  # Tanpa token harus 401 — memastikan endpoint tidak terbuka.
  code=$(curl -s -o /dev/null -w '%{http_code}' "$API/api/v1/telemetry/history")
  [ "$code" = "401" ] && check "auth guard" 1 || check "auth guard" 0 "(HTTP $code, harus 401)"
fi

echo "== MQTT =="
if docker exec "$MQTT_CONTAINER" mosquitto_pub -h localhost -t 'aeroguard/room/control/siren' \
     -m '{"action":"TEST","duration_sec":1}' 2>/dev/null; then
  check "publish" 1
else
  check "publish" 0 "(mosquitto_pub gagal)"
fi

echo "== Backup =="
count=$(docker exec aeroguard_node_c_backup sh -c 'ls /backups/*.sql.gz 2>/dev/null | wc -l' 2>/dev/null || echo 0)
[ "${count:-0}" -gt 0 ] && check "backup files" 1 "($count berkas)" || \
  check "backup files" 0 "(belum ada; jalankan: docker exec aeroguard_node_c_backup /backup_cron.sh)"

echo
echo "Hasil: $pass lulus, $fail gagal"
[ "$fail" -eq 0 ]
