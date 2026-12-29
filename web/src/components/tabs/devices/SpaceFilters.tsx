import React, { useState } from 'react';
import type { House, Room } from '../../../types/smarthome';
import { API_BASE, getAuthHeaders } from '../../../utils/api';
import { Button, Field, Panel } from '../../ui';
import { FilterChip } from './FilterChip';

interface SpaceFiltersProps {
  houses: House[];
  /** Các phòng thuộc nhà đang chọn. */
  visibleRooms: Room[];
  selectedHouseId: string | null;
  selectedRoomId: string | null;
  isOwnerOrAdmin: boolean;
  /** Chọn nhà khác thì bỏ chọn phòng, trừ khi keepRoom. */
  onSelectHouse: (id: string | null, keepRoom?: boolean) => void;
  onSelectRoom: (id: string | null) => void;
  appendLog: (msg: string) => void;
  onRefresh: () => Promise<void>;
}

/** Bộ lọc nhà và phòng, kèm sửa / xóa nhà và phòng. */
export function SpaceFilters({
  houses,
  visibleRooms,
  selectedHouseId,
  selectedRoomId,
  isOwnerOrAdmin,
  onSelectHouse,
  onSelectRoom,
  appendLog,
  onRefresh,
}: SpaceFiltersProps) {
  const [editingHouse, setEditingHouse] = useState<House | null>(null);
  const [editingRoom, setEditingRoom] = useState<Room | null>(null);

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
      if (selectedHouseId === house.id) onSelectHouse(null, true);
      appendLog(`Đã xóa ngôi nhà "${house.name}".`);
      onRefresh();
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
      if (selectedRoomId === room.id) onSelectRoom(null);
      appendLog(`Đã xóa phòng "${room.name}".`);
      onRefresh();
    }
  };

  return (
    <Panel className="divide-y divide-line">
      <div className="space-y-3 p-4 sm:px-5">
        <h2 className="font-semibold">Danh sách ngôi nhà</h2>
        <div className="flex flex-wrap gap-2">
          <FilterChip
            label={`Tất cả nhà (${houses.length})`}
            selected={selectedHouseId === null}
            onSelect={() => {
              onSelectHouse(null);
            }}
          />
          {houses.map((h) => (
            <FilterChip
              key={h.id}
              label={h.name}
              selected={selectedHouseId === h.id}
              onSelect={() => {
                onSelectHouse(h.id);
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
            label={`Tất cả phòng (${visibleRooms.length})`}
            selected={selectedRoomId === null}
            onSelect={() => onSelectRoom(null)}
          />
          {visibleRooms.map((r) => (
            <FilterChip
              key={r.id}
              label={`${r.name} (T${r.floor})`}
              selected={selectedRoomId === r.id}
              onSelect={() => onSelectRoom(r.id)}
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
  );
}
