import React from 'react';
import type { Device, Room } from '../../../types/smarthome';
import { API_BASE, getAuthHeaders } from '../../../utils/api';
import { Button, Field } from '../../ui';
import { DeviceTypeOptions, RoomOptions } from './options';

interface DeviceEditFormProps {
  /** Bản nháp đang sửa, do DevicesTab giữ. */
  editingDevice: Device;
  setEditingDevice: (device: Device) => void;
  rooms: Room[];
  onClose: () => void;
  appendLog: (msg: string) => void;
  onRefresh: () => Promise<void>;
}

export function DeviceEditForm({
  editingDevice,
  setEditingDevice,
  rooms,
  onClose,
  appendLog,
  onRefresh,
}: DeviceEditFormProps) {
  const handleUpdateDevice = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!editingDevice.name.trim() || !editingDevice.mqtt_topic.trim()) return;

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
      onClose();
      onRefresh();
    } else {
      const err = await res.json().catch(() => ({}));
      alert(err.error || 'Không thể cập nhật thiết bị');
    }
  };

  return (
    <form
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
            <DeviceTypeOptions />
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
            <RoomOptions rooms={rooms} />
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
        <Button onClick={onClose}>Hủy</Button>
      </div>
    </form>
  );
}
