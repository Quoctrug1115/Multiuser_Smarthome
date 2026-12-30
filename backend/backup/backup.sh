#!/usr/bin/env bash
# Sao lưu database ra file mã hóa trên máy này.
#
#   bash backup/backup.sh
#
# Lần đầu chạy sẽ tạo khóa BACKUP_KEY trong backend/.env. Có khóa rồi thì backend tự sao
# lưu mỗi ngày một lần. Mỗi database giữ BACKUP_KEEP bản mới nhất (mặc định 14).
. "$(dirname "$0")/lib.sh"

KEEP=$(env_get BACKUP_KEEP); KEEP=${KEEP:-14}
[[ "$KEEP" =~ ^[1-9][0-9]*$ ]] || die "BACKUP_KEEP phải là số từ 1 trở lên"

if [ -z "$BACKUP_KEY" ]; then
  [ -f "$ENV_FILE" ] || die "Chưa có backend/.env, hãy tạo theo Readme.md trước."
  BACKUP_KEY=$(openssl rand -hex 24)
  [ -z "$(tail -c1 "$ENV_FILE")" ] || echo >> "$ENV_FILE"
  echo "BACKUP_KEY=$BACKUP_KEY" >> "$ENV_FILE"
  echo "🔑 Đã tạo khóa BACKUP_KEY trong backend/.env."
  echo "   Hãy chép khóa này sang nơi khác, ví dụ trình quản lý mật khẩu. Mất khóa là không mở được bản sao lưu."
fi

mkdir -p "$BACKUP_DIR"
exec 9> "$BACKUP_DIR/.lock"
flock -n 9 || die "Đang có một lần sao lưu khác chạy"

# COPY_ONLY: không ảnh hưởng tới lịch sao lưu khác của SQL Server nếu có
sql "BACKUP DATABASE [$DB] TO DISK = N'$TMP_BAK' WITH COPY_ONLY, INIT, CHECKSUM;
     RESTORE VERIFYONLY FROM DISK = N'$TMP_BAK' WITH CHECKSUM;" >/dev/null ||
  die "SQL Server không sao lưu được database $DB"

NAME="$DB-$(date +%Y%m%d-%H%M%S).bak.gz.enc"
PART="$BACKUP_DIR/.$NAME.part"
SUM=$(docker exec "$CONTAINER" sha256sum "$TMP_BAK" | cut -d' ' -f1)
docker exec "$CONTAINER" cat "$TMP_BAK" | seal > "$PART"
# Mở thử lại ngay: file hỏng thì không bao giờ mang tên của một bản sao lưu
[ "$(unseal "$PART" | sha256sum | cut -d' ' -f1)" = "$SUM" ] || { rm -f "$PART"; die "Bản sao lưu ghi ra bị hỏng"; }
mv "$PART" "$BACKUP_DIR/$NAME"

# Tên có ngày giờ nên xếp theo tên là xếp theo thời gian
find "$BACKUP_DIR" -maxdepth 1 -type f -name "$DB-[0-9]*-[0-9]*.bak.gz.enc" | sort -r | tail -n +"$((KEEP + 1))" |
  while IFS= read -r old; do rm -f -- "$old"; done

echo "✅ Đã sao lưu $DB: $BACKUP_DIR/$NAME ($(du -h "$BACKUP_DIR/$NAME" | cut -f1))"
