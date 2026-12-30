import { useEffect, useState } from 'react';
import { Radar } from 'lucide-react';
import type { CareInfo, HealthProfile } from '../../../types/health';
import { errorText, formatNumber, formatTime, healthApi } from '../../../utils/health';
import { Badge, Button, Panel, SectionHeader } from '../../ui';

/** Quá lâu không có số liệu thì đừng để người xem tưởng số cũ là hiện tại. */
const STALE_MS = 2 * 60_000;

interface CarePanelProps {
  profile: HealthProfile;
  version: number;
  onEdit: () => void;
}

/** Tình trạng cảm biến trong nhà. Đặt `key` theo hồ sơ để không lẫn số liệu. */
export function CarePanel({ profile, version, onEdit }: CarePanelProps) {
  const [info, setInfo] = useState<{ care: CareInfo; isStale: boolean } | null>(null);
  const [error, setError] = useState('');
  const canManage = profile.access === 'manage';

  useEffect(() => {
    let stale = false;
    const load = () =>
      healthApi<CareInfo>(`/profiles/${profile.id}/care`)
        .then((care) => {
          if (stale) return;
          const seen = care.latest ? Date.parse(care.latest.last_seen) : 0;
          setInfo({ care, isStale: Date.now() - seen > STALE_MS });
          setError('');
        })
        .catch((e) => !stale && setError(errorText(e)));
    load();
    const timer = setInterval(load, 30_000);
    return () => {
      stale = true;
      clearInterval(timer);
    };
  }, [profile.id, version]);

  const settings = info?.care.settings;
  const latest = info?.care.latest;
  const isOn = settings && (settings.motion_enabled || settings.climate_enabled);
  // Người chỉ được xem không cần thấy mục chưa bật
  if (!canManage && !isOn && !error) return null;

  return (
    <Panel className="p-5">
      <SectionHeader
        title="Theo dõi bằng cảm biến trong nhà"
        hint="Cảm biến chỉ biết có người, không biết là ai."
      >
        {canManage && info && (
          <Button onClick={onEdit}>
            <Radar size={16} /> {isOn ? 'Cài đặt theo dõi' : 'Bật theo dõi'}
          </Button>
        )}
      </SectionHeader>
      {error && <p role="alert" className="mt-3 text-sm text-danger">{error}</p>}
      {!error && info && !isOn && (
        <p className="mt-3 text-sm text-muted">
          Chưa bật. Khi bật, bạn được báo nếu lâu không thấy chuyển động, hoặc phòng quá nóng, quá ẩm.
        </p>
      )}
      {!error && isOn && (
        <>
          {info.isStale && (
            <p className="mt-3">
              <Badge tone="danger">
                {latest ? `Mất kết nối từ ${formatTime(latest.last_seen)}` : 'Chưa nhận được số liệu từ cảm biến'}
              </Badge>
            </p>
          )}
          <dl className="mt-3 grid gap-x-6 gap-y-3 sm:grid-cols-3">
            {settings.motion_enabled && (
              <Fact label="Lần cuối thấy chuyển động">
                {latest && !latest.has_motion
                  ? 'Cảm biến này không đo chuyển động'
                  : latest?.last_motion
                    ? formatTime(latest.last_motion)
                    : 'Chưa thấy'}
              </Fact>
            )}
            {settings.climate_enabled && !info.isStale && (
              <>
                <Fact label={`Nhiệt độ phòng (báo từ ${formatNumber(settings.max_temperature)}°C)`}>
                  {latest?.temperature == null ? '--' : `${formatNumber(latest.temperature)}°C`}
                </Fact>
                <Fact label={`Độ ẩm (báo từ ${formatNumber(settings.max_humidity)}%)`}>
                  {latest?.humidity == null ? '--' : `${formatNumber(latest.humidity)}%`}
                </Fact>
              </>
            )}
          </dl>
          {settings.motion_enabled && (
            <p className="mt-3 text-[0.8125rem] text-muted">
              Báo khi {formatNumber(settings.motion_hours)} giờ không thấy chuyển động, trong khung{' '}
              {settings.active_from}–{settings.active_to}.
            </p>
          )}
        </>
      )}
    </Panel>
  );
}

function Fact({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <div>
      <dt className="text-[0.8125rem] text-muted">{label}</dt>
      <dd className="text-lg font-semibold">{children}</dd>
    </div>
  );
}
