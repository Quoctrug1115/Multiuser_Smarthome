import { useMemo, useState } from 'react';
import { Download, Pencil, Radar, Trash2, Upload } from 'lucide-react';
import type { Device, House, Room, SensorData } from '../../types/smarthome';
import { API_BASE, getAuthHeaders } from '../../utils/api';
import { DeviceTile } from '../DeviceTile';
import { Button, EmptyState, PageHeader } from '../ui';
import { AddForms } from './devices/AddForms';
import { DeviceEditForm } from './devices/DeviceEditForm';
import { ImportPreviewPanel } from './devices/ImportPreviewPanel';
import { SpaceFilters } from './devices/SpaceFilters';
import { useSpaceImport } from './devices/useSpaceImport';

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

  const [selectedHouseId, setSelectedHouseId] = useState<string | null>(null);
  const [selectedRoomId, setSelectedRoomId] = useState<string | null>(null);
  const [editingDevice, setEditingDevice] = useState<Device | null>(null);
  const { fileInputRef, ...spaceImport } = useSpaceImport({ houses, rooms, devices, appendLog, onRefresh });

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

  return (
    <>
      <PageHeader
        title="Quản lý Không gian Nhà, Phòng & Thiết bị IoT"
        hint="Hỗ trợ nhập/xuất hàng loạt qua Excel (Sheet 1: TenNha, DiaChi, TenPhong, Tang • Sheet 2: TenThietBi, LoaiThietBi, MqttTopic, Phong)"
      >
        {isOwnerOrAdmin && (
          <>
            <Button disabled={spaceImport.discoveringDevices} onClick={spaceImport.handleDiscoverDevices}>
              <Radar size={16} /> {spaceImport.discoveringDevices ? 'Đang quét...' : 'Quét thiết bị'}
            </Button>
            <input
              ref={fileInputRef}
              type="file"
              accept=".xlsx,.xls,.csv"
              onChange={spaceImport.handleImportExcel}
              className="hidden"
            />
            <Button onClick={() => fileInputRef.current?.click()}>
              <Upload size={16} /> Nhập Excel
            </Button>
            <Button onClick={spaceImport.handleExportExcel}>
              <Download size={16} /> Xuất Excel
            </Button>
          </>
        )}
      </PageHeader>

      {spaceImport.excelPreviewSpace.length > 0 && (
        <ImportPreviewPanel
          items={spaceImport.excelPreviewSpace}
          fileName={spaceImport.spaceExcelFileName}
          isImporting={spaceImport.isImportingSpace}
          onCancel={spaceImport.handleCancelPreview}
          onConfirm={spaceImport.handleConfirmImportSpaceItems}
          onRemove={spaceImport.handleRemovePreviewSpaceItem}
        />
      )}

      {isOwnerOrAdmin && (
        <AddForms
          houses={houses}
          rooms={rooms}
          defaultOpen={devices.length === 0}
          appendLog={appendLog}
          onRefresh={onRefresh}
        />
      )}

      <SpaceFilters
        houses={houses}
        visibleRooms={filteredRooms}
        selectedHouseId={selectedHouseId}
        selectedRoomId={selectedRoomId}
        isOwnerOrAdmin={isOwnerOrAdmin}
        onSelectHouse={(id, keepRoom) => {
          setSelectedHouseId(id);
          if (!keepRoom) setSelectedRoomId(null);
        }}
        onSelectRoom={setSelectedRoomId}
        appendLog={appendLog}
        onRefresh={onRefresh}
      />

      {/* Lưới thiết bị */}
      {filteredDevices.length === 0 ? (
        <EmptyState>Chưa có thiết bị nào trong khu vực này.</EmptyState>
      ) : (
        <div className="grid grid-cols-1 gap-3 md:grid-cols-2 xl:grid-cols-3">
          {filteredDevices.map((dev) =>
            editingDevice?.id === dev.id ? (
              <DeviceEditForm
                key={dev.id}
                editingDevice={editingDevice}
                setEditingDevice={setEditingDevice}
                rooms={rooms}
                onClose={() => setEditingDevice(null)}
                appendLog={appendLog}
                onRefresh={onRefresh}
              />
            ) : (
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
            )
          )}
        </div>
      )}
    </>
  );
}
