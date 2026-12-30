import type { Device, Scene } from '../types/smarthome';

export interface SceneDraft {
  id?: string;
  name: string;
  /** Mã thiết bị → trạng thái muốn đặt. Không có trong bảng là giữ nguyên. */
  wanted: Record<string, boolean>;
}

/** Thiết bị bật/tắt được, giống cách máy chủ lọc. */
export const switchable = (devices: Device[]) =>
  devices.filter((d) => !['sensor', 'dht22'].includes(d.device_type.trim().toLowerCase()));

const isLight = (d: Device) => /light|led|đèn/i.test(`${d.device_type} ${d.name}`);

export const SCENE_TEMPLATES = ['Đi ngủ', 'Ra khỏi nhà', 'Về nhà'] as const;

/** Về nhà thì bật đèn, hai mẫu còn lại tắt hết. Người dùng sửa lại được trước khi lưu. */
export function draftFrom(template: (typeof SCENE_TEMPLATES)[number], devices: Device[]): SceneDraft {
  const goingHome = template === 'Về nhà';
  const chosen = switchable(devices).filter((d) => !goingHome || isLight(d));
  return { name: template, wanted: Object.fromEntries(chosen.map((d) => [d.id, goingHome])) };
}

export const draftOf = (scene: Scene): SceneDraft => ({
  id: scene.id,
  name: scene.name,
  wanted: Object.fromEntries(scene.actions.map((a) => [a.device_id, a.is_on])),
});

/** "Bật Đèn khách. Tắt Quạt, Đèn ngủ." */
export function describeScene(scene: Scene): string {
  const names = (isOn: boolean) =>
    scene.actions.filter((a) => a.is_on === isOn).map((a) => a.device).join(', ');
  const parts = [
    names(true) && `Bật ${names(true)}.`,
    names(false) && `Tắt ${names(false)}.`,
  ].filter(Boolean);
  return parts.join(' ') || 'Các thiết bị của kịch bản này đã bị xóa.';
}

export function describeRun(name: string, result: { sent: number; missed: string[] }): string {
  const sent = result.sent ? `Đã gửi lệnh "${name}" tới ${result.sent} thiết bị.` : `Chưa gửi được lệnh "${name}".`;
  return result.missed.length ? `${sent} Mất kết nối: ${result.missed.join(', ')}.` : sent;
}
