import React, { useMemo, useRef, useState } from 'react';
import { Download, Pencil, Plus, Radar, Trash2, Upload, X } from 'lucide-react';
import type {
  Device,
  ExcelSpacePreviewItem,
  House,
  Room,
  SensorData,
} from '../../types/smarthome';
import { API_BASE, getAuthHeaders } from '../../utils/api';
import { getXlsxLib, normalizeExcelKey, readAllExcelSheets } from '../../utils/excelHelpers';
import { DeviceTile } from '../DeviceTile';
import { Badge, Button, EmptyState, Field, PageHeader, Panel } from '../ui';

interface DevicesTabProps {
  houses: House[];
  rooms: Room[];
  devices: Device[];
  sensorData: SensorData | null;
  isOwnerOrAdmin: boolean;
  appendLog: (msg: string) => void;
  onRefresh: () => Promise<void>;
  onToggleDevice: (device: Device) => void;
}

export function DevicesTab({
  houses,
  rooms,
  devices,
  sensorData,
  isOwnerOrAdmin,
  appendLog,
  onRefresh,
  onToggleDevice,
}: DevicesTabProps) {
  const hasLiveSensor = sensorData !== null && devices.length > 0;

  // Filter states
  const [selectedHouseId, setSelectedHouseId] = useState<string | null>(null);
  const [selectedRoomId, setSelectedRoomId] = useState<string | null>(null);

  // House form & edit
  const [newHouseName, setNewHouseName] = useState('');
  const [newHouseAddress, setNewHouseAddress] = useState('');
  const [editingHouse, setEditingHouse] = useState<House | null>(null);

  // Room form & edit
  const [newRoomHouseId, setNewRoomHouseId] = useState('');
  const [newRoomName, setNewRoomName] = useState('');
  const [newRoomFloor, setNewRoomFloor] = useState(1);
  const [editingRoom, setEditingRoom] = useState<Room | null>(null);

  // Device form, edit & discovery
  const [newDeviceName, setNewDeviceName] = useState('');
  const [newDeviceType, setNewDeviceType] = useState('light');
  const [newDeviceTopic, setNewDeviceTopic] = useState('');
  const [newDeviceRoomId, setNewDeviceRoomId] = useState('');
  const [editingDevice, setEditingDevice] = useState<Device | null>(null);
  const [discoveringDevices, setDiscoveringDevices] = useState(false);

  // Excel Preview States
  const fileInputRef = useRef<HTMLInputElement | null>(null);
  const [excelPreviewSpace, setExcelPreviewSpace] = useState<ExcelSpacePreviewItem[]>([]);
  const [spaceExcelFileName, setSpaceExcelFileName] = useState<string>('');
  const [isImportingSpace, setIsImportingSpace] = useState<boolean>(false);

  // ==================== HOUSE HANDLERS ====================
  const handleCreateHouse = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!newHouseName.trim()) return;

    const res = await fetch(`${API_BASE}/houses`, {
      method: 'POST',
      headers: getAuthHeaders(),
      body: JSON.stringify({ name: newHouseName.trim(), address: newHouseAddress.trim() }),
    });
    if (res.ok) {
      appendLog(`Đã thêm ngôi nhà "${newHouseName.trim()}".`);
      setNewHouseName('');
      setNewHouseAddress('');
      onRefresh();
    } else {
      const err = await res.json().catch(() => ({}));
      alert(err.error || 'Không thể tạo ngôi nhà');
    }
  };

  const handleUpdateHouse = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!editingHouse || !editingHouse.name.trim()) return;

    const res = await fetch(`${API_BASE}/houses/${editingHouse.id}`, {
      method: 'PUT',
      headers: getAuthHeaders(),
      body: JSON.stringify({
        name: editingHouse.name.trim(),
        address: editingHouse.address.trim(),
      }),
    });
    if (res.ok) {
      appendLog(`Đã cập nhật thông tin nhà "${editingHouse.name.trim()}".`);
      setEditingHouse(null);
      onRefresh();
    } else {
      const err = await res.json().catch(() => ({}));
      alert(err.error || 'Không thể cập nhật ngôi nhà');
    }
  };

  const handleDeleteHouse = async (house: House) => {
    if (!confirm(`Xóa ngôi nhà "${house.name}" và toàn bộ phòng bên trong?`)) return;
    const res = await fetch(`${API_BASE}/houses/${house.id}`, {
      method: 'DELETE',
      headers: getAuthHeaders(),
    });
    if (res.ok) {
      if (selectedHouseId === house.id) setSelectedHouseId(null);
      appendLog(`Đã xóa ngôi nhà "${house.name}".`);
      onRefresh();
    }
  };

  // ==================== ROOM HANDLERS ====================
  const handleCreateRoom = async (e: React.FormEvent) => {
    e.preventDefault();
    const targetHouse = newRoomHouseId || houses[0]?.id;
    if (!targetHouse || !newRoomName.trim()) {
      alert('Vui lòng tạo ít nhất 1 Ngôi nhà trước khi thêm phòng.');
      return;
    }

    const res = await fetch(`${API_BASE}/rooms`, {
      method: 'POST',
      headers: getAuthHeaders(),
      body: JSON.stringify({
        house_id: targetHouse,
        name: newRoomName.trim(),
        floor: Number(newRoomFloor) || 1,
      }),
    });
    if (res.ok) {
      appendLog(`Đã thêm phòng "${newRoomName.trim()}".`);
      setNewRoomName('');
      onRefresh();
    } else {
      const err = await res.json().catch(() => ({}));
      alert(err.error || 'Không thể tạo phòng');
    }
  };

  const handleUpdateRoom = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!editingRoom || !editingRoom.name.trim()) return;

    const res = await fetch(`${API_BASE}/rooms/${editingRoom.id}`, {
      method: 'PUT',
      headers: getAuthHeaders(),
      body: JSON.stringify({
        house_id: editingRoom.house_id,
        name: editingRoom.name.trim(),
        floor: Number(editingRoom.floor) || 1,
      }),
    });
    if (res.ok) {
      appendLog(`Đã cập nhật phòng "${editingRoom.name.trim()}".`);
      setEditingRoom(null);
      onRefresh();
    } else {
      const err = await res.json().catch(() => ({}));
      alert(err.error || 'Không thể cập nhật phòng');
    }
  };

  const handleDeleteRoom = async (room: Room) => {
    if (!confirm(`Xóa phòng "${room.name}"? Các thiết bị sẽ chuyển về Chưa phân phòng.`)) return;
    const res = await fetch(`${API_BASE}/rooms/${room.id}`, {
      method: 'DELETE',
      headers: getAuthHeaders(),
    });
    if (res.ok) {
      if (selectedRoomId === room.id) setSelectedRoomId(null);
      appendLog(`Đã xóa phòng "${room.name}".`);
      onRefresh();
    }
  };

  // ==================== DEVICE HANDLERS ====================
  const handleCreateDevice = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!newDeviceName.trim() || !newDeviceTopic.trim()) return;

    const res = await fetch(`${API_BASE}/devices`, {
      method: 'POST',
      headers: getAuthHeaders(),
      body: JSON.stringify({
        name: newDeviceName.trim(),
        device_type: newDeviceType,
        mqtt_topic: newDeviceTopic.trim(),
        room_id: newDeviceRoomId || null,
      }),
    });
    if (res.ok) {
      appendLog(`Đã thêm thiết bị "${newDeviceName.trim()}".`);
      setNewDeviceName('');
      setNewDeviceTopic('');
      onRefresh();
    } else {
      const err = await res.json().catch(() => ({}));
      alert(err.error || 'Không thể thêm thiết bị');
    }
  };

  const handleUpdateDevice = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!editingDevice || !editingDevice.name.trim() || !editingDevice.mqtt_topic.trim()) return;

    const res = await fetch(`${API_BASE}/devices/${editingDevice.id}`, {
      method: 'PUT',
      headers: getAuthHeaders(),
      body: JSON.stringify({
        name: editingDevice.name.trim(),
        device_type: editingDevice.device_type,
        mqtt_topic: editingDevice.mqtt_topic.trim(),
        room_id: editingDevice.room_id || null,
      }),
    });
    if (res.ok) {
      appendLog(`Đã cập nhật thiết bị "${editingDevice.name.trim()}".`);
      setEditingDevice(null);
      onRefresh();
    } else {
      const err = await res.json().catch(() => ({}));
      alert(err.error || 'Không thể cập nhật thiết bị');
    }
  };

  const handleDeleteDevice = async (device: Device) => {
    if (!confirm(`Xóa thiết bị "${device.name}"?`)) return;
    const res = await fetch(`${API_BASE}/devices/${device.id}`, {
      method: 'DELETE',
      headers: getAuthHeaders(),
    });
    if (res.ok) {
      appendLog(`Đã xóa thiết bị "${device.name}".`);
      onRefresh();
    }
  };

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
          const existingTopics = new Set(devices.map((d) => d.mqtt_topic.trim().toLowerCase()));
          const previewDiscovered: ExcelSpacePreviewItem[] = foundList.map(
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
          setSpaceExcelFileName('MQTT Discovery (ESP32)');
          setExcelPreviewSpace(previewDiscovered);
        }
      }
    } finally {
      setDiscoveringDevices(false);
    }
  };

  // ==================== EXCEL EXPORT & IMPORT ====================
  const handleExportExcel = () => {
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
    appendLog('Đã xuất file Excel Nhà, Phòng & Thiết bị (.xlsx).');
  };

  const handleImportExcel = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file) return;

    let rawEntries: { sheetName: string; rowNumber: number; data: Record<string, unknown> }[] = [];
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

    if (fileInputRef.current) fileInputRef.current.value = '';

    if (previewList.length === 0) {
      alert(
        `Không nhận diện được cột dữ liệu hợp lệ trong file "${file.name}".\n` +
          `Các cột đọc được: ${Array.from(detectedColumns).join(', ') || '(Trống)'}\n\n` +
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

    const roomNameToId = new Map<string, string>();
    rooms.forEach((r) => roomNameToId.set(r.name.trim().toLowerCase(), r.id));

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
          if (roomNameToId.has(rKey)) {
            targetRoomId = roomNameToId.get(rKey)!;
          } else {
            const hId = await ensureHouseId(item.houseName);
            if (hId) {
              const roomRes = await fetch(`${API_BASE}/rooms`, {
                method: 'POST',
                headers: getAuthHeaders(),
                body: JSON.stringify({ house_id: hId, name: item.roomName.trim(), floor: 1 }),
              });
              if (roomRes.ok) {
                const createdRoom = await roomRes.json().catch(() => null);
                if (createdRoom?.id) {
                  roomNameToId.set(rKey, createdRoom.id);
                  targetRoomId = createdRoom.id;
                }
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

  // ==================== FILTERED LISTS ====================
  const filteredRooms = useMemo(() => {
    if (!selectedHouseId) return rooms;
    return rooms.filter((r) => r.house_id === selectedHouseId);
  }, [rooms, selectedHouseId]);

  const filteredDevices = useMemo(() => {
    if (selectedRoomId) {
      return devices.filter((d) => d.room_id === selectedRoomId);
    }
    if (selectedHouseId) {
      const roomIdsInHouse = new Set(
        rooms.filter((r) => r.house_id === selectedHouseId).map((r) => r.id)
      );
      return devices.filter((d) => d.room_id && roomIdsInHouse.has(d.room_id));
    }
    return devices;
  }, [devices, rooms, selectedHouseId, selectedRoomId]);

  const deviceTypeOptions = (
    <>
      <option value="light">Đèn (light)</option>
      <option value="fan">Quạt (fan)</option>
      <option value="ac">Điều hòa (ac)</option>
      <option value="switch">Công tắc (switch)</option>
      <option value="sensor">Cảm biến (sensor)</option>
    </>
  );

  const roomOptions = (
    <>
      <option value="">Chưa phân phòng</option>
      {rooms.map((r) => (
        <option key={r.id} value={r.id}>
          {r.name} ({r.house_name || 'Nhà'})
        </option>
      ))}
    </>
  );

  const validCount = excelPreviewSpace.filter((i) => i.isValid).length;
  const invalidCount = excelPreviewSpace.length - validCount;

  return (
    <>
      <PageHeader
        title="Quản lý Không gian Nhà, Phòng & Thiết bị IoT"
        hint="Hỗ trợ nhập/xuất hàng loạt qua Excel (Sheet 1: TenNha, DiaChi, TenPhong, Tang • Sheet 2: TenThietBi, LoaiThietBi, MqttTopic, Phong)"
      >
        {isOwnerOrAdmin && (
          <>
            <Button disabled={discoveringDevices} onClick={handleDiscoverDevices}>
              <Radar size={16} /> {discoveringDevices ? 'Đang quét...' : 'Quét thiết bị'}
            </Button>
            <input
              ref={fileInputRef}
              type="file"
              accept=".xlsx,.xls,.csv"
              onChange={handleImportExcel}
              className="hidden"
            />
            <Button onClick={() => fileInputRef.current?.click()}>
              <Upload size={16} /> Nhập Excel
            </Button>
            <Button onClick={handleExportExcel}>
              <Download size={16} /> Xuất Excel
            </Button>
          </>
        )}
      </PageHeader>

      {/* Bảng xem trước khi nhập Excel / quét thiết bị */}
      {excelPreviewSpace.length > 0 && (
        <Panel className="space-y-4 p-5">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div>
              <h2 className="text-base font-semibold">
                Danh sách kiểm tra dữ liệu từ: {spaceExcelFileName}
              </h2>
              <div className="mt-1 flex flex-wrap items-center gap-2 text-[0.8125rem] text-muted">
                <span>
                  Tổng cộng: <strong className="text-ink">{excelPreviewSpace.length}</strong> dòng
                </span>
                <Badge tone="accent">Hợp lệ: {validCount}</Badge>
                {invalidCount > 0 && (
                  <Badge tone="danger">Không hợp lệ / Đã tồn tại: {invalidCount}</Badge>
                )}
              </div>
            </div>

            <div className="flex flex-wrap items-center gap-2">
              <Button
                disabled={isImportingSpace}
                onClick={() => {
                  setExcelPreviewSpace([]);
                  setSpaceExcelFileName('');
                }}
              >
                Hủy bỏ
              </Button>
              <Button
                variant="primary"
                disabled={validCount === 0 || isImportingSpace}
                onClick={handleConfirmImportSpaceItems}
              >
                {isImportingSpace ? 'Đang tạo dữ liệu...' : `Xác nhận tạo ${validCount} mục hợp lệ`}
              </Button>
            </div>
          </div>

          <div className="max-h-72 overflow-auto rounded-2xl border border-line">
            <table className="data-table text-[0.8125rem]">
              <thead className="sticky top-0">
                <tr>
                  <th>Nguồn / Dòng</th>
                  <th>Phân loại</th>
                  <th>Tên mục</th>
                  <th>Chi tiết (Nhà / Phòng / Topic)</th>
                  <th>Trạng thái kiểm tra</th>
                  <th className="text-right">Bỏ</th>
                </tr>
              </thead>
              <tbody>
                {excelPreviewSpace.map((item) => (
                  <tr key={item.id}>
                    <td className="whitespace-nowrap text-muted">
                      {item.sheetName} #{item.rowNumber}
                    </td>
                    <td className="whitespace-nowrap">{KIND_LABELS[item.kind]}</td>
                    <td className="font-semibold">
                      {item.name || <span className="text-danger">(Trống)</span>}
                    </td>
                    <td className="text-muted">
                      {item.kind === 'house' && (item.address || 'Không có địa chỉ')}
                      {item.kind === 'room' && `Nhà: ${item.houseName} • Tầng ${item.floor || 1}`}
                      {item.kind === 'device' &&
                        `${item.mqttTopic || 'Thiếu topic'} • ${
                          item.roomName ? `Phòng: ${item.roomName}` : 'Chưa phân phòng'
                        } (${item.deviceType})`}
                    </td>
                    <td className={`font-medium ${item.isValid ? 'text-accent' : 'text-danger'}`}>
                      {item.isValid ? 'Hợp lệ (Sẵn sàng tạo)' : item.errorReason}
                    </td>
                    <td className="text-right">
                      <Button
                        variant="ghost"
                        size="icon"
                        onClick={() => handleRemovePreviewSpaceItem(item.id)}
                        title="Loại khỏi danh sách nhập"
                        aria-label={`Loại ${item.name || 'dòng này'} khỏi danh sách nhập`}
                      >
                        <X size={16} />
                      </Button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </Panel>
      )}

      {/* Biểu mẫu tạo nhà / phòng / thiết bị; tự mở khi chưa có thiết bị nào */}
      {isOwnerOrAdmin && (
        <details open={devices.length === 0} className="group glass">
          <summary className="flex min-h-12 cursor-pointer list-none items-center gap-2 rounded-3xl px-5 font-semibold [&::-webkit-details-marker]:hidden">
            <Plus size={18} className="text-accent transition-transform duration-150 group-open:rotate-45" aria-hidden="true" />
            Thêm nhà, phòng, thiết bị
          </summary>
          <div className="grid grid-cols-1 border-t border-line max-lg:divide-y lg:grid-cols-3 lg:divide-x divide-line">
            <form onSubmit={handleCreateHouse} className="flex flex-col gap-3 p-5">
              <h3 className="font-semibold">Thêm Ngôi nhà</h3>
              <Field label="Tên nhà">
                <input
                  type="text"
                  required
                  value={newHouseName}
                  onChange={(e) => setNewHouseName(e.target.value)}
                  placeholder="VD: Nhà Quận 7"
                  className="field"
                />
              </Field>
              <Field label="Địa chỉ (Tùy chọn)">
                <input
                  type="text"
                  value={newHouseAddress}
                  onChange={(e) => setNewHouseAddress(e.target.value)}
                  className="field"
                />
              </Field>
              <Button type="submit" className="mt-auto w-full">
                Tạo Ngôi nhà
              </Button>
            </form>

            <form onSubmit={handleCreateRoom} className="flex flex-col gap-3 p-5">
              <h3 className="font-semibold">Thêm Phòng</h3>
              <Field label="Ngôi nhà">
                <select
                  value={newRoomHouseId || houses[0]?.id || ''}
                  onChange={(e) => setNewRoomHouseId(e.target.value)}
                  className="field"
                >
                  <option value="">-- Chọn ngôi nhà --</option>
                  {houses.map((h) => (
                    <option key={h.id} value={h.id}>
                      {h.name}
                    </option>
                  ))}
                </select>
              </Field>
              <div className="grid grid-cols-3 gap-2">
                <Field label="Tên phòng" className="col-span-2">
                  <input
                    type="text"
                    required
                    value={newRoomName}
                    onChange={(e) => setNewRoomName(e.target.value)}
                    placeholder="VD: Phòng khách"
                    className="field"
                  />
                </Field>
                <Field label="Tầng">
                  <input
                    type="number"
                    value={newRoomFloor}
                    onChange={(e) => setNewRoomFloor(Number(e.target.value))}
                    className="field"
                  />
                </Field>
              </div>
              <Button type="submit" className="mt-auto w-full">
                Tạo Phòng
              </Button>
            </form>

            <form onSubmit={handleCreateDevice} className="flex flex-col gap-3 p-5">
              <h3 className="font-semibold">Thêm Thiết bị IoT</h3>
              <div className="grid grid-cols-2 gap-2">
                <Field label="Tên thiết bị">
                  <input
                    type="text"
                    required
                    value={newDeviceName}
                    onChange={(e) => setNewDeviceName(e.target.value)}
                    className="field"
                  />
                </Field>
                <Field label="Loại thiết bị">
                  <select
                    value={newDeviceType}
                    onChange={(e) => setNewDeviceType(e.target.value)}
                    className="field"
                  >
                    {deviceTypeOptions}
                  </select>
                </Field>
                <Field label="MQTT Topic">
                  <input
                    type="text"
                    required
                    value={newDeviceTopic}
                    onChange={(e) => setNewDeviceTopic(e.target.value)}
                    placeholder="smarthome/{chip_id}/light"
                    className="field"
                  />
                </Field>
                <Field label="Phòng">
                  <select
                    value={newDeviceRoomId}
                    onChange={(e) => setNewDeviceRoomId(e.target.value)}
                    className="field"
                  >
                    {roomOptions}
                  </select>
                </Field>
              </div>
              <Button type="submit" className="mt-auto w-full">
                Kết nối Thiết bị
              </Button>
            </form>
          </div>
        </details>
      )}

      {/* Bộ lọc nhà và phòng */}
      <Panel className="divide-y divide-line">
        <div className="space-y-3 p-4 sm:px-5">
          <h2 className="font-semibold">Danh sách ngôi nhà</h2>
          <div className="flex flex-wrap gap-2">
            <FilterChip
              label={`Tất cả nhà (${houses.length})`}
              selected={selectedHouseId === null}
              onSelect={() => {
                setSelectedHouseId(null);
                setSelectedRoomId(null);
              }}
            />
            {houses.map((h) => (
              <FilterChip
                key={h.id}
                label={h.name}
                selected={selectedHouseId === h.id}
                onSelect={() => {
                  setSelectedHouseId(h.id);
                  setSelectedRoomId(null);
                }}
                kind="nhà"
                onEdit={isOwnerOrAdmin ? () => setEditingHouse(h) : undefined}
                onDelete={isOwnerOrAdmin ? () => handleDeleteHouse(h) : undefined}
              />
            ))}
          </div>

          {editingHouse && (
            <form
              onSubmit={handleUpdateHouse}
              aria-label="Sửa Ngôi nhà"
              className="flex flex-wrap items-end gap-3 rounded-2xl border border-accent bg-sunken p-4"
            >
              <Field label="Sửa tên nhà" className="grow basis-48">
                <input
                  type="text"
                  required
                  value={editingHouse.name}
                  onChange={(e) => setEditingHouse({ ...editingHouse, name: e.target.value })}
                  className="field"
                />
              </Field>
              <Field label="Địa chỉ" className="grow basis-48">
                <input
                  type="text"
                  value={editingHouse.address || ''}
                  onChange={(e) => setEditingHouse({ ...editingHouse, address: e.target.value })}
                  className="field"
                />
              </Field>
              <Button type="submit" variant="primary">
                Lưu
              </Button>
              <Button onClick={() => setEditingHouse(null)}>Hủy</Button>
            </form>
          )}
        </div>

        <div className="space-y-3 p-4 sm:px-5">
          <h2 className="font-semibold">Danh sách phòng</h2>
          <div className="flex flex-wrap gap-2">
            <FilterChip
              label={`Tất cả phòng (${filteredRooms.length})`}
              selected={selectedRoomId === null}
              onSelect={() => setSelectedRoomId(null)}
            />
            {filteredRooms.map((r) => (
              <FilterChip
                key={r.id}
                label={`${r.name} (T${r.floor})`}
                selected={selectedRoomId === r.id}
                onSelect={() => setSelectedRoomId(r.id)}
                kind="phòng"
                onEdit={isOwnerOrAdmin ? () => setEditingRoom(r) : undefined}
                onDelete={isOwnerOrAdmin ? () => handleDeleteRoom(r) : undefined}
              />
            ))}
          </div>

          {editingRoom && (
            <form
              onSubmit={handleUpdateRoom}
              aria-label="Sửa Phòng"
              className="flex flex-wrap items-end gap-3 rounded-2xl border border-accent bg-sunken p-4"
            >
              <Field label="Ngôi nhà" className="grow basis-44">
                <select
                  value={editingRoom.house_id}
                  onChange={(e) => setEditingRoom({ ...editingRoom, house_id: e.target.value })}
                  className="field"
                >
                  {houses.map((h) => (
                    <option key={h.id} value={h.id}>
                      {h.name}
                    </option>
                  ))}
                </select>
              </Field>
              <Field label="Sửa tên phòng" className="grow basis-44">
                <input
                  type="text"
                  required
                  value={editingRoom.name}
                  onChange={(e) => setEditingRoom({ ...editingRoom, name: e.target.value })}
                  className="field"
                />
              </Field>
              <Field label="Tầng" className="w-20">
                <input
                  type="number"
                  value={editingRoom.floor}
                  onChange={(e) => setEditingRoom({ ...editingRoom, floor: Number(e.target.value) })}
                  className="field"
                />
              </Field>
              <Button type="submit" variant="primary">
                Lưu
              </Button>
              <Button onClick={() => setEditingRoom(null)}>Hủy</Button>
            </form>
          )}
        </div>
      </Panel>

      {/* Lưới thiết bị */}
      {filteredDevices.length === 0 ? (
        <EmptyState>Chưa có thiết bị nào trong khu vực này.</EmptyState>
      ) : (
        <div className="grid grid-cols-1 gap-3 md:grid-cols-2 xl:grid-cols-3">
          {filteredDevices.map((dev) => {
            if (editingDevice?.id === dev.id) {
              return (
                <form
                  key={dev.id}
                  onSubmit={handleUpdateDevice}
                  className="flex flex-col gap-3 glass border-accent! p-4"
                >
                  <h3 className="font-semibold">Chỉnh sửa thiết bị</h3>
                  <Field label="Tên thiết bị">
                    <input
                      type="text"
                      required
                      value={editingDevice.name}
                      onChange={(e) => setEditingDevice({ ...editingDevice, name: e.target.value })}
                      className="field"
                    />
                  </Field>
                  <div className="grid grid-cols-2 gap-2">
                    <Field label="Loại thiết bị">
                      <select
                        value={editingDevice.device_type}
                        onChange={(e) =>
                          setEditingDevice({ ...editingDevice, device_type: e.target.value })
                        }
                        className="field"
                      >
                        {deviceTypeOptions}
                      </select>
                    </Field>
                    <Field label="Phòng">
                      <select
                        value={editingDevice.room_id || ''}
                        onChange={(e) =>
                          setEditingDevice({ ...editingDevice, room_id: e.target.value || null })
                        }
                        className="field"
                      >
                        {roomOptions}
                      </select>
                    </Field>
                  </div>
                  <Field label="MQTT Topic">
                    <input
                      type="text"
                      required
                      value={editingDevice.mqtt_topic}
                      onChange={(e) =>
                        setEditingDevice({ ...editingDevice, mqtt_topic: e.target.value })
                      }
                      placeholder="smarthome/devices/..."
                      className="field"
                    />
                  </Field>
                  <div className="grid grid-cols-2 gap-2 pt-1">
                    <Button type="submit" variant="primary">
                      Lưu thay đổi
                    </Button>
                    <Button onClick={() => setEditingDevice(null)}>Hủy</Button>
                  </div>
                </form>
              );
            }

            return (
              <DeviceTile
                key={dev.id}
                detailed
                device={dev}
                sensorData={hasLiveSensor ? sensorData : null}
                onToggle={() => onToggleDevice(dev)}
                actions={
                  isOwnerOrAdmin && (
                    <>
                      <Button
                        variant="ghost"
                        size="icon"
                        onClick={() => setEditingDevice({ ...dev })}
                        title="Sửa"
                        aria-label={`Sửa ${dev.name}`}
                      >
                        <Pencil size={16} />
                      </Button>
                      <Button
                        variant="danger"
                        size="icon"
                        onClick={() => handleDeleteDevice(dev)}
                        title="Xóa"
                        aria-label={`Xóa ${dev.name}`}
                      >
                        <Trash2 size={16} />
                      </Button>
                    </>
                  )
                }
              />
            );
          })}
        </div>
      )}
    </>
  );
}

const KIND_LABELS = { house: 'Ngôi nhà', room: 'Phòng', device: 'Thiết bị' };

interface FilterChipProps {
  label: string;
  selected: boolean;
  onSelect: () => void;
  kind?: string;
  onEdit?: () => void;
  onDelete?: () => void;
}

function FilterChip({ label, selected, onSelect, kind, onEdit, onDelete }: FilterChipProps) {
  const action =
    'flex size-8 items-center justify-center rounded-full transition-colors duration-150';
  return (
    <div
      className={`inline-flex min-h-10 max-w-full items-center rounded-full border text-sm transition-colors duration-150 ${
        selected ? 'border-accent bg-accent-soft text-accent' : 'border-control text-ink hover:border-accent'
      }`}
    >
      <button
        type="button"
        aria-pressed={selected}
        onClick={onSelect}
        className="min-h-10 min-w-0 truncate rounded-full px-4 font-semibold"
      >
        {label}
      </button>
      {onEdit && (
        <button
          type="button"
          onClick={onEdit}
          title={`Sửa ${kind}`}
          aria-label={`Sửa ${kind} ${label}`}
          className={`${action} shrink-0 text-muted hover:bg-canvas hover:text-ink`}
        >
          <Pencil size={14} />
        </button>
      )}
      {onDelete && (
        <button
          type="button"
          onClick={onDelete}
          title={`Xóa ${kind}`}
          aria-label={`Xóa ${kind} ${label}`}
          className={`${action} mr-1 shrink-0 text-danger hover:bg-danger-soft`}
        >
          <Trash2 size={14} />
        </button>
      )}
    </div>
  );
}
