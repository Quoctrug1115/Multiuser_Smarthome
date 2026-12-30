import type { Appointment } from '../../../types/health';
import { appointmentStatus, formatDay, localToday } from '../../../utils/health';
import { Badge, Button } from '../../ui';

interface AppointmentListProps {
  appointments: Appointment[];
  canEdit: boolean;
  onEdit: (a: Appointment) => void;
  onDone: (a: Appointment, done: boolean) => void;
  onReport: () => void;
}

/** Lịch tái khám trong thẻ "Giấy khám và lịch hẹn". */
export function AppointmentList({ appointments, canEdit, onEdit, onDone, onReport }: AppointmentListProps) {
  const today = localToday();
  return (
    <ul className="mt-3 divide-y divide-line border-t border-line">
      {appointments.map((a) => {
        const status = appointmentStatus(a, today);
        return (
          <li key={a.id} className="flex flex-wrap items-center gap-x-4 gap-y-2 py-3">
            <div className="min-w-0 flex-1 basis-48">
              <div className="flex flex-wrap items-center gap-2 font-semibold">
                {['Tái khám ' + formatDay(a.due_on), a.due_time].filter(Boolean).join(', ')}
                <Badge tone={status.near ? 'live' : 'neutral'}>{status.text}</Badge>
              </div>
              {a.place && <div className="text-[0.8125rem] text-muted">{a.place}</div>}
              {a.note && <div className="text-[0.8125rem] text-muted">{a.note}</div>}
            </div>
            <div className="flex flex-wrap gap-2">
              {canEdit && !a.done && <Button onClick={() => onDone(a, true)}>Đã đi khám</Button>}
              {canEdit && a.done && (
                <Button variant="ghost" onClick={() => onDone(a, false)}>
                  Hoàn tác
                </Button>
              )}
              {!a.done && (
                <Button variant="ghost" onClick={onReport}>
                  Tạo báo cáo
                </Button>
              )}
              {canEdit && (
                <Button variant="ghost" onClick={() => onEdit(a)}>
                  Sửa
                </Button>
              )}
            </div>
          </li>
        );
      })}
    </ul>
  );
}
