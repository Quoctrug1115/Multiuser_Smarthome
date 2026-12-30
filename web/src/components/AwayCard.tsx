import { useState } from 'react';
import { DoorOpen, House, Settings, TriangleAlert } from 'lucide-react';
import { useAway } from '../hooks/useAway';
import type { Device, Room } from '../types/smarthome';
import { armsAt, sensorText, sinceText } from '../utils/away';
import { AwayDialog } from './AwayDialog';
import { Badge, Button, Panel, SectionHeader } from './ui';

interface AwayCardProps {
  devices: Device[];
  rooms: Room[];
  /** Chủ nhà và Admin. Thành viên khác chỉ bật và tắt. */
  canEdit: boolean;
  version: number;
}

/** Bật/tắt chế độ vắng nhà trên trang Tổng quan. */
export function AwayCard({ devices, rooms, canEdit, version }: AwayCardProps) {
  const { away, setAway, toggle, busy, message, error } = useAway(version);
  const [editing, setEditing] = useState(false);

  const waitingUntil = away && armsAt(away);
  const sensors = away && sensorText(away);

  return (
    <Panel className="p-5">
      <SectionHeader
        title={away?.is_on && away.started_at ? `Đang vắng nhà từ ${sinceText(away.started_at)}` : 'Vắng nhà'}
        hint={
          away?.is_on
            ? `${away.started_by ?? 'Một thành viên'} đã bật`
            : 'Báo khi có chuyển động, bật tắt đèn như có người ở'
        }
      >
        {away?.is_on && <Badge tone="live">{waitingUntil ? `Bắt đầu canh lúc ${waitingUntil}` : 'Đang canh'}</Badge>}
      </SectionHeader>

      {sensors && (
        <div className="mt-3 space-y-1 text-sm">
          {sensors.ok && (
            <p className="text-muted">
              {away.is_on ? 'Cảm biến đang hoạt động' : 'Cảm biến sẵn sàng'}: {sensors.ok}.
            </p>
          )}
          {sensors.problem && (
            <p className="flex items-start gap-2 font-medium text-danger">
              <TriangleAlert size={18} className="mt-0.5 shrink-0" aria-hidden="true" />
              {sensors.problem}
            </p>
          )}
        </div>
      )}

      {error && (
        <p role="alert" className="mt-3 text-sm text-danger">
          {error}
        </p>
      )}

      {away && (
        <div className="mt-4 flex flex-wrap gap-2">
          <Button variant="primary" disabled={busy} onClick={() => toggle(!away.is_on)}>
            {away.is_on ? <House size={16} aria-hidden="true" /> : <DoorOpen size={16} aria-hidden="true" />}
            {away.is_on ? 'Tôi đã về' : 'Bật vắng nhà'}
          </Button>
          {canEdit && (
            <Button onClick={() => setEditing(true)}>
              <Settings size={16} aria-hidden="true" /> Cài đặt
            </Button>
          )}
        </div>
      )}
      <p role="status" className={message ? 'mt-2 text-sm text-muted' : 'sr-only'}>
        {message}
      </p>

      {editing && away && (
        <AwayDialog
          away={away}
          devices={devices}
          rooms={rooms}
          onClose={() => setEditing(false)}
          onSaved={(saved) => {
            setAway(saved);
            setEditing(false);
          }}
        />
      )}
    </Panel>
  );
}
