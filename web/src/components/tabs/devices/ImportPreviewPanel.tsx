import { X } from 'lucide-react';
import type { ExcelSpacePreviewItem } from '../../../types/smarthome';
import { Badge, Button, Panel } from '../../ui';

const KIND_LABELS = { house: 'Ngôi nhà', room: 'Phòng', device: 'Thiết bị' };

interface ImportPreviewPanelProps {
  items: ExcelSpacePreviewItem[];
  fileName: string;
  isImporting: boolean;
  onCancel: () => void;
  onConfirm: () => void;
  onRemove: (id: string) => void;
}

/** Bảng xem trước khi nhập Excel / quét thiết bị. */
export function ImportPreviewPanel({
  items,
  fileName,
  isImporting,
  onCancel,
  onConfirm,
  onRemove,
}: ImportPreviewPanelProps) {
  const validCount = items.filter((i) => i.isValid).length;
  const invalidCount = items.length - validCount;

  return (
    <Panel className="space-y-4 p-5">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h2 className="text-base font-semibold">
            Danh sách kiểm tra dữ liệu từ: {fileName}
          </h2>
          <div className="mt-1 flex flex-wrap items-center gap-2 text-[0.8125rem] text-muted">
            <span>
              Tổng cộng: <strong className="text-ink">{items.length}</strong> dòng
            </span>
            <Badge tone="accent">Hợp lệ: {validCount}</Badge>
            {invalidCount > 0 && (
              <Badge tone="danger">Không hợp lệ / Đã tồn tại: {invalidCount}</Badge>
            )}
          </div>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          <Button
            disabled={isImporting}
            onClick={onCancel}
          >
            Hủy bỏ
          </Button>
          <Button
            variant="primary"
            disabled={validCount === 0 || isImporting}
            onClick={onConfirm}
          >
            {isImporting ? 'Đang tạo dữ liệu...' : `Xác nhận tạo ${validCount} mục hợp lệ`}
          </Button>
        </div>
      </div>

      <div className="max-h-72 overflow-auto rounded-2xl border border-line">
        <table className="data-table text-[0.8125rem]">
          <thead className="sticky top-0">
            <tr>
              <th>Nguồn / Dòng</th>
              <th>Phân loại</th>
              <th>Tên mục</th>
              <th>Chi tiết (Nhà / Phòng / Topic)</th>
              <th>Trạng thái kiểm tra</th>
              <th className="text-right">Bỏ</th>
            </tr>
          </thead>
          <tbody>
            {items.map((item) => (
              <tr key={item.id}>
                <td className="whitespace-nowrap text-muted">
                  {item.sheetName} #{item.rowNumber}
                </td>
                <td className="whitespace-nowrap">{KIND_LABELS[item.kind]}</td>
                <td className="font-semibold">
                  {item.name || <span className="text-danger">(Trống)</span>}
                </td>
                <td className="text-muted">
                  {item.kind === 'house' && (item.address || 'Không có địa chỉ')}
                  {item.kind === 'room' && `Nhà: ${item.houseName} • Tầng ${item.floor || 1}`}
                  {item.kind === 'device' &&
                    `${item.mqttTopic || 'Thiếu topic'} • ${
                      item.roomName ? `Phòng: ${item.roomName}` : 'Chưa phân phòng'
                    } (${item.deviceType})`}
                </td>
                <td className={`font-medium ${item.isValid ? 'text-accent' : 'text-danger'}`}>
                  {item.isValid ? 'Hợp lệ (Sẵn sàng tạo)' : item.errorReason}
                </td>
                <td className="text-right">
                  <Button
                    variant="ghost"
                    size="icon"
                    onClick={() => onRemove(item.id)}
                    title="Loại khỏi danh sách nhập"
                    aria-label={`Loại ${item.name || 'dòng này'} khỏi danh sách nhập`}
                  >
                    <X size={16} />
                  </Button>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </Panel>
  );
}
