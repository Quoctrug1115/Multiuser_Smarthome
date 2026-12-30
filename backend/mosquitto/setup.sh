#!/usr/bin/env bash
# Tạo mật khẩu cho broker MQTT riêng và ghi vào các file cấu hình không đưa lên git.
#
#   bash mosquitto/setup.sh              # chip đầu tiên trong ALLOWED_CHIP_IDS của .env
#   bash mosquitto/setup.sh MA_CHIP      # thêm hoặc đổi mật khẩu cho một chip khác
#
# Chạy lại lúc nào cũng được: mật khẩu cũ được thay bằng mật khẩu mới.
set -euo pipefail
cd "$(dirname "$0")/.."

ENV_FILE=.env
SECRETS=../esp32_firmware/include/secrets.h
IMAGE=eclipse-mosquitto:2

[ -f "$ENV_FILE" ] || { echo "Chưa có backend/.env, hãy tạo theo Readme.md trước." >&2; exit 1; }

env_get() { sed -n "s/^$1=//p" "$ENV_FILE" | tail -1 | tr -d "\"'\r" | xargs; }
random() { head -c 18 /dev/urandom | base64 | tr '+/' '-_'; }

# Thay dòng KEY=... trong .env, chưa có thì thêm. Ghi đè nội dung để giữ quyền của file.
env_set() {
  local tmp
  tmp=$(mktemp)
  awk -v k="$1" -v v="$2" '
    index($0, k "=") == 1 { if (!done) print k "=" v; done = 1; next }
    { print }
    END { if (!done) print k "=" v }' "$ENV_FILE" > "$tmp"
  cat "$tmp" > "$ENV_FILE"
  rm -f "$tmp"
}

CHIP="${1:-$(env_get ALLOWED_CHIP_IDS | cut -d, -f1 | xargs)}"
[[ "$CHIP" =~ ^[A-Za-z0-9_-]+$ ]] || {
  echo "Mã chip không hợp lệ: '$CHIP'. Thêm ALLOWED_CHIP_IDS=... vào backend/.env hoặc truyền mã chip." >&2
  exit 1
}
[ "$CHIP" != backend ] || { echo "Mã chip không được là 'backend'." >&2; exit 1; }

BACKEND_PASS=$(random)
CHIP_PASS=$(random)

# Mật khẩu đi qua stdin để không hiện trong danh sách tiến trình
printf '%s\n%s\n' "$BACKEND_PASS" "$CHIP_PASS" |
  docker run --rm -i -v smarthome_mqtt_auth:/auth \
    -v "$PWD/mosquitto/config/acl:/acl:ro" -e CHIP="$CHIP" "$IMAGE" sh -ec '
    read -r backend_pass; read -r chip_pass
    touch /auth/passwd
    # mosquitto_passwd đòi file của root, còn broker đòi file của mosquitto (đổi lại ở cuối)
    chown root:root /auth/passwd; chown mosquitto:mosquitto /auth; chmod 700 /auth; chmod 600 /auth/passwd
    set_pass() { printf "%s\n%s\n" "$2" "$2" | mosquitto_passwd /auth/passwd "$1" >/dev/null; }
    set_pass backend "$backend_pass"
    set_pass "$CHIP" "$chip_pass"
    cp /acl /auth/acl
    chown mosquitto:mosquitto /auth/passwd /auth/acl; chmod 600 /auth/acl'

env_set MQTT_HOST 127.0.0.1
env_set MQTT_PORT 1883
env_set MQTT_USER backend
env_set MQTT_PASS "$BACKEND_PASS"

# Giữ lại Wi-Fi và địa chỉ LAN đã điền ở lần chạy trước
keep() { [ -f "$SECRETS" ] && sed -n "s/^#define $1 \"\(.*\)\"\$/\1/p" "$SECRETS" | head -1 || true; }
WIFI_SSID=$(keep WIFI_SSID); WIFI_PASSWORD=$(keep WIFI_PASSWORD); MQTT_HOST_LAN=$(keep MQTT_HOST_LAN)
[ -n "$MQTT_HOST_LAN" ] || MQTT_HOST_LAN=$(ip route get 192.0.2.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p')

(umask 077; cat > "$SECRETS" <<H
// Do backend/mosquitto/setup.sh tạo. Không đưa file này lên git.
#pragma once

#define CHIP_ID "$CHIP"
#define MQTT_PASSWORD "$CHIP_PASS"

// Chỉ dùng cho chip thật (pio run -e esp32real). Bản mô phỏng Wokwi không cần.
#define WIFI_SSID "${WIFI_SSID:-ten-wifi-nha-ban}"
#define WIFI_PASSWORD "${WIFI_PASSWORD:-mat-khau-wifi}"
#define MQTT_HOST_LAN "${MQTT_HOST_LAN:-192.168.1.10}"
H
)

# Broker đang chạy thì khởi động lại để đọc mật khẩu mới
docker compose up -d --force-recreate

cat <<MSG

✅ Broker riêng đã chạy ở cổng 1883, chip "$CHIP" đã có mật khẩu.
   Mật khẩu nằm trong backend/.env và esp32_firmware/include/secrets.h

Việc tiếp theo:
  1. Khởi động lại backend:   cargo watch -x run
  2. Build lại firmware:      cd ../esp32_firmware && pio run -e esp32dev
  3. Chạy lại mô phỏng Wokwi (Start Simulation)
MSG
