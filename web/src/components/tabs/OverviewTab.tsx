import { useMemo, useState } from 'react';
import { ArrowRight, Check, Droplets, Sun, Thermometer, Zap } from 'lucide-react';
import type {
  ActiveTab,
  AiAlert,
  AutomationRule,
  Device,
  House,
  Room,
  SensorData,
} from '../../types/smarthome';
import { Badge, Button, EmptyState, PageHeader, Panel, SectionHeader, StatGrid } from '../ui';
import { DeviceTile } from '../DeviceTile';
import { EnergySummary } from '../EnergySummary';
import { RoomStage } from '../RoomStage';
import { SceneBar } from '../SceneBar';
import type { EnergyPeriod, EnergyState } from '../EnergyAnalyticsPanel';

interface OverviewTabProps {
  houses: House[];
  rooms: Room[];
  devices: Device[];
  automations: AutomationRule[];
  aiAlerts: AiAlert[];
  energyData: EnergyState;
  energyPeriod: EnergyPeriod;
  sensorData: SensorData | null;
  systemLogs: string[];
  onClearLogs: () => void;
  /** Khách không xem được lịch sử và không dùng được kịch bản một chạm. */
  isGuest: boolean;
  onNavigateTab: (tab: ActiveTab) => void;
  onToggleDevice: (device: Device) => void;
}

