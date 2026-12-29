export const UNIT_PRICE_VND = 2500;

export function formatKwh(val: number): string {
  if (val > 0 && val < 0.01) return val.toFixed(4);
  if (val > 0 && val < 1) return val.toFixed(3);
  return val.toFixed(2);
}
