/** Dựng câu điều kiện (IF) của luật tự động từ các ô chọn. Máy chủ đọc lại chính câu này. */

export const SENSOR_OPTIONS = [
  { label: 'Nhiệt độ', operator: '>', threshold: '30' },
  { label: 'Độ ẩm', operator: '>', threshold: '80' },
  { label: 'Ánh sáng', operator: '<', threshold: '300' },
  { label: 'Chuyển động', operator: '==', threshold: '1' },
];
export const TIME_LABEL = 'Giờ trong ngày';
export const RANGE_LABEL = 'Khung giờ';
export const OPERATORS = ['>', '<', '>=', '<=', '=='];
export const MAX_CONDITIONS = 4;

export interface Condition {
  metric: string;
  operator: string;
  threshold: string;
  /** Dùng khi metric là giờ trong ngày. */
  at: string;
  /** Dùng khi metric là khung giờ. */
  from: string;
  to: string;
}

export function newCondition(metric = 'Nhiệt độ'): Condition {
  const sensor = SENSOR_OPTIONS.find((s) => s.label === metric) ?? SENSOR_OPTIONS[0];
  return {
    metric,
    operator: sensor.operator,
    threshold: sensor.threshold,
    at: '23:00',
    from: '18:00',
    to: '23:00',
  };
}

const isTime = (c: Condition) => c.metric === TIME_LABEL || c.metric === RANGE_LABEL;

/** Các lựa chọn hợp lệ cho một ô: cả luật chỉ có một điều kiện về giờ, khung giờ phải đi kèm cảm biến. */
export function metricOptions(all: Condition[], index: number): string[] {
  const others = all.filter((_, i) => i !== index);
  return [
    ...SENSOR_OPTIONS.map((s) => s.label),
    ...(others.some(isTime) ? [] : [TIME_LABEL]),
    ...(others.some((c) => !isTime(c)) && !others.some(isTime) ? [RANGE_LABEL] : []),
  ];
}

/** Xóa một điều kiện. Còn lại mỗi khung giờ thì đổi thành giờ chạy, vì khung giờ không đứng một mình được. */
export function removeCondition(all: Condition[], index: number): Condition[] {
  const rest = all.filter((_, i) => i !== index);
  return rest.length === 1 && rest[0].metric === RANGE_LABEL
    ? [{ ...rest[0], metric: TIME_LABEL, at: rest[0].from }]
    : rest;
}

export function conditionText(all: Condition[]): string {
  return all
    .map((c) => {
      if (c.metric === TIME_LABEL) return `Thời gian đạt ${c.at}`;
      if (c.metric === RANGE_LABEL) return `từ ${c.from} đến ${c.to}`;
      return `${c.metric} ${c.operator} ${c.threshold}`.trim();
    })
    .join(' và ');
}
