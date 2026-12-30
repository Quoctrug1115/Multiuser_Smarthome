import type { AwayState, Device } from '../types/smarthome';

/** Đèn chọn được cho chế độ vắng nhà, giống cách máy chủ kiểm tra. */
export const lightsOf = (devices: Device[]) =>
  devices.filter((d) => d.device_type.toLowerCase().includes('light'));

const clockOf = (t: Date) => t.toLocaleTimeString('vi-VN', { hour: '2-digit', minute: '2-digit', hour12: false });

/** "08:10", hoặc "08:10 ngày 28/12" khi không phải hôm nay. */
export function sinceText(iso: string, now = new Date()): string {
  const t = new Date(iso);
  if (t.toDateString() === now.toDateString()) return clockOf(t);
  const two = (n: number) => String(n).padStart(2, '0');
  return `${clockOf(t)} ngày ${two(t.getDate())}/${two(t.getMonth() + 1)}`;
}

/** Giờ bắt đầu canh, hoặc null khi đã qua thời gian ra khỏi nhà. */
export function armsAt(state: AwayState, now = new Date()): string | null {
  if (!state.is_on || !state.started_at) return null;
  const at = new Date(new Date(state.started_at).getTime() + state.grace_minutes * 60_000);
  return at > now ? clockOf(at) : null;
}

/** Nói rõ chỗ nào canh được và chỗ nào không, để không ai tưởng nhầm là an toàn. */
export function sensorText(state: AwayState): { ok: string | null; problem: string | null } {
  const rooms = (status: string) =>
    state.sensors
      .filter((s) => s.status === status)
      .map((s) => s.rooms || 'chưa gán phòng')
      .join('; ');
  const problems = [
    rooms('offline') && `${rooms('offline')} (mất kết nối)`,
    rooms('no_motion') && `${rooms('no_motion')} (không có số liệu chuyển động)`,
  ].filter(Boolean);
  if (!state.sensors.length) {
    return { ok: null, problem: 'Nhà chưa có cảm biến chuyển động nào, nên app không báo được khi có người vào.' };
  }
  return {
    ok: rooms('ok') || null,
    problem: problems.length ? `Không canh được: ${problems.join('; ')}.` : null,
  };
}
