import { expect, test } from 'vitest';
import type { AwayState } from '../src/types/smarthome';
import { armsAt, sensorText, sinceText } from '../src/utils/away';

const state = (over: Partial<AwayState>): AwayState => ({
  is_on: true,
  started_at: null,
  started_by: null,
  grace_minutes: 5,
  sensors: [],
  settings: { lights: [], lights_from: '18:00', lights_to: '22:30', scene_id: null },
  scene_run: null,
  ...over,
});
const at = (day: number, hour: number, minute: number) => new Date(2026, 11, day, hour, minute);

test('giờ bắt đầu vắng nhà, khác ngày thì ghi thêm ngày', () => {
  const started = at(28, 8, 10).toISOString();
  expect(sinceText(started, at(28, 20, 0))).toBe('08:10');
  expect(sinceText(started, at(30, 7, 0))).toBe('08:10 ngày 28/12');
});

test('năm phút đầu chưa canh', () => {
  const on = state({ started_at: at(28, 8, 10).toISOString() });
  expect(armsAt(on, at(28, 8, 12))).toBe('08:15');
  expect(armsAt(on, at(28, 8, 15))).toBeNull();
  expect(armsAt({ ...on, is_on: false }, at(28, 8, 12))).toBeNull();
});

test('nói rõ chỗ không canh được', () => {
  expect(sensorText(state({})).problem).toContain('chưa có cảm biến');
  expect(sensorText(state({ sensors: [{ rooms: 'Bếp', status: 'ok' }] }))).toEqual({ ok: 'Bếp', problem: null });
  const mixed = sensorText(
    state({
      sensors: [
        { rooms: 'Bếp', status: 'offline' },
        { rooms: '', status: 'no_motion' },
      ],
    })
  );
  expect(mixed.ok).toBeNull();
  expect(mixed.problem).toBe(
    'Không canh được: Bếp (mất kết nối); chưa gán phòng (không có số liệu chuyển động).'
  );
});
