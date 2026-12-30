import { expect, test } from 'vitest';
import type { Device } from '../src/types/smarthome';
import { describeRun, describeScene, draftFrom } from '../src/utils/scenes';

const device = (id: string, name: string, device_type: string) => ({ id, name, device_type }) as Device;
const devices = [
  device('1', 'Đèn khách', 'light'),
  device('2', 'Quạt trần', 'fan'),
  device('3', 'Cảm biến', 'sensor'),
];

test('mẫu tạo nhanh bỏ qua cảm biến', () => {
  expect(draftFrom('Đi ngủ', devices).wanted).toEqual({ 1: false, 2: false });
  expect(draftFrom('Về nhà', devices).wanted).toEqual({ 1: true });
});

test('mô tả kịch bản và kết quả chạy', () => {
  const actions = [
    { device_id: '1', device: 'Đèn khách', is_on: true },
    { device_id: '2', device: 'Quạt trần', is_on: false },
  ];
  expect(describeScene({ id: 's', name: 'Đi ngủ', actions })).toBe('Bật Đèn khách. Tắt Quạt trần.');
  expect(describeScene({ id: 's', name: 'Đi ngủ', actions: [] })).toContain('đã bị xóa');
  expect(describeRun('Đi ngủ', { sent: 2, missed: [] })).toBe('Đã gửi lệnh "Đi ngủ" tới 2 thiết bị.');
  expect(describeRun('Đi ngủ', { sent: 1, missed: ['Quạt'] })).toContain('Mất kết nối: Quạt.');
});
