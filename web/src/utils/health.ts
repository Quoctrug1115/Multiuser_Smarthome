import { Activity, Droplet, Hand, HeartPulse, Scale, Thermometer, Wind } from 'lucide-react';
import type { LucideIcon } from 'lucide-react';
import type { CareInfo, HealthKind, HealthReading } from '../types/health';
import { API_BASE, getAuthHeaders } from './api';

export interface KindInfo {
  key: HealthKind;
  label: string;
  unit: string;
  icon: LucideIcon;
  placeholder: string;
  /** Chỉ đo được bằng cảm biến, không nhập tay. */
  sensorOnly?: boolean;
}

export const HEALTH_KINDS: readonly KindInfo[] = [
  { key: 'blood_pressure', label: 'Huyết áp', unit: 'mmHg', icon: HeartPulse, placeholder: '120' },
  { key: 'heart_rate', label: 'Nhịp tim', unit: 'nhịp/phút', icon: Activity, placeholder: '72' },
  { key: 'spo2', label: 'SpO2', unit: '%', icon: Wind, placeholder: '98' },
  { key: 'temperature', label: 'Nhiệt độ cơ thể', unit: '°C', icon: Thermometer, placeholder: '36,8' },
  { key: 'glucose', label: 'Đường huyết', unit: 'mmol/L', icon: Droplet, placeholder: '5,6' },
  { key: 'weight', label: 'Cân nặng', unit: 'kg', icon: Scale, placeholder: '60' },
  { key: 'skin_temperature', label: 'Nhiệt độ da', unit: '°C', icon: Hand, placeholder: '34', sensorOnly: true },
];

export const kindInfo = (kind: HealthKind) =>
  HEALTH_KINDS.find((k) => k.key === kind) ?? HEALTH_KINDS[0];

export const formatNumber = (n: number) =>
  n.toLocaleString('vi-VN', { maximumFractionDigits: 1 });

export const formatValue = (r: Pick<HealthReading, 'value' | 'value2'>) =>
  r.value2 === null ? formatNumber(r.value) : `${formatNumber(r.value)}/${formatNumber(r.value2)}`;

/** Ghi chú về nơi lấy số đo; số nhập tay thì không cần ghi. */
export const sourceText = (source: HealthReading['source']) =>
  source === 'simulated'
    ? 'Giả lập, không phải số đo thật'
    : source === 'esp32'
      ? 'Cảm biến ESP32, chỉ tham khảo'
      : '';

export const chipLabel = (chip: CareInfo['chips'][number]) =>
  chip.rooms ? `${chip.rooms} (${chip.chip_id})` : chip.chip_id;

export const formatTime = (iso: string) =>
  new Date(iso).toLocaleString('vi-VN', {
    hour: '2-digit',
    minute: '2-digit',
    day: '2-digit',
    month: '2-digit',
    year: 'numeric',
  });

export const formatClock = (iso: string) =>
  new Date(iso).toLocaleTimeString('vi-VN', { hour: '2-digit', minute: '2-digit', hour12: false });

/** Thứ tự khớp với các bit trong `Medication.days`. */
export const WEEKDAYS = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'] as const;

export const formatDays = (days: number) =>
  days === 127 ? 'Hằng ngày' : WEEKDAYS.filter((_, i) => days & (1 << i)).join(', ');

/** Đọc số người dùng gõ, nhận cả dấu phẩy lẫn dấu chấm. Trống là null, sai là NaN. */
export function parseNumber(text: string): number | null {
  const trimmed = text.trim();
  return trimmed === '' ? null : Number(trimmed.replace(',', '.'));
}

/** Gọi API sức khỏe; lỗi thì ném ra câu báo dành cho người dùng. */
export async function healthApi<T>(path: string, method = 'GET', body?: unknown): Promise<T> {
  let res: Response;
  try {
    res = await fetch(`${API_BASE}/health${path}`, {
      method,
      headers: getAuthHeaders(),
      body: body === undefined ? undefined : JSON.stringify(body),
    });
  } catch {
    throw new Error('Không kết nối được máy chủ. Hãy kiểm tra mạng rồi thử lại.');
  }
  if (!res.ok) {
    const data = await res.json().catch(() => null);
    throw new Error(data?.error || 'Không thực hiện được, vui lòng thử lại.');
  }
  return res.status === 204 ? (undefined as T) : res.json();
}

export const errorText = (e: unknown) => (e instanceof Error ? e.message : String(e));
