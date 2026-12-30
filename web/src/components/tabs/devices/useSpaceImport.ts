import { useRef, useState } from 'react';
import type { ExcelSpacePreviewItem } from '../../../types/smarthome';
import { API_BASE, getAuthHeaders } from '../../../utils/api';
import { readAllExcelSheets } from '../../../utils/excelHelpers';
import {
  buildDiscoveryPreview,
  buildImportPreview,
  exportSpaceExcel,
  type ExcelRow,
  type SpaceData,
} from '../../../utils/spaceExcel';

interface SpaceImportOptions extends SpaceData {
  appendLog: (msg: string) => void;
  onRefresh: () => Promise<void>;
}

/** Nhập / xuất Excel và quét thiết bị: giữ bảng xem trước và tạo dữ liệu khi xác nhận. */
export function useSpaceImport({
  houses,
  rooms,
  devices,
  appendLog,
  onRefresh,
}: SpaceImportOptions) {
  const [discoveringDevices, setDiscoveringDevices] = useState(false);
  const fileInputRef = useRef<HTMLInputElement | null>(null);
  const [excelPreviewSpace, setExcelPreviewSpace] = useState<ExcelSpacePreviewItem[]>([]);
  const [spaceExcelFileName, setSpaceExcelFileName] = useState<string>('');
  const [isImportingSpace, setIsImportingSpace] = useState<boolean>(false);

  const handleDiscoverDevices = async () => {
    setDiscoveringDevices(true);
    try {
      const res = await fetch(`${API_BASE}/devices/discover`, {
        headers: getAuthHeaders(),
      });
      if (res.ok) {
        const data = await res.json();
        const foundList = Array.isArray(data)
          ? data
          : Array.isArray(data?.devices)
          ? data.devices
          : [];
        appendLog(`Quét MQTT Discovery: phát hiện ${foundList.length} thiết bị.`);
        if (foundList.length === 0) {
          alert('Hiện chưa có thiết bị mới nào phát tín hiệu trên topic smarthome/discovery.');
        } else {
          setSpaceExcelFileName('MQTT Discovery (ESP32)');
          setExcelPreviewSpace(buildDiscoveryPreview(foundList, devices));
        }
      }
    } finally {
      setDiscoveringDevices(false);
    }
  };

  const handleExportExcel = () => {
    exportSpaceExcel({ houses, rooms, devices });
    appendLog('Đã xuất file Excel Nhà, Phòng & Thiết bị (.xlsx).');
  };

  const handleImportExcel = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file) return;

    let rawEntries: ExcelRow[] = [];
    try {
      rawEntries = await readAllExcelSheets(file);
    } catch (err) {
      console.error('Parse space Excel error:', err);
      alert(`Lỗi đọc file Excel: ${(err as Error)?.message || 'File không hợp lệ'}`);
      if (fileInputRef.current) fileInputRef.current.value = '';
      return;
    }

    if (rawEntries.length === 0) {
      alert('File Excel trống, không có dòng dữ liệu nào.');
      if (fileInputRef.current) fileInputRef.current.value = '';
      return;
    }

    const { previewList, detectedColumns } = buildImportPreview(rawEntries, {
      houses,
      rooms,
      devices,
    });

    if (fileInputRef.current) fileInputRef.current.value = '';

    if (previewList.length === 0) {
      alert(
        `Không nhận diện được cột dữ liệu hợp lệ trong file "${file.name}".\n` +
          `Các cột đọc được: ${detectedColumns.join(', ') || '(Trống)'}\n\n` +
          `Gợi ý tên cột chuẩn:\n` +
          `• Nhà & Phòng: TenNha, DiaChi, TenPhong, Tang\n` +
          `• Thiết bị: TenThietBi, LoaiThietBi, MqttTopic, Phong`
      );
      return;
    }

    const validCount = previewList.filter((i) => i.isValid).length;
    setSpaceExcelFileName(file.name);
    setExcelPreviewSpace(previewList);
    appendLog(
      `Đã đọc file "${file.name}": ${validCount}/${previewList.length} mục Nhà/Phòng/Thiết bị hợp lệ.`
    );
  };

  const handleRemovePreviewSpaceItem = (id: string) => {
    setExcelPreviewSpace((prev) => {
      const next = prev.filter((item) => item.id !== id);
      if (next.length === 0) setSpaceExcelFileName('');
      return next;
    });
  };

  const handleConfirmImportSpaceItems = async () => {
    const validItems = excelPreviewSpace.filter((i) => i.isValid);
    if (validItems.length === 0) return;

    setIsImportingSpace(true);
    let createdCount = 0;
    const failedMap = new Map<string, string>();

    const houseNameToId = new Map<string, string>();
    houses.forEach((h) => houseNameToId.set(h.name.trim().toLowerCase(), h.id));

    // Nhớ mọi phòng đã có và vừa tạo, để dòng thiết bị dùng lại thay vì tạo thêm phòng trùng.
    // Hai nhà có thể có phòng cùng tên, nên tra theo nhà trước; chỉ tra theo tên khi dòng không ghi nhà.
    const roomKeyToId = new Map<string, string>();
    const roomNameToId = new Map<string, string>();
    rooms.forEach((r) => {
      const name = r.name.trim().toLowerCase();
      roomKeyToId.set(`${r.house_id}::${name}`, r.id);
      roomNameToId.set(name, r.id);
    });
    const rememberRoom = (houseId: string, roomName: string, roomId: string) => {
      const name = roomName.trim().toLowerCase();
      roomKeyToId.set(`${houseId}::${name}`, roomId);
      if (!roomNameToId.has(name)) roomNameToId.set(name, roomId);
    };

    const ensureHouseId = async (houseTitle?: string, addr = ''): Promise<string | null> => {
      const cleanName = (houseTitle || '').trim();
      if (!cleanName) {
        return houses[0]?.id || Array.from(houseNameToId.values())[0] || null;
      }
      const key = cleanName.toLowerCase();
      if (houseNameToId.has(key)) return houseNameToId.get(key)!;

      const res = await fetch(`${API_BASE}/houses`, {
        method: 'POST',
        headers: getAuthHeaders(),
        body: JSON.stringify({ name: cleanName, address: addr }),
      });
      if (res.ok) {
        const created = await res.json().catch(() => null);
        if (created?.id) {
          houseNameToId.set(key, created.id);
          return created.id;
        }
      }
      return houses[0]?.id || Array.from(houseNameToId.values())[0] || null;
    };

    try {
      for (const item of validItems.filter((i) => i.kind === 'house')) {
        const res = await fetch(`${API_BASE}/houses`, {
          method: 'POST',
          headers: getAuthHeaders(),
          body: JSON.stringify({ name: item.name, address: item.address || '' }),
        });
        if (res.ok) {
          const created = await res.json().catch(() => null);
          if (created?.id) {
            houseNameToId.set(item.name.trim().toLowerCase(), created.id);
          }
          createdCount++;
        } else {
          const err = await res.json().catch(() => ({}));
          failedMap.set(item.id, err.error || `Lỗi HTTP ${res.status}`);
        }
      }

      for (const item of validItems.filter((i) => i.kind === 'room')) {
        const targetHouseId = await ensureHouseId(item.houseName);
        if (!targetHouseId) {
          failedMap.set(item.id, 'Chưa có Ngôi nhà để gắn phòng');
          continue;
        }

        const res = await fetch(`${API_BASE}/rooms`, {
          method: 'POST',
          headers: getAuthHeaders(),
          body: JSON.stringify({
            house_id: targetHouseId,
            name: item.name,
            floor: item.floor || 1,
          }),
        });
        if (res.ok) {
          const created = await res.json().catch(() => null);
          if (created?.id) rememberRoom(targetHouseId, item.name, created.id);
          createdCount++;
        } else {
          const err = await res.json().catch(() => ({}));
          const rawMsg = String(err.error || `Lỗi HTTP ${res.status}`);
          const friendlyMsg =
            rawMsg.includes('devices_mqtt_topic_key') ||
            rawMsg.includes('idx_devices_owner_mqtt_topic')
              ? 'MQTT Topic này đã tồn tại trên hệ thống'
              : rawMsg;
          failedMap.set(item.id, friendlyMsg);
        }
      }

      for (const item of validItems.filter((i) => i.kind === 'device')) {
        let targetRoomId: string | null = null;
        if (item.roomName) {
          const rKey = item.roomName.trim().toLowerCase();
          const hId =
            item.houseName || !roomNameToId.has(rKey) ? await ensureHouseId(item.houseName) : null;
          const knownRoomId = item.houseName
            ? roomKeyToId.get(`${hId}::${rKey}`)
            : roomNameToId.get(rKey);
          if (knownRoomId) {
            targetRoomId = knownRoomId;
          } else if (hId) {
            const roomRes = await fetch(`${API_BASE}/rooms`, {
              method: 'POST',
              headers: getAuthHeaders(),
              body: JSON.stringify({ house_id: hId, name: item.roomName.trim(), floor: 1 }),
            });
            if (roomRes.ok) {
              const createdRoom = await roomRes.json().catch(() => null);
              if (createdRoom?.id) {
                rememberRoom(hId, item.roomName, createdRoom.id);
                targetRoomId = createdRoom.id;
              }
            }
          }
        }

        const res = await fetch(`${API_BASE}/devices`, {
          method: 'POST',
          headers: getAuthHeaders(),
          body: JSON.stringify({
            name: item.name,
            device_type: item.deviceType || 'switch',
            mqtt_topic: item.mqttTopic,
            room_id: targetRoomId,
          }),
        });
        if (res.ok) {
          createdCount++;
        } else {
          const err = await res.json().catch(() => ({}));
          failedMap.set(item.id, err.error || `Lỗi HTTP ${res.status}`);
        }
      }

      appendLog(`Đã nhập thành công ${createdCount} mục Nhà/Phòng/Thiết bị từ Excel.`);
      await onRefresh();

      if (failedMap.size === 0) {
        setExcelPreviewSpace([]);
        setSpaceExcelFileName('');
      } else {
        setExcelPreviewSpace((prev) =>
          prev
            .filter((item) => !item.isValid || failedMap.has(item.id))
            .map((item) =>
              failedMap.has(item.id)
                ? { ...item, isValid: false, errorReason: failedMap.get(item.id) }
                : item
            )
        );
      }
    } finally {
      setIsImportingSpace(false);
    }
  };

  const handleCancelPreview = () => {
    setExcelPreviewSpace([]);
    setSpaceExcelFileName('');
  };

  return {
    fileInputRef,
    discoveringDevices,
    excelPreviewSpace,
    spaceExcelFileName,
    isImportingSpace,
    handleDiscoverDevices,
    handleExportExcel,
    handleImportExcel,
    handleRemovePreviewSpaceItem,
    handleConfirmImportSpaceItems,
    handleCancelPreview,
  };
}
