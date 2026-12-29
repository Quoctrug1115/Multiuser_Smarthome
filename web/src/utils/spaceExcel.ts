import type { Device, ExcelSpacePreviewItem, House, Room } from '../types/smarthome';
import { getXlsxLib, normalizeExcelKey } from './excelHelpers';

export interface SpaceData {
  houses: House[];
  rooms: Room[];
  devices: Device[];
}

export interface ExcelRow {
  sheetName: string;
  rowNumber: number;
  data: Record<string, unknown>;
}

/** Xuất nhà, phòng và thiết bị ra một file Excel hai sheet. */
export function exportSpaceExcel({ houses, rooms, devices }: SpaceData) {
  const xlsxLib = getXlsxLib();
  const workbook = xlsxLib.utils.book_new();

  const spaceRows: Record<string, unknown>[] = [];
  if (rooms.length > 0) {
    rooms.forEach((r, idx) => {
      const houseObj = houses.find((h) => h.id === r.house_id);
      spaceRows.push({
        STT: idx + 1,
        TenNha: r.house_name || houseObj?.name || 'Nhà chính',
        DiaChi: houseObj?.address || '',
        TenPhong: r.name,
        Tang: r.floor || 1,
      });
    });
  } else if (houses.length > 0) {
    houses.forEach((h, idx) => {
      spaceRows.push({
        STT: idx + 1,
        TenNha: h.name,
        DiaChi: h.address || '',
        TenPhong: '',
        Tang: 1,
      });
    });
  } else {
    spaceRows.push({
      STT: 1,
      TenNha: 'Nhà Quận 7',
      DiaChi: '123 Nguyễn Văn Linh',
      TenPhong: 'Phòng khách',
      Tang: 1,
    });
  }
  const spaceSheet = xlsxLib.utils.json_to_sheet(spaceRows);
  xlsxLib.utils.book_append_sheet(workbook, spaceSheet, 'Nha_Va_Phong');

  const deviceRows =
    devices.length > 0
      ? devices.map((d, idx) => ({
          STT: idx + 1,
          TenThietBi: d.name,
          LoaiThietBi: d.device_type,
          MqttTopic: d.mqtt_topic,
          Phong: d.room_name || '',
          TrangThai: d.is_on ? 'BẬT' : 'TẮT',
        }))
      : [
          {
            STT: 1,
            TenThietBi: 'Đèn trần phòng khách',
            LoaiThietBi: 'light',
            MqttTopic: 'smarthome/A4CF128B90E1/light',
            Phong: 'Phòng khách',
            TrangThai: 'TẮT',
          },
        ];
  const deviceSheet = xlsxLib.utils.json_to_sheet(deviceRows);
  xlsxLib.utils.book_append_sheet(workbook, deviceSheet, 'ThietBi_SmartHome');

  xlsxLib.writeFile(
    workbook,
    `SmartHome_Nha_Phong_ThietBi_${new Date().toISOString().slice(0, 10)}.xlsx`
  );
}

/** Chuyển danh sách thiết bị quét được qua MQTT Discovery thành bảng xem trước. */
export function buildDiscoveryPreview(
  foundList: Record<string, unknown>[],
  devices: Device[]
): ExcelSpacePreviewItem[] {
  const existingTopics = new Set(devices.map((d) => d.mqtt_topic.trim().toLowerCase()));
  return foundList.map(
    (item: Record<string, unknown>, idx: number) => {
      const topic = String(item.mqtt_topic || '').trim();
      const name = String(item.name || topic || `Thiết bị MQTT ${idx + 1}`).trim();
      const dType = String(item.device_type || 'switch').trim().toLowerCase();
      const isDup = existingTopics.has(topic.toLowerCase());
      return {
        id: `discover-${idx}-${topic}`,
        sheetName: 'MQTT Discovery',
        rowNumber: idx + 1,
        kind: 'device',
        name,
        deviceType: ['light', 'fan', 'ac', 'switch', 'sensor'].includes(dType)
          ? dType
          : 'switch',
        mqttTopic: topic,
        isValid: Boolean(topic) && !isDup,
        errorReason: !topic
          ? 'Thiếu MQTT Topic'
          : isDup
          ? 'Thiết bị đã được kết nối trong nhà'
          : undefined,
      };
    }
  );
}

