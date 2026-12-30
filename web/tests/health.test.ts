import { expect, test } from 'vitest';
import { appointmentStatus, formatDay, formatDays, formatValue, parseNumber, stockText } from '../src/utils/health';

test('đọc số người dùng gõ', () => {
  expect(parseNumber('36,8')).toBe(36.8);
  expect(parseNumber(' 120 ')).toBe(120);
  expect(parseNumber('')).toBeNull();
  expect(parseNumber('12o')).toBeNaN();
});

test('hiển thị số đo và ngày kiểu Việt Nam', () => {
  expect(formatValue({ value: 145, value2: 92 })).toBe('145/92');
  expect(formatValue({ value: 36.8, value2: null })).toBe('36,8');
  expect(formatDay('2026-12-21')).toBe('21/12/2026');
  expect(formatDays(127)).toBe('Hằng ngày');
  expect(formatDays(0b1000001)).toBe('T2, CN');
});

test('trạng thái lịch tái khám', () => {
  const text = (due_on: string, done = false) => appointmentStatus({ due_on, done }, '2026-12-31').text;
  expect(text('2026-12-30')).toBe('Đã đi khám chưa?');
  expect(text('2026-12-30', true)).toBe('Đã khám');
  expect(text('2026-12-31')).toBe('Hôm nay');
  expect(text('2027-01-01')).toBe('Ngày mai');
  expect(text('2027-01-10')).toBe('Còn 10 ngày');
});

test('số thuốc còn lại', () => {
  const text = (stock: number | null, covered_until: string | null, is_active = true) =>
    stockText({ stock, per_dose: 1, covered_until, is_active });
  expect(text(null, null)).toBeNull();
  expect(text(12.25, '2027-01-05')).toBe('Còn 12,25 viên, đủ đến 05/01/2027');
  expect(text(0.5, null)).toBe('Còn 0,5 viên, không đủ cho lần uống tới');
  expect(text(900, null)).toBe('Còn 900 viên, đủ hơn một năm');
  expect(text(12, null, false)).toBe('Còn 12 viên');
});
