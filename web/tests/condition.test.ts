import { expect, test } from 'vitest';
import {
  RANGE_LABEL,
  TIME_LABEL,
  conditionText,
  metricOptions,
  newCondition,
  removeCondition,
} from '../src/utils/condition';

test('ghép câu điều kiện giống câu máy chủ hiểu', () => {
  const all = [newCondition('Chuyển động'), newCondition('Ánh sáng'), newCondition(RANGE_LABEL)];
  expect(conditionText(all)).toBe('Chuyển động == 1 và Ánh sáng < 300 và từ 18:00 đến 23:00');
  expect(conditionText([newCondition(TIME_LABEL)])).toBe('Thời gian đạt 23:00');
});

test('khung giờ phải đi kèm cảm biến, và chỉ có một điều kiện về giờ', () => {
  const temp = newCondition();
  expect(metricOptions([temp], 0)).not.toContain(RANGE_LABEL);
  expect(metricOptions([temp, newCondition('Độ ẩm')], 1)).toContain(RANGE_LABEL);
  expect(metricOptions([temp, newCondition(RANGE_LABEL)], 0)).not.toContain(TIME_LABEL);
  expect(conditionText(removeCondition([temp, newCondition(RANGE_LABEL)], 0))).toBe('Thời gian đạt 18:00');
});