/** Nhận diện từng dòng Excel là nhà, phòng hay thiết bị và đánh dấu dòng thiếu hoặc trùng. */
export function buildImportPreview(rawEntries: ExcelRow[], { houses, rooms, devices }: SpaceData) {
  const existingHouseNames = new Set(houses.map((h) => h.name.trim().toLowerCase()));
  const existingRoomKeys = new Set(
    rooms.map(
      (r) => `${(r.house_name || '').trim().toLowerCase()}::${r.name.trim().toLowerCase()}`
    )
  );
  const existingRoomNamesOnly = new Set(rooms.map((r) => r.name.trim().toLowerCase()));
  const existingDeviceTopics = new Set(devices.map((d) => d.mqtt_topic.trim().toLowerCase()));

  const seenHousesInFile = new Set<string>();
  const seenRoomsInFile = new Set<string>();
  const seenTopicsInFile = new Set<string>();
  const detectedColumns = new Set<string>();

  const previewList: ExcelSpacePreviewItem[] = [];

  rawEntries.forEach((entry, idx) => {
    const norm: Record<string, string> = {};
    Object.entries(entry.data).forEach(([k, v]) => {
      detectedColumns.add(k);
      norm[normalizeExcelKey(k)] = String(v ?? '').trim();
    });

    const houseName =
      norm['tennha'] || norm['nha'] || norm['house'] || norm['housename'] || '';
    const address = norm['diachi'] || norm['address'] || '';
    const roomName =
      norm['tenphong'] || norm['phong'] || norm['room'] || norm['roomname'] || '';
    const floorRaw = norm['tang'] || norm['floor'] || '1';
    const floor = Number.parseInt(floorRaw, 10) || 1;

    const deviceName =
      norm['tenthietbi'] || norm['thietbi'] || norm['device'] || norm['devicename'] || '';
    const mqttTopic = norm['mqtttopic'] || norm['topic'] || norm['mqtt'] || '';
    const rawDeviceType = (
      norm['loaithietbi'] ||
      norm['loai'] ||
      norm['devicetype'] ||
      norm['type'] ||
      'switch'
    ).toLowerCase();

    if (!houseName && !roomName && !deviceName && !mqttTopic) {
      return;
    }

    if (deviceName || mqttTopic) {
      let isValid = true;
      let errorReason = '';

      if (!deviceName) {
        isValid = false;
        errorReason = 'Thiếu tên thiết bị (TenThietBi)';
      } else if (!mqttTopic) {
        isValid = false;
        errorReason = 'Thiếu MQTT Topic (MqttTopic)';
      } else if (existingDeviceTopics.has(mqttTopic.toLowerCase())) {
        isValid = false;
        errorReason = 'MQTT Topic đã tồn tại trong nhà';
      } else if (seenTopicsInFile.has(mqttTopic.toLowerCase())) {
        isValid = false;
        errorReason = 'Trùng MQTT Topic ngay trong file Excel';
      }

      if (mqttTopic) seenTopicsInFile.add(mqttTopic.toLowerCase());

      const validTypes = ['light', 'fan', 'ac', 'switch', 'sensor'];
      const normalizedType = validTypes.includes(rawDeviceType) ? rawDeviceType : 'switch';

      previewList.push({
        id: `${entry.sheetName}-${entry.rowNumber}-${idx}`,
        sheetName: entry.sheetName,
        rowNumber: entry.rowNumber,
        kind: 'device',
        name: deviceName,
        houseName,
        roomName,
        deviceType: normalizedType,
        mqttTopic,
        isValid,
        errorReason: isValid ? undefined : errorReason,
      });
      return;
    }

    if (roomName) {
      const hKey = houseName.toLowerCase();
      const rKey = roomName.toLowerCase();
      const compositeKey = `${hKey}::${rKey}`;

      let isValid = true;
      let errorReason = '';

      const isDupInDb = hKey
        ? existingRoomKeys.has(compositeKey)
        : existingRoomNamesOnly.has(rKey);

      if (isDupInDb) {
        isValid = false;
        errorReason = `Phòng "${roomName}" đã tồn tại`;
      } else if (seenRoomsInFile.has(compositeKey)) {
        isValid = false;
        errorReason = 'Trùng tên phòng ngay trong file Excel';
      }

      seenRoomsInFile.add(compositeKey);

      previewList.push({
        id: `${entry.sheetName}-${entry.rowNumber}-${idx}`,
        sheetName: entry.sheetName,
        rowNumber: entry.rowNumber,
        kind: 'room',
        name: roomName,
        houseName: houseName || houses[0]?.name || 'Nhà chính',
        floor,
        isValid,
        errorReason: isValid ? undefined : errorReason,
      });
      return;
    }

    if (houseName) {
      const hKey = houseName.toLowerCase();
      let isValid = true;
      let errorReason = '';

      if (existingHouseNames.has(hKey)) {
        isValid = false;
        errorReason = `Ngôi nhà "${houseName}" đã tồn tại`;
      } else if (seenHousesInFile.has(hKey)) {
        isValid = false;
        errorReason = 'Trùng tên nhà ngay trong file Excel';
      }

      seenHousesInFile.add(hKey);

      previewList.push({
        id: `${entry.sheetName}-${entry.rowNumber}-${idx}`,
        sheetName: entry.sheetName,
        rowNumber: entry.rowNumber,
        kind: 'house',
        name: houseName,
        address,
        isValid,
        errorReason: isValid ? undefined : errorReason,
      });
    }
  });

  return { previewList, detectedColumns: Array.from(detectedColumns) };
}
