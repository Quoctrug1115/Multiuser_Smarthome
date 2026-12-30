#!/usr/bin/env bash
# Khôi phục một bản sao lưu.
#
#   bash backup/restore.sh FILE              # vào database mới <tên>_restore để xem thử
#   bash backup/restore.sh FILE --replace    # ghi đè database đang dùng (có hỏi lại)
. "$(dirname "$0")/lib.sh"

FILE="${1:-}"
[ -n "$FILE" ] || die "Cách dùng: bash backup/restore.sh FILE [--replace]. Các bản sao lưu nằm trong $BACKUP_DIR"
[[ "$FILE" = /* ]] || { [ -f "$OLDPWD/$FILE" ] && FILE="$OLDPWD/$FILE" || FILE="$BACKUP_DIR/$FILE"; }
[ -f "$FILE" ] || die "Không thấy file $FILE"
[ -n "$BACKUP_KEY" ] || die "Thiếu BACKUP_KEY trong backend/.env: cần đúng khóa đã dùng lúc sao lưu"

case "${2:-}" in
  "") TARGET="${DB}_restore" ;;
  --replace)
    TARGET="$DB"
    echo "⚠️  Dữ liệu hiện tại trong database \"$DB\" sẽ bị thay bằng bản sao lưu này."
    echo "    Hãy tắt backend trước. Nên chạy backup.sh trước để còn đường lui."
    read -rp "Gõ lại tên database để tiếp tục: " answer
    [ "$answer" = "$DB" ] || die "Đã hủy, chưa thay đổi gì"
    ;;
  *) die "Không hiểu tùy chọn ${2}" ;;
esac

# Mở khóa xong hết rồi mới đụng tới database
unseal "$FILE" | docker exec -i "$CONTAINER" sh -c 'umask 077; cat > "$1"' sh "$TMP_BAK" ||
  die "Không mở được bản sao lưu: sai BACKUP_KEY hoặc file bị hỏng"
sql "RESTORE VERIFYONLY FROM DISK = N'$TMP_BAK' WITH CHECKSUM" >/dev/null || die "Bản sao lưu bị hỏng"

[ "$TARGET" = "$DB" ] || [ -z "$(sql "SELECT name FROM sys.databases WHERE name = N'$TARGET'")" ] ||
  die "Đã có database $TARGET từ lần xem thử trước. Hãy xóa nó rồi chạy lại."

MOVES=$(sql "RESTORE FILELISTONLY FROM DISK = N'$TMP_BAK'" |
  awk -F'|' -v t="$TARGET" 'NF > 3 {
    ext = $3 == "L" ? "ldf" : (n++ ? n ".ndf" : "mdf")
    gsub("\x27", "\x27\x27", $1)
    printf ", MOVE N\x27%s\x27 TO N\x27/var/opt/mssql/data/%s.%s\x27", $1, t, ext }')
[ -n "$MOVES" ] || die "Không đọc được danh sách file trong bản sao lưu"

sql "IF DB_ID(N'$TARGET') IS NOT NULL ALTER DATABASE [$TARGET] SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
     RESTORE DATABASE [$TARGET] FROM DISK = N'$TMP_BAK' WITH CHECKSUM, REPLACE, RECOVERY$MOVES;
     ALTER DATABASE [$TARGET] SET MULTI_USER;" >/dev/null || die "SQL Server không khôi phục được"

echo "✅ Đã khôi phục vào database \"$TARGET\"."
[ "$TARGET" = "$DB" ] || echo "   Xem xong thì xóa bằng: DROP DATABASE [$TARGET]"
