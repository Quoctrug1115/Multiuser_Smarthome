import React, { useState } from 'react';
import { Plus } from 'lucide-react';
import type { House, Room } from '../../../types/smarthome';
import { API_BASE, errorText, getAuthHeaders } from '../../../utils/api';
import { Button, Field } from '../../ui';
import { readWatt } from '../../ui/energy';
import { DeviceTypeOptions, RoomOptions } from './options';

interface AddFormsProps {
  houses: House[];
  rooms: Room[];
  /** Tự mở khi chưa có thiết bị nào. */
  defaultOpen: boolean;
  appendLog: (msg: string) => void;
  onRefresh: () => Promise<void>;
}

/** Biểu mẫu tạo nhà / phòng / thiết bị. */
export function AddForms({ houses, rooms, defaultOpen, appendLog, onRefresh }: AddFormsProps) {
  const [newHouseName, setNewHouseName] = useState('');
  const [newHouseAddress, setNewHouseAddress] = useState('');

  const [newRoomHouseId, setNewRoomHouseId] = useState('');
  const [newRoomName, setNewRoomName] = useState('');
  const [newRoomFloor, setNewRoomFloor] = useState(1);

  const [newDeviceName, setNewDeviceName] = useState('');
  const [newDeviceType, setNewDeviceType] = useState('light');
  const [newDeviceTopic, setNewDeviceTopic] = useState('');
  const [newDeviceRoomId, setNewDeviceRoomId] = useState('');
  const [newDeviceWatt, setNewDeviceWatt] = useState('');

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

  const handleCreateDevice = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!newDeviceName.trim() || !newDeviceTopic.trim()) return;
    let ratedWatt: number;
    try {
      ratedWatt = readWatt(newDeviceWatt);
    } catch (err) {
      alert(errorText(err));
      return;
    }

    const res = await fetch(`${API_BASE}/devices`, {
      method: 'POST',
      headers: getAuthHeaders(),
      body: JSON.stringify({
        name: newDeviceName.trim(),
        device_type: newDeviceType,
        mqtt_topic: newDeviceTopic.trim(),
        room_id: newDeviceRoomId || null,
        rated_watt: ratedWatt,
      }),
    });
    if (res.ok) {
      appendLog(`Đã thêm thiết bị "${newDeviceName.trim()}".`);
      setNewDeviceName('');
      setNewDeviceTopic('');
      setNewDeviceWatt('');
      onRefresh();
    } else {
      const err = await res.json().catch(() => ({}));
      alert(err.error || 'Không thể thêm thiết bị');
    }
  };

  return (
    <details open={defaultOpen} className="group glass">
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
                <DeviceTypeOptions />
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
                <RoomOptions rooms={rooms} />
              </select>
            </Field>
            <Field label="Công suất (W), nếu biết" className="col-span-2">
              <input
                type="text"
                inputMode="decimal"
                value={newDeviceWatt}
                onChange={(e) => setNewDeviceWatt(e.target.value)}
                placeholder="Xem trên nhãn thiết bị"
                className="field"
              />
            </Field>
          </div>
          <Button type="submit" className="mt-auto w-full">
            Kết nối Thiết bị
          </Button>
        </form>
      </div>
    </details>
  );
}
