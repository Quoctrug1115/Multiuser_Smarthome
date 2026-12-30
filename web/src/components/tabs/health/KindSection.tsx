import { useEffect, useState } from 'react';
import type { HealthKind, HealthProfile, HealthReading, HealthThreshold } from '../../../types/health';
import { errorText, healthApi, kindInfo } from '../../../utils/health';
import { EmptyState, Panel, SectionHeader, Segmented } from '../../ui';
import { ReadingChart } from './ReadingChart';
import { ReadingHistory } from './ReadingHistory';

const RANGES = [
  { key: '7', label: '7 ngày' },
  { key: '30', label: '30 ngày' },
  { key: '90', label: '90 ngày' },
] as const;
type Range = (typeof RANGES)[number]['key'];

interface KindSectionProps {
  profile: HealthProfile;
  kind: HealthKind;
  /** Tăng lên khi số liệu trên máy chủ thay đổi. */
  version: number;
  themeKey: string;
  onChanged: () => void;
}

/** Biểu đồ và lịch sử của một chỉ số. Đặt `key` theo hồ sơ và chỉ số để không lẫn số liệu. */
export function KindSection({ profile, kind, version, themeKey, onChanged }: KindSectionProps) {
  const [range, setRange] = useState<Range>('30');
  const [loaded, setLoaded] = useState<{
    range: Range;
    readings: HealthReading[];
    thresholds: HealthThreshold[];
  } | null>(null);
  const [error, setError] = useState('');

  useEffect(() => {
    let stale = false;
    Promise.all([
      healthApi<HealthReading[]>(`/profiles/${profile.id}/readings?kind=${kind}&days=${range}`),
      healthApi<HealthThreshold[]>(`/profiles/${profile.id}/thresholds`),
    ])
      .then(([readings, thresholds]) => {
        if (stale) return;
        setLoaded({ range, readings, thresholds });
        setError('');
      })
      .catch((e) => !stale && setError(errorText(e)));
    return () => {
      stale = true;
    };
  }, [profile.id, kind, range, version]);

  const limits = loaded?.thresholds.find((t) => t.kind === kind)?.limits ?? null;
  return (
    <Panel className="p-5">
      <SectionHeader title={kindInfo(kind).label} hint={`Đơn vị ${kindInfo(kind).unit}`} className="mb-4">
        <Segmented label="Khoảng thời gian" options={RANGES} value={range} onChange={setRange} />
      </SectionHeader>
      {error ? (
        <p role="alert" className="text-sm text-danger">{error}</p>
      ) : !loaded ? (
        <p className="text-sm text-muted">Đang tải số đo...</p>
      ) : loaded.readings.length === 0 ? (
        <EmptyState>
          Chưa có số đo {kindInfo(kind).label.toLowerCase()} nào trong {loaded.range} ngày qua.
        </EmptyState>
      ) : (
        <>
          <ReadingChart
            readings={loaded.readings}
            limits={limits}
            days={Number(loaded.range)}
            themeKey={themeKey}
          />
          <ReadingHistory readings={loaded.readings} canEdit={profile.access !== 'view'} onChanged={onChanged} />
        </>
      )}
    </Panel>
  );
}
