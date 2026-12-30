#!/usr/bin/env bash
# Kiểm tra đầu-cuối trên SQL Server, broker và backend tạm. Xong thì xóa hết, không đụng tới
# database và broker đang dùng. Cần: Docker, cargo, Python 3, openssl, khoảng 2 GB RAM trống.
#
#   bash backend/tests/run_e2e.sh
set -euo pipefail

BACKEND=$(cd "$(dirname "$0")/.." && pwd)
WORK=$(mktemp -d)
SQL=sh_e2e_sql_$$ BROKER=sh_e2e_mqtt_$$ PID=
cleanup() {
  [ -n "$PID" ] && kill "$PID" 2>/dev/null || true
  docker rm -f "$SQL" "$BROKER" >/dev/null 2>&1 || true
  rm -rf "$WORK"
}
trap cleanup EXIT

free_port() { python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])'; }
port_of() { docker port "$1" "$2/tcp" | head -1 | sed 's/.*://'; }
API_PORT=$(free_port) FCM_PORT=$(free_port)
MQTT_PASS=$(openssl rand -hex 16)
export MSSQL_SA_PASSWORD="Aa1$(openssl rand -hex 16)"

echo "== Biên dịch backend"
(cd "$BACKEND" && cargo build --quiet)

echo "== Dựng SQL Server và broker tạm"
docker run -d --rm --name "$SQL" -p 127.0.0.1::1433 -e ACCEPT_EULA=Y -e MSSQL_SA_PASSWORD \
  -e MSSQL_MEMORY_LIMIT_MB=1536 mcr.microsoft.com/mssql/server:2022-latest >/dev/null
cat > "$WORK/mosquitto.conf" <<'CONF'
listener 1883
allow_anonymous false
password_file /mosquitto/pw
acl_file /mosquitto/acl
CONF
docker create --rm --name "$BROKER" -p 127.0.0.1::1883 -e MQTT_PASS="$MQTT_PASS" --entrypoint sh \
  eclipse-mosquitto:2 -c 'cd /mosquitto && mosquitto_passwd -b -c pw backend "$MQTT_PASS" \
    && chown mosquitto pw acl && chmod 600 pw acl && exec mosquitto -c /mosquitto/e2e.conf' >/dev/null
docker cp -q "$WORK/mosquitto.conf" "$BROKER:/mosquitto/e2e.conf"
docker cp -q "$BACKEND/mosquitto/config/acl" "$BROKER:/mosquitto/acl"
docker start "$BROKER" >/dev/null

sql() { # sql <database>, câu lệnh ở stdin
  docker exec -i -e SQLCMDPASSWORD="$MSSQL_SA_PASSWORD" "$SQL" /opt/mssql-tools18/bin/sqlcmd \
    -C -b -I -f 65001 -S localhost -U sa -d "$1" -i /dev/stdin
}
for i in $(seq 60); do
  echo "SELECT 1" | sql master >/dev/null 2>&1 && break
  [ "$i" = 60 ] && { echo "SQL Server không khởi động được"; docker logs "$SQL" | tail -20; exit 1; }
  sleep 1
done
echo "CREATE DATABASE smarthome_e2e" | sql master >/dev/null
# Bỏ phần cuối của file: các câu kiểm tra và sửa tay trên database thật
sed '/^-- 15\. /,$d' "$BACKEND/src/db/smarthome.sql" | sql smarthome_e2e > "$WORK/schema.log" \
  || { tail -20 "$WORK/schema.log"; exit 1; }

echo "== Chạy backend và kiểm tra"
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$WORK/key.pem" 2>/dev/null
python3 - "$WORK" "$FCM_PORT" <<'PY'
import json, sys
work, port = sys.argv[1:]
json.dump({"project_id": "thu", "client_email": "thu@thu.local", "private_key": open(work + "/key.pem").read(),
           "token_uri": f"http://127.0.0.1:{port}/token"}, open(work + "/fcm.json", "w"))
PY
# Chạy trong thư mục trống để không nạp nhầm backend/.env
cd "$WORK"
env -u SMTP_HOST -u APP_ENV \
  MSSQL_HOST=127.0.0.1 MSSQL_PORT="$(port_of "$SQL" 1433)" MSSQL_USER=sa \
  MSSQL_PASSWORD="$MSSQL_SA_PASSWORD" MSSQL_DATABASE=smarthome_e2e \
  MQTT_HOST=127.0.0.1 MQTT_PORT="$(port_of "$BROKER" 1883)" MQTT_USER=backend MQTT_PASS="$MQTT_PASS" \
  JWT_SECRET="$(openssl rand -hex 32)" PORT="$API_PORT" \
  FCM_SERVICE_ACCOUNT="$WORK/fcm.json" FCM_ENDPOINT="http://127.0.0.1:$FCM_PORT" \
  "$BACKEND/target/debug/backend" > "$WORK/backend.log" 2>&1 &
PID=$!
for i in $(seq 60); do
  curl -s -o /dev/null "http://127.0.0.1:$API_PORT/" && break
  [ "$i" = 60 ] && { echo "Backend không khởi động được"; cat "$WORK/backend.log"; exit 1; }
  sleep 0.5
done
if ! SQL_CONTAINER="$SQL" FCM_PORT="$FCM_PORT" API_URL="http://127.0.0.1:$API_PORT" \
  MQTT_ADDR="127.0.0.1:$(port_of "$BROKER" 1883)" MQTT_USER=backend MQTT_PASS="$MQTT_PASS" \
  python3 "$BACKEND/tests/e2e.py"; then
  echo "== Log backend"
  grep -v "Mã OTP" "$WORK/backend.log" | tail -60
  exit 1
fi
