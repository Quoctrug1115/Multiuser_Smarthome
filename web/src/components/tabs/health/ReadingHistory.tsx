import { Trash2 } from 'lucide-react';
import type { HealthReading } from '../../../types/health';
import { errorText, formatTime, formatValue, healthApi, kindInfo, sourceText } from '../../../utils/health';
import { Button } from '../../ui';
import { LevelBadge } from './LevelBadge';

interface ReadingHistoryProps {
  readings: HealthReading[];
  canEdit: boolean;
  onChanged: () => void;
}

export function ReadingHistory({ readings, canEdit, onChanged }: ReadingHistoryProps) {
  const remove = async (r: HealthReading) => {
    if (!confirm(`Xóa số đo ${formatValue(r)} lúc ${formatTime(r.measured_at)}?`)) return;
    try {
      await healthApi(`/readings/${r.id}`, 'DELETE');
      onChanged();
    } catch (e) {
      alert(errorText(e));
    }
  };

  return (
    <ul className="mt-4 max-h-96 divide-y divide-line overflow-y-auto border-t border-line">
      {readings.map((r) => (
        <li key={r.id} className="flex items-center gap-2 py-2.5 pr-1 sm:gap-4">
          <div className="min-w-0 flex-1">
            <div className="font-semibold">
              {formatValue(r)} <span className="text-sm font-normal text-muted">{kindInfo(r.kind).unit}</span>
            </div>
            <div className="text-[0.8125rem] text-muted">
              {formatTime(r.measured_at)}
              {r.note && `, ${r.note}`}
            </div>
            {r.source !== 'manual' && (
              <div className="text-[0.8125rem] text-muted">{sourceText(r.source)}</div>
            )}
          </div>
          {r.source !== 'simulated' && <LevelBadge level={r.level} />}
          {canEdit && (
            <Button
              variant="danger"
              size="icon"
              onClick={() => remove(r)}
              title="Xóa số đo"
              aria-label={`Xóa số đo ${formatValue(r)} lúc ${formatTime(r.measured_at)}`}
            >
              <Trash2 size={16} />
            </Button>
          )}
        </li>
      ))}
    </ul>
  );
}
