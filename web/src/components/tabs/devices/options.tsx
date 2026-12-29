import type { Room } from '../../../types/smarthome';

export function DeviceTypeOptions() {
  return (
    <>
      <option value="light">Đèn (light)</option>
      <option value="fan">Quạt (fan)</option>
      <option value="ac">Điều hòa (ac)</option>
      <option value="switch">Công tắc (switch)</option>
      <option value="sensor">Cảm biến (sensor)</option>
    </>
  );
}

export function RoomOptions({ rooms }: { rooms: Room[] }) {
  return (
    <>
      <option value="">Chưa phân phòng</option>
      {rooms.map((r) => (
        <option key={r.id} value={r.id}>
          {r.name} ({r.house_name || 'Nhà'})
        </option>
      ))}
    </>
  );
}
