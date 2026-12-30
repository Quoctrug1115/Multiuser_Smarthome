import type { ReactNode } from 'react';
import type { Device, SensorData } from '../types/smarthome';
import { Badge, Orb, Switch } from './ui';
import { deviceIcon } from './ui/deviceIcon';

interface DeviceTileProps {
  device: Device;
  /** null khi chưa nhận được gói tin cảm biến nào. */
  sensorData: SensorData | null;
  onToggle: () => void;
  /** Hiện thêm loại thiết bị, trạng thái kết nối và khóa công tắc khi mất kết nối. */
  detailed?: boolean;
  actions?: ReactNode;
}

/** Ô thiết bị: biểu tượng tròn và công tắc ở trên, tên và phòng ở dưới. */
export function DeviceTile({ device: dev, sensorData, onToggle, detailed, actions }: DeviceTileProps) {
  const offline = detailed && dev.is_online === false;
  const lit = dev.is_on && !offline;

  return (
    <div
      className={`glass flex min-w-0 flex-col gap-3 p-3 sm:p-4 transition-colors duration-150 ${lit ? 'glass-on' : ''}`}
    >
      <div className="flex items-center justify-between gap-2">
        <Orb icon={deviceIcon(dev.device_type || '')} on={lit} />
        <Switch checked={dev.is_on} onChange={onToggle} disabled={offline || dev.can_control === false} label={dev.name} />
      </div>

      <div className="min-w-0 flex-1">
        <div className="leading-snug font-semibold break-words">{dev.name}</div>
        <div className="text-[0.8125rem] text-muted">
          {dev.room_name || 'Chưa phân phòng'}
          {detailed && ` • ${dev.device_type}`}
        </div>
        <div className="truncate text-xs text-muted" title={dev.mqtt_topic}>
          {dev.mqtt_topic}
        </div>
        {dev.can_control === false && dev.device_type !== 'sensor' && (
          <p className="mt-1 text-xs text-muted">Bạn chỉ có quyền xem</p>
        )}
        {dev.device_type === 'sensor' && (
          <p className="mt-2 text-[0.8125rem] font-semibold">
            {sensorData
              ? `${sensorData.temperature?.toFixed(1) ?? '--'}°C • ${sensorData.humidity?.toFixed(0) ?? '--'}% • ${sensorData.lux ?? '--'} Lux${
                  detailed ? ` • ${sensorData.motion ? 'Có người' : 'Yên tĩnh'}` : ''
                }`
              : 'Đang chờ gói tin MQTT...'}
          </p>
        )}
      </div>

      {detailed && (
        <div className="flex min-h-9 flex-wrap items-center justify-between gap-2">
          <Badge tone={offline ? 'danger' : 'neutral'}>{offline ? 'Mất kết nối' : 'Trực tuyến'}</Badge>
          <div className="ml-auto flex items-center gap-1">{actions}</div>
        </div>
      )}
    </div>
  );
}
