export function formatKwh(val: number): string {
  if (val > 0 && val < 0.01) return val.toFixed(4);
  if (val > 0 && val < 1) return val.toFixed(3);
  return val.toFixed(2);
}

export const formatVnd = (amount: number) => `${Math.round(amount).toLocaleString('vi-VN')} đ`;

/**
 * Đọc số người Việt hay gõ: "500.000", "1.200", "9,5". Trống thì trả về null, không hiểu thì NaN.
 * Dấu chấm trước đúng ba chữ số được coi là phân cách hàng nghìn.
 */
export function parseAmount(text: string): number | null {
  const t = text.replace(/[\sđ₫]/gi, '');
  if (!t) return null;
  if (/^[1-9]\d{0,2}([.,]\d{3})+$/.test(t)) return Number(t.replace(/[.,]/g, ''));
  if (/^[1-9]\d{0,2}(\.\d{3})+,\d+$/.test(t)) return Number(t.replace(/\./g, '').replace(',', '.'));
  return /^\d+([.,]\d+)?$/.test(t) ? Number(t.replace(',', '.')) : NaN;
}

/** Ô công suất: trống là dùng mức thường gặp của loại thiết bị, máy chủ nhận số 0. */
export function readWatt(text: string): number {
  const watt = parseAmount(text) ?? 0;
  if (Number.isNaN(watt)) throw new Error('Công suất phải là số, ví dụ 9 hoặc 1.200');
  return watt;
}
