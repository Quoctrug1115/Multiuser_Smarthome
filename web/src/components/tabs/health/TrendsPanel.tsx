import { useEffect, useState } from 'react';
import { ArrowDown, ArrowUp, Equal } from 'lucide-react';
import type { HealthProfile, HealthTrend } from '../../../types/health';
import { formatValue, healthApi, kindInfo } from '../../../utils/health';
import { Badge, Panel, SectionHeader } from '../../ui';

const DIRECTIONS = {
  higher: { icon: ArrowUp, text: 'Cao hơn thường ngày' },
  lower: { icon: ArrowDown, text: 'Thấp hơn thường ngày' },
  steady: { icon: Equal, text: 'Như thường ngày' },
};

/** So tuần này với mức thường ngày của chính người đó. Chưa có số đo thì không hiện. */
export function TrendsPanel({ profile, version }: { profile: HealthProfile; version: number }) {
  const [trends, setTrends] = useState<HealthTrend[]>([]);

  useEffect(() => {
    let stale = false;
    // Phần tham khảo thêm: tải lỗi thì giữ yên, các phần chính của tab đã báo lỗi mạng
    healthApi<HealthTrend[]>(`/profiles/${profile.id}/trends`)
      .then((list) => !stale && setTrends(list))
      .catch(() => {});
    return () => {
      stale = true;
    };
  }, [profile.id, version]);

  if (trends.length === 0) return null;
  const waiting = trends.filter((t) => t.direction === 'not_enough').map((t) => kindInfo(t.kind).label);
  return (
    <Panel className="p-5">
      <SectionHeader
        title="Xu hướng 7 ngày qua"
        hint="So trung bình tuần này với 4 tuần trước đó của chính người này. Đây không phải chẩn đoán."
      />
      <ul className="mt-3 divide-y divide-line border-t border-line empty:hidden">
        {trends.map((t) => {
          if (t.direction === 'not_enough' || !t.recent || !t.usual) return null;
          const { label, unit } = kindInfo(t.kind);
          const { icon: Icon, text } = DIRECTIONS[t.direction];
          return (
            <li key={t.kind} className="flex flex-wrap items-center justify-between gap-x-4 gap-y-1 py-3">
              <span className="min-w-0">
                <span className="block font-semibold">
                  {label} {formatValue(t.recent)} {unit}
                </span>
                <span className="text-sm text-muted">
                  Thường ngày {formatValue(t.usual)} {unit}
                </span>
              </span>
              <Badge tone={t.direction === 'steady' ? 'neutral' : 'accent'}>
                <Icon size={14} aria-hidden="true" /> {text}
              </Badge>
            </li>
          );
        })}
      </ul>
      {waiting.length > 0 && (
        <p className="mt-3 text-sm text-muted">
          Chưa đủ số đo để so sánh: {waiting.join(', ')}. Cần ít nhất 3 ngày đo trong tuần này và 5 ngày đo
          trong 4 tuần trước.
        </p>
      )}
    </Panel>
  );
}