export function OverviewTab({
  houses,
  rooms,
  devices,
  automations,
  aiAlerts,
  energyData,
  energyPeriod,
  sensorData,
  systemLogs,
  onClearLogs,
  isGuest,
  onNavigateTab,
  onToggleDevice,
}: OverviewTabProps) {
  const [roomId, setRoomId] = useState<string | null>(null);
  // Phòng đang chọn có thể vừa bị xóa: khi đó quay về tất cả
  const selectedRoom = rooms.some((r) => r.id === roomId) ? roomId : null;
  const shownDevices = selectedRoom ? devices.filter((d) => d.room_id === selectedRoom) : devices;

  const hasLiveSensor = sensorData !== null && devices.length > 0;

  const activeDevices = useMemo(() => devices.filter((d) => d.is_on), [devices]);

  const estimatedLiveWatt = useMemo(() => {
    return activeDevices.reduce((sum, d) => {
      const t = (d.device_type || '').toLowerCase();
      if (t.includes('ac') || t.includes('air') || t.includes('heater')) return sum + 1200;
      if (t.includes('fan')) return sum + 45;
      if (t.includes('light')) return sum + 15;
      if (t.includes('sensor')) return sum + 2;
      return sum + 25;
    }, 0);
  }, [activeDevices]);

  const live = hasLiveSensor ? sensorData : null;
  const missing = live ? 'Cảm biến lỗi' : 'Chưa kết nối';
  const temperature = live?.temperature ?? null;
  const humidity = live?.humidity ?? null;

  const readings = [
    {
      icon: Thermometer,
      label: 'Nhiệt độ phòng',
      value: temperature?.toFixed(1) ?? '--',
      unit: '°C',
      status: temperature === null ? missing : temperature > 31 ? 'Nóng' : temperature < 20 ? 'Lạnh' : 'Ổn định',
      note: temperature !== null ? 'Cảm biến DHT22 thời gian thực' : 'Chưa có dữ liệu cảm biến nhiệt độ',
    },
    {
      icon: Droplets,
      label: 'Độ ẩm không khí',
      value: humidity?.toFixed(0) ?? '--',
      unit: '%',
      status: humidity === null ? missing : humidity > 80 ? 'Ẩm cao' : 'Thoáng',
      note: 'Ngưỡng khuyến nghị: 50% – 70%',
    },
    {
      icon: Sun,
      label: 'Ánh sáng / PIR',
      value: String(live?.lux ?? '--'),
      unit: 'Lux',
      status: !live ? 'Chưa kết nối' : live.motion ? 'Phát hiện người' : 'Yên tĩnh',
      note: 'Cảm biến quang trở LDR & chuyển động',
    },
    {
      icon: Zap,
      label: 'Thiết bị & Công suất',
      value: `${activeDevices.length}/${devices.length}`,
      unit: 'đang bật',
      status: `~${estimatedLiveWatt}W`,
      note: `Điện năng tích lũy: ${energyData.total_kwh.toFixed(3)} kWh`,
    },
  ];

  return (
    <>
      <PageHeader title="Tổng quan" />

      <StatGrid stats={readings} />

      <div className="grid grid-cols-1 items-start gap-6 xl:grid-cols-[minmax(0,1fr)_22rem]">
        <div className="min-w-0 space-y-6">
          <RoomStage
            rooms={rooms}
            housesCount={houses.length}
            devices={devices}
            selectedId={selectedRoom}
            onSelect={setRoomId}
            onOpenRooms={() => onNavigateTab('devices')}
          />

          <SceneBar enabled={!isGuest} />

          <section>
            <SectionHeader
              className="mb-3"
              title="Điều khiển nhanh thiết bị IoT"
              hint="Bật/tắt trực tiếp thiết bị và theo dõi chỉ số cảm biến thời gian thực qua MQTT"
            >
              <Button variant="ghost" size="sm" onClick={() => onNavigateTab('devices')}>
                Xem tất cả ({devices.length}) <ArrowRight size={16} />
              </Button>
            </SectionHeader>

            {shownDevices.length === 0 ? (
              <EmptyState>
                {selectedRoom ? 'Phòng này chưa có thiết bị nào.' : 'Chưa có thiết bị IoT nào được kết nối.'}
              </EmptyState>
            ) : (
              <div className="grid grid-cols-1 gap-3 min-[370px]:grid-cols-2 md:grid-cols-3">
                {shownDevices.slice(0, 6).map((dev) => (
                  <DeviceTile
                    key={dev.id}
                    device={dev}
                    sensorData={live}
                    onToggle={() => onToggleDevice(dev)}
                  />
                ))}
              </div>
            )}
          </section>
        </div>

        <EnergySummary energyData={energyData} period={energyPeriod} onOpen={() => onNavigateTab('energy')} />
      </div>

      <div className="grid grid-cols-1 items-start gap-6 lg:grid-cols-2">
        <Panel className="p-5">
          <SectionHeader title={`Kịch bản tự động hóa (${automations.length})`}>
            <Button variant="ghost" size="sm" onClick={() => onNavigateTab('automations')}>
              Chi tiết <ArrowRight size={16} />
            </Button>
          </SectionHeader>

          {automations.length === 0 ? (
            <p className="mt-3 text-sm text-muted">Chưa thiết lập kịch bản tự động hóa nào.</p>
          ) : (
            <ul className="mt-2 divide-y divide-line">
              {automations.slice(0, 3).map((a) => (
                <li key={a.id} className="flex items-center justify-between gap-3 py-3 last:pb-0">
                  <div className="min-w-0">
                    <div className="font-semibold">{a.name}</div>
                    <div className="text-[0.8125rem] text-muted">
                      IF {a.condition_text} → {a.action_text}
                    </div>
                  </div>
                  <Badge tone={a.is_active ? 'live' : 'neutral'}>{a.is_active ? 'Bật' : 'Tắt'}</Badge>
                </li>
              ))}
            </ul>
          )}
        </Panel>

        <Panel className="p-5">
          <SectionHeader title={`Cảnh báo an ninh & AI (${aiAlerts.length})`}>
            <Button variant="ghost" size="sm" onClick={() => onNavigateTab('ai')}>
              Trung tâm AI <ArrowRight size={16} />
            </Button>
          </SectionHeader>

          {aiAlerts.length === 0 ? (
            <p className="mt-3 flex items-center gap-2 text-sm font-medium text-accent">
              <Check size={18} className="shrink-0" aria-hidden="true" />
              Hệ thống vận hành ổn định, không có bất thường.
            </p>
          ) : (
            <ul className="mt-2 divide-y divide-line">
              {aiAlerts.slice(0, 3).map((al) => (
                <li key={al.id} className="py-3 last:pb-0">
                  <div className="font-semibold text-danger">{al.title || al.alert_type}</div>
                  <div className="text-[0.8125rem]">{al.message}</div>
                </li>
              ))}
            </ul>
          )}
        </Panel>
      </div>

      <Panel className="p-5">
        <SectionHeader title="Nhật ký hoạt động hệ thống">
          <Button variant="ghost" size="sm" onClick={onClearLogs}>
            Xóa nhật ký
          </Button>
          {!isGuest && (
            <Button variant="ghost" size="sm" onClick={() => onNavigateTab('activity')}>
              Lịch sử đầy đủ <ArrowRight size={16} />
            </Button>
          )}
        </SectionHeader>
        <div className="mt-2 max-h-36 space-y-1 overflow-y-auto text-[0.8125rem] text-muted" tabIndex={0} role="log" aria-label="Nhật ký hoạt động">
          {systemLogs.length === 0 ? (
            <div>Không có nhật ký.</div>
          ) : (
            systemLogs.map((log, i) => <div key={i}>{log}</div>)
          )}
        </div>
      </Panel>
    </>
  );
}
