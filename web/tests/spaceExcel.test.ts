import { expect, test } from 'vitest';
import type { Device, Room } from '../src/types/smarthome';
import { normalizeExcelKey } from '../src/utils/excelHelpers';
import { buildImportPreview } from '../src/utils/spaceExcel';

const row = (rowNumber: number, data: Record<string, unknown>) => ({ sheetName: 'S', rowNumber, data });

test('nhận tên cột có dấu, viết hoa hay có khoảng trắng', () => {
  expect(normalizeExcelKey(' Tên Thiết Bị ')).toBe('tenthietbi');
  expect(normalizeExcelKey('Địa chỉ')).toBe('diachi');
});

test('đánh dấu thiết bị thiếu topic hoặc trùng topic', () => {
  const topics = ['smarthome/x/light', 'smarthome/x/fan', 'smarthome/x/fan', ''];
  const result = buildImportPreview(
    topics.map((t, i) => row(i + 2, { 'Tên thiết bị': `TB ${i}`, 'MQTT Topic': t })),
    { houses: [], rooms: [] as Room[], devices: [{ mqtt_topic: 'smarthome/X/light' } as Device] }
  );
  const list = Array.isArray(result) ? result : result.previewList;
  expect(list.map((p) => p.isValid)).toEqual([false, true, false, false]);
  expect(list[3].errorReason).toContain('Thiếu MQTT Topic');
});
