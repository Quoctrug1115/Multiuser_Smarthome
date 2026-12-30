import { useEffect, useState } from 'react';
import { Pill } from 'lucide-react';
import type { Dose, HealthProfile } from '../../../types/health';
import { errorText, formatClock, healthApi } from '../../../utils/health';
import { Badge, Button, Panel, SectionHeader } from '../../ui';

interface DosesPanelProps {
  profile: HealthProfile;
  version: number;
  onManage: () => void;
  onChanged: () => void;
}

/** Các lần uống thuốc hôm nay. Đặt `key` theo hồ sơ để không lẫn thuốc của người khác. */
export function DosesPanel({ profile, version, onManage, onChanged }: DosesPanelProps) {
  const [doses, setDoses] = useState<Dose[] | null>(null);
  const [error, setError] = useState('');
  const canEdit = profile.access !== 'view';

  useEffect(() => {
    let stale = false;
    const load = () =>
      healthApi<Dose[]>(`/profiles/${profile.id}/doses`)
        .then((list) => {
          if (stale) return;
          setDoses(list);
          setError('');
        })
        .catch((e) => !stale && setError(errorText(e)));
    load();
    // Trạng thái đổi theo giờ dù không ai bấm gì, và qua nửa đêm là sang ngày mới
    const timer = setInterval(load, 60_000);
    return () => {
      stale = true;
      clearInterval(timer);
    };
  }, [profile.id, version]);

  const mark = async (dose: Dose, status: 'taken' | 'skipped' | 'pending') => {
    try {
      await healthApi(`/medications/${dose.medication_id}/doses`, 'POST', { due_at: dose.due_at, status });
    } catch (e) {
      alert(errorText(e));
    }
    onChanged();
  };

  return (
    <Panel className="p-5">
      <SectionHeader title="Thuốc hôm nay">
        <Button onClick={onManage}>
          <Pill size={16} /> {canEdit ? 'Quản lý thuốc' : 'Xem lịch thuốc'}
        </Button>
      </SectionHeader>
      {error && <p role="alert" className="mt-3 text-sm text-danger">{error}</p>}
      {!error && doses === null && <p className="mt-3 text-sm text-muted">Đang tải lịch thuốc...</p>}
      {doses?.length === 0 && <p className="mt-3 text-sm text-muted">Hôm nay không có thuốc nào cần uống.</p>}
      {doses && doses.length > 0 && (
        <ul className="mt-3 divide-y divide-line border-t border-line">
          {doses.map((d) => {
            const done = d.status === 'taken' || d.status === 'skipped';
            return (
              <li
                key={`${d.medication_id}-${d.due_at}`}
                className="flex flex-wrap items-center gap-x-4 gap-y-2 py-3"
              >
                <span className="w-14 text-lg font-semibold tracking-tight">{formatClock(d.due_at)}</span>
                <div className="min-w-0 flex-1 basis-40">
                  <div className="font-semibold">
                    {d.name}
                    {d.dose && <span className="font-normal text-muted">, {d.dose}</span>}
                  </div>
                  {d.note && <div className="text-[0.8125rem] text-muted">{d.note}</div>}
                  <div className="mt-1 flex flex-wrap items-center gap-2 text-[0.8125rem] text-muted">
                    <DoseBadge status={d.status} />
                    {done && d.marked_at && `${d.marked_by ?? 'Người đã xóa tài khoản'}, ${formatClock(d.marked_at)}`}
                  </div>
                </div>
                {canEdit && (
                  <div className="flex gap-2">
                    {done ? (
                      <Button size="sm" variant="ghost" onClick={() => mark(d, 'pending')}>
                        Hoàn tác
                      </Button>
                    ) : (
                      <>
                        <Button
                          variant={d.status === 'upcoming' ? 'secondary' : 'primary'}
                          onClick={() => mark(d, 'taken')}
                        >
                          Đã uống
                        </Button>
                        <Button variant="ghost" onClick={() => mark(d, 'skipped')}>
                          Bỏ qua
                        </Button>
                      </>
                    )}
                  </div>
                )}
              </li>
            );
          })}
        </ul>
      )}
    </Panel>
  );
}

function DoseBadge({ status }: { status: Dose['status'] }) {
  if (status === 'taken') return <Badge tone="accent">Đã uống</Badge>;
  if (status === 'skipped') return <Badge>Đã bỏ qua</Badge>;
  if (status === 'due') return <Badge tone="live">Đến giờ uống</Badge>;
  if (status === 'late') return <Badge tone="danger">Quá giờ, chưa xác nhận</Badge>;
  return <Badge>Chưa tới giờ</Badge>;
}
