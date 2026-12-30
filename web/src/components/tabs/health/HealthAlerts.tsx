import { useState } from 'react';
import { Check, TriangleAlert } from 'lucide-react';
import type { HealthAlert } from '../../../types/health';
import { errorText, formatTime, healthApi } from '../../../utils/health';
import { Button, SectionHeader } from '../../ui';

interface HealthAlertsProps {
  alerts: HealthAlert[];
  onChanged: () => void;
}

/** Cảnh báo chưa ai xác nhận nằm trên; cảnh báo đã biết chỉ hiện khi mở ra. */
export function HealthAlerts({ alerts, onChanged }: HealthAlertsProps) {
  const [showAll, setShowAll] = useState(false);
  const open = alerts.filter((a) => !a.acked_at);
  const known = alerts.filter((a) => a.acked_at);
  if (alerts.length === 0) return null;

  const acknowledge = async (id: string) => {
    try {
      await healthApi(`/alerts/${id}/ack`, 'POST');
      onChanged();
    } catch (e) {
      alert(errorText(e));
    }
  };

  const visible = showAll ? [...open, ...known] : open;
  return (
    <section>
      <SectionHeader className="mb-3" title={open.length > 0 ? `Cảnh báo chưa xem (${open.length})` : 'Không có cảnh báo mới'} hint="Trong 30 ngày gần đây">
        {known.length > 0 && (
          <Button size="sm" variant="ghost" aria-expanded={showAll} onClick={() => setShowAll(!showAll)}>
            {showAll ? 'Ẩn cảnh báo đã xem' : `Xem ${known.length} cảnh báo đã xem`}
          </Button>
        )}
      </SectionHeader>
      {visible.length > 0 && (
        <ul className={`glass divide-y divide-line overflow-hidden ${open.length ? 'border-danger!' : ''}`}>
          {visible.map((a) => (
            <li key={a.id} className="flex flex-wrap items-center gap-x-4 gap-y-2 p-4 sm:px-5">
              {a.acked_at ? (
                <Check size={20} className="shrink-0 text-muted" aria-hidden="true" />
              ) : (
                <TriangleAlert size={20} className="shrink-0 text-danger" aria-hidden="true" />
              )}
              <div className="min-w-0 flex-1 basis-56">
                <div className={`font-semibold ${a.acked_at ? '' : 'text-danger'}`}>
                  {a.profile_name}: {a.severity === 'urgent' ? 'mức khẩn' : 'cần chú ý'}
                </div>
                <div>{a.message}</div>
                <div className="text-[0.8125rem] text-muted">
                  {formatTime(a.created_at)}
                  {a.acked_at && `, ${a.acked_by ?? 'người đã xóa tài khoản'} đã xem`}
                </div>
              </div>
              {!a.acked_at && <Button onClick={() => acknowledge(a.id)}>Tôi đã biết</Button>}
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
