import { expect, test } from 'vitest';
import { formatVnd, parseAmount, readWatt } from '../src/components/ui/energy';

test('đọc số tiền và công suất người Việt hay gõ', () => {
  expect(parseAmount('500.000')).toBe(500000);
  expect(parseAmount('1,500,000 đ')).toBe(1500000);
  expect(parseAmount('500000')).toBe(500000);
  expect(parseAmount('2.536,5')).toBe(2536.5);
  expect(parseAmount('9,5')).toBe(9.5);
  expect(parseAmount('0.125')).toBe(0.125);
  expect(parseAmount('  ')).toBeNull();
  expect(parseAmount('500k')).toBeNaN();
  expect(parseAmount('-5')).toBeNaN();
});

test('công suất để trống là 0, gõ sai thì báo', () => {
  expect(readWatt('')).toBe(0);
  expect(readWatt('1.200')).toBe(1200);
  expect(() => readWatt('chín')).toThrow('Công suất phải là số');
});

test('viết số tiền', () => {
  expect(formatVnd(1234567.4)).toBe('1.234.567 đ');
});
