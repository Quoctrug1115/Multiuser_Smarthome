import { expect, test } from 'vitest';
import { formatDay, formatDays, formatValue, parseNumber } from '../src/utils/health';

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
