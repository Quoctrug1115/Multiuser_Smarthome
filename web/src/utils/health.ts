import { Activity, Droplet, Hand, HeartPulse, Scale, Thermometer, Wind } from 'lucide-react';
import type { LucideIcon } from 'lucide-react';
import type { Appointment, CareInfo, HealthKind, HealthReading, Medication } from '../types/health';
import { api } from './api';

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

/** Số viên có thể lẻ tới một phần tư. */
export const formatPills = (n: number) => n.toLocaleString('vi-VN', { maximumFractionDigits: 2 });

export const formatValue = (r: Pick<HealthReading, 'value' | 'value2'>) =>
  r.value2 === null ? formatNumber(r.value) : `${formatNumber(r.value)}/${formatNumber(r.value2)}`;

/** Ghi chú về nơi lấy số đo; số nhập tay thì không cần ghi. */
export const sourceText = (source: HealthReading['source']) =>
  ({
    simulated: 'Giả lập, không phải số đo thật',
    esp32: 'Cảm biến ESP32, chỉ tham khảo',
    document: 'Chép từ giấy khám',
    manual: '',
  })[source];

export const chipLabel = (chip: CareInfo['chips'][number]) =>
  chip.rooms ? `${chip.rooms} (${chip.chip_id})` : chip.chip_id;

/** "2026-12-21" -> "21/12/2026", không đổi múi giờ. */
export const formatDay = (day: string) => day.split('-').reverse().join('/');

/** Hôm nay dạng "YYYY-MM-DD", theo giờ của máy đang xem. */
export const localToday = () => new Date().toLocaleDateString('sv');

/** Còn bao lâu tới ngày hẹn; `near` là lúc cần chú ý. */
export function appointmentStatus(a: Pick<Appointment, 'due_on' | 'done'>, today: string) {
  if (a.done) return { text: 'Đã khám', near: false };
  const days = Math.round((Date.parse(a.due_on) - Date.parse(today)) / 86_400_000);
  if (days < 0) return { text: 'Đã đi khám chưa?', near: true };
  if (days === 0) return { text: 'Hôm nay', near: true };
  return days === 1 ? { text: 'Ngày mai', near: true } : { text: `Còn ${days} ngày`, near: false };
}

export const formatTime = (iso: string) =>
  new Date(iso).toLocaleString('vi-VN', {
    hour: '2-digit',
    minute: '2-digit',
    day: '2-digit',
    month: '2-digit',
    year: 'numeric',
  });

export const SEX_LABEL = { male: 'Nam', female: 'Nữ', other: 'Khác' };

export const formatClock = (iso: string) =>
  new Date(iso).toLocaleTimeString('vi-VN', { hour: '2-digit', minute: '2-digit', hour12: false });

/** Thứ tự khớp với các bit trong `Medication.days`. */
export const WEEKDAYS = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'] as const;

export const formatDays = (days: number) =>
  days === 127 ? 'Hằng ngày' : WEEKDAYS.filter((_, i) => days & (1 << i)).join(', ');

/** "Còn 12 viên, đủ đến 05/01/2027"; null khi không theo dõi số viên. */
export function stockText(m: Pick<Medication, 'stock' | 'per_dose' | 'covered_until' | 'is_active'>) {
  if (m.stock === null) return null;
  const left = `Còn ${formatPills(m.stock)} viên`;
  if (!m.is_active) return left;
  if (m.covered_until) return `${left}, đủ đến ${formatDay(m.covered_until)}`;
  return m.stock < m.per_dose ? `${left}, không đủ cho lần uống tới` : `${left}, đủ hơn một năm`;
}

/** Đọc số người dùng gõ, nhận cả dấu phẩy lẫn dấu chấm. Trống là null, sai là NaN. */
export function parseNumber(text: string): number | null {
  const trimmed = text.trim();
  return trimmed === '' ? null : Number(trimmed.replace(',', '.'));
}

/** Như `api`, cho các đường dẫn dưới /health. */
export const healthApi = <T>(path: string, method = 'GET', body?: unknown) =>
  api<T>(`/health${path}`, method, body);

export { errorText } from './api';
