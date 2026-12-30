# Phần dùng chung của backup.sh và restore.sh. Không chạy trực tiếp.
set -euo pipefail
umask 077 # bản sao lưu có dữ liệu sức khỏe, chỉ tài khoản này được đọc
cd "$(dirname "${BASH_SOURCE[0]}")/.."

ENV_FILE=.env
die() { echo "❌ $*" >&2; exit 1; }

# Biến môi trường được ưu tiên hơn backend/.env, giống như backend
env_get() {
  [ -n "${!1:-}" ] && { printf '%s' "${!1}"; return; }
  [ -f "$ENV_FILE" ] || return 0
  sed -n "s/^$1=//p" "$ENV_FILE" | tail -1 | sed -E "s/\r$//; s/^'(.*)'\$/\1/; s/^\"(.*)\"\$/\1/"
}

DB=$(env_get MSSQL_DATABASE); DB=${DB:-smarthome}
SQL_USER=$(env_get MSSQL_USER); SQL_USER=${SQL_USER:-sa}
SQL_PORT=$(env_get MSSQL_PORT); SQL_PORT=${SQL_PORT:-1433}
BACKUP_DIR=$(env_get BACKUP_DIR); BACKUP_DIR=${BACKUP_DIR:-$HOME/smarthome-backups}
BACKUP_KEY=$(env_get BACKUP_KEY)
SQLCMDPASSWORD=$(env_get MSSQL_PASSWORD)
export BACKUP_KEY SQLCMDPASSWORD

[ -n "$SQLCMDPASSWORD" ] || die "Thiếu MSSQL_PASSWORD trong backend/.env"
[[ "$DB" =~ ^[A-Za-z0-9_]+$ ]] || die "Tên database không hợp lệ: $DB"

CONTAINER=$(env_get MSSQL_CONTAINER)
[ -n "$CONTAINER" ] || CONTAINER=$(docker ps --filter "publish=$SQL_PORT" --format '{{.Names}}' | head -1)
[ -n "$CONTAINER" ] || die "Không thấy container SQL Server ở cổng $SQL_PORT. Đặt MSSQL_CONTAINER=... trong backend/.env nếu cần."

# File tạm trong container, luôn được xóa khi script kết thúc
TMP_BAK="/var/opt/mssql/data/tmp_smarthome_$$.bak"
cleanup() { docker exec "$CONTAINER" rm -f "$TMP_BAK" >/dev/null 2>&1 || true; }
trap cleanup EXIT

# Mật khẩu đi qua biến môi trường nên không hiện trong danh sách tiến trình
sql() {
  docker exec -i -e SQLCMDPASSWORD "$CONTAINER" sh -c '
    exec "$(ls -d /opt/mssql-tools*/bin | tail -1)/sqlcmd" -S localhost -U "$1" -C -b -h -1 -W -s "|" -Q "$2"' \
    sh "$SQL_USER" "SET NOCOUNT ON; $1"
}

seal() { gzip | openssl enc -aes-256-cbc -pbkdf2 -iter 200000 -salt -pass env:BACKUP_KEY; }
unseal() { openssl enc -d -aes-256-cbc -pbkdf2 -iter 200000 -pass env:BACKUP_KEY -in "$1" | gunzip; }
