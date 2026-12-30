import { useState } from 'react';
import { Activity, Download, FileText, Pencil, Phone, Plus, SlidersHorizontal, Trash2, UserPlus, Users } from 'lucide-react';
import type { HealthAlert, HealthKind, HealthProfile } from '../../types/health';
import type { Device, UserProfile } from '../../types/smarthome';
import { HEALTH_KINDS, SEX_LABEL, errorText, formatTime, formatValue, healthApi } from '../../utils/health';
import { Badge, Button, EmptyState, Orb, PageHeader, Panel } from '../ui';
import { CareDialog } from './health/CareDialog';
import { CarePanel } from './health/CarePanel';
import { DocumentsPanel } from './health/DocumentsPanel';
import { DosesPanel } from './health/DosesPanel';
import { HealthAlerts } from './health/HealthAlerts';
import { KindSection } from './health/KindSection';
import { LevelBadge } from './health/LevelBadge';
import { MeasureDialog } from './health/MeasureDialog';
import { MedicationsDialog } from './health/MedicationsDialog';
import { ProfileDialog } from './health/ProfileDialog';
import { ReadingDialog } from './health/ReadingDialog';
import { ReportDialog } from './health/ReportDialog';
import { SharingDialog } from './health/SharingDialog';
import { ThresholdsDialog } from './health/ThresholdsDialog';
import { TrendsPanel } from './health/TrendsPanel';

type OpenDialog =
  | 'create-self'
  | 'create-other'
  | 'edit'
  | 'reading'
  | 'measure'
  | 'report'
  | 'medications'
  | 'care'
  | 'sharing'
  | 'thresholds'
  | null;

interface HealthTabProps {
  currentUser: UserProfile;
  isOwnerOrAdmin: boolean;
  devices: Device[];
  profiles: HealthProfile[] | null;
  alerts: HealthAlert[];
  error: string;
  version: number;
  themeKey: string;
  onRefresh: () => void;
}

export function HealthTab({
  currentUser,
  isOwnerOrAdmin,
  devices,
  profiles,
  alerts,
  error,
  version,
  themeKey,
  onRefresh,
}: HealthTabProps) {
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [kind, setKind] = useState<HealthKind>('blood_pressure');
  const [dialog, setDialog] = useState<OpenDialog>(null);
  const close = () => setDialog(null);

  const profile = profiles?.find((p) => p.id === selectedId) ?? profiles?.[0];
  const hasOwnProfile = profiles?.some((p) => p.is_mine) ?? true;
  const canManage = profile?.access === 'manage';
  // Chỉ số chỉ đo được bằng cảm biến thì có số đo mới hiện
  const shownKinds = HEALTH_KINDS.filter((k) => !k.sensorOnly || profile?.latest[k.key]);
  const shownKind = shownKinds.some((k) => k.key === kind) ? kind : 'blood_pressure';

  const exportData = async (p: HealthProfile) => {
    try {
      const data = await healthApi<unknown>(`/profiles/${p.id}/export`);
      const url = URL.createObjectURL(
        new Blob([JSON.stringify(data, null, 2)], { type: 'application/json' })
      );
      const link = document.createElement('a');
      link.href = url;
      link.download = 'so-suc-khoe.json';
      link.click();
      URL.revokeObjectURL(url);
    } catch (e) {
      alert(errorText(e));
    }
  };

  const deleteProfile = async (p: HealthProfile) => {
    if (
      !confirm(
        `Xóa hồ sơ sức khỏe của "${p.full_name}"?\n\nToàn bộ số đo, giấy khám, lịch hẹn, thuốc, ngưỡng và cảnh báo sẽ mất vĩnh viễn, không lấy lại được. Hãy tải dữ liệu về trước nếu cần giữ; ảnh giấy khám phải tải riêng từng tờ.`
      )
    )
      return;
    try {
      await healthApi(`/profiles/${p.id}`, 'DELETE');
      setSelectedId(null);
      onRefresh();
    } catch (e) {
      alert(errorText(e));
    }
  };

  return (
    <>
      <PageHeader
        title="Sức khỏe gia đình"
        hint="Chỉ để theo dõi, không thay thế bác sĩ. Khi có dấu hiệu nguy hiểm, hãy gọi 115."
      >
        {!hasOwnProfile && (
          <Button variant="primary" onClick={() => setDialog('create-self')}>
            <Plus size={16} /> Tạo hồ sơ của tôi
          </Button>
        )}
        {isOwnerOrAdmin && (
          <Button onClick={() => setDialog('create-other')}>
            <UserPlus size={16} /> Thêm người thân
          </Button>
        )}
      </PageHeader>

      {error && (
        <Panel role="alert" className="flex flex-wrap items-center justify-between gap-3 p-4 text-danger">
          {error}
          <Button size="sm" onClick={onRefresh}>Thử lại</Button>
        </Panel>
      )}

      <HealthAlerts alerts={alerts} onChanged={onRefresh} />

      {!profiles && !error && <p className="text-sm text-muted">Đang tải hồ sơ...</p>}
      {profiles?.length === 0 && (
        <EmptyState>
          Chưa có hồ sơ nào. Tạo hồ sơ của bạn để ghi huyết áp, nhịp tim và các chỉ số khác. Chỉ mình bạn
          xem được cho tới khi bạn chia sẻ.
        </EmptyState>
      )}

      {profiles && profile && (
        <>
          <div role="group" aria-label="Chọn người" className="flex flex-wrap gap-2">
            {profiles.map((p) => (
              <button
                key={p.id}
                type="button"
                aria-pressed={p.id === profile.id}
                onClick={() => setSelectedId(p.id)}
                className={`inline-flex min-h-10 max-w-full items-center gap-2 rounded-full border px-4 text-sm font-semibold transition-colors duration-150 ${
                  p.id === profile.id
                    ? 'border-accent bg-accent text-on-accent'
                    : 'border-control text-ink hover:border-accent'
                }`}
              >
                <span className="truncate">{p.is_mine ? `${p.full_name} (tôi)` : p.full_name}</span>
                {p.open_alerts > 0 && <Badge tone="danger">{p.open_alerts} cảnh báo</Badge>}
              </button>
            ))}
          </div>

          <Panel className="flex flex-wrap items-start justify-between gap-4 p-5">
            <div className="min-w-0 flex-1 basis-64">
              <h2 className="text-lg font-semibold">{profile.full_name}</h2>
              <p className="text-sm text-muted">
                {[
                  `${profile.age} tuổi`,
                  profile.sex && SEX_LABEL[profile.sex],
                  profile.height_cm && `cao ${profile.height_cm} cm`,
                ]
                  .filter(Boolean)
                  .join(', ')}
              </p>
              {profile.conditions && <p className="mt-2 whitespace-pre-line">{profile.conditions}</p>}
              {profile.emergency_phone && (
                <a
                  href={`tel:${profile.emergency_phone.replace(/[^\d+]/g, '')}`}
                  className="mt-2 inline-flex min-h-8 items-center gap-2 font-semibold text-accent hover:underline"
                >
                  <Phone size={16} aria-hidden="true" />
                  {profile.emergency_name || 'Liên hệ khẩn cấp'}: {profile.emergency_phone}
                </a>
              )}
              {profile.access === 'view' && (
                <p className="mt-2 text-[0.8125rem] text-muted">Bạn được chia sẻ quyền xem hồ sơ này.</p>
              )}
            </div>
            <div className="flex flex-wrap gap-2">
              {profile.access !== 'view' && (
                <>
                  <Button variant="primary" onClick={() => setDialog('reading')}>
                    <Plus size={16} /> Nhập số đo
                  </Button>
                  <Button onClick={() => setDialog('measure')}>
                    <Activity size={16} /> Đo bằng cảm biến
                  </Button>
                </>
              )}
              <Button onClick={() => setDialog('report')}>
                <FileText size={16} /> Báo cáo
              </Button>
              {canManage && (
                <>
                  <Button onClick={() => setDialog('sharing')}>
                    <Users size={16} /> Chia sẻ
                  </Button>
                  <Button onClick={() => setDialog('thresholds')}>
                    <SlidersHorizontal size={16} /> Ngưỡng
                  </Button>
                  <Button variant="ghost" size="icon" title="Sửa hồ sơ" aria-label="Sửa hồ sơ" onClick={() => setDialog('edit')}>
                    <Pencil size={16} />
                  </Button>
                  <Button variant="ghost" size="icon" title="Tải dữ liệu về" aria-label="Tải dữ liệu về" onClick={() => exportData(profile)}>
                    <Download size={16} />
                  </Button>
                  <Button variant="danger" size="icon" title="Xóa hồ sơ" aria-label="Xóa hồ sơ" onClick={() => deleteProfile(profile)}>
                    <Trash2 size={16} />
                  </Button>
                </>
              )}
            </div>
          </Panel>

          <DosesPanel
            key={profile.id}
            profile={profile}
            version={version}
            onManage={() => setDialog('medications')}
            onChanged={onRefresh}
          />
          <DocumentsPanel
            key={`documents-${profile.id}`}
            profile={profile}
            version={version}
            onChanged={onRefresh}
            onReport={() => setDialog('report')}
          />
          <CarePanel
            key={`care-${profile.id}`}
            profile={profile}
            version={version}
            onEdit={() => setDialog('care')}
          />

          <TrendsPanel key={`trends-${profile.id}`} profile={profile} version={version} />

          <div role="group" aria-label="Chọn chỉ số" className="grid grid-cols-1 gap-3 min-[420px]:grid-cols-2 xl:grid-cols-3">
            {shownKinds.map((k) => {
              const latest = profile.latest[k.key];
              const selected = k.key === shownKind;
              return (
                <button
                  key={k.key}
                  type="button"
                  aria-pressed={selected}
                  onClick={() => setKind(k.key)}
                  className={`glass flex items-start gap-3 p-4 text-left transition-colors duration-150 ${
                    selected ? 'border-accent!' : 'hover:border-accent!'
                  }`}
                >
                  <Orb icon={k.icon} active={selected} />
                  <span className="min-w-0 flex-1">
                    <span className="block text-[0.8125rem] font-medium text-muted">{k.label}</span>
                    {latest ? (
                      <>
                        <span className="flex flex-wrap items-baseline gap-x-1.5">
                          <span className="text-2xl font-semibold tracking-tight">{formatValue(latest)}</span>
                          <span className="text-sm text-muted">{k.unit}</span>
                        </span>
                        <span className="mt-1 flex flex-wrap items-center gap-x-2 gap-y-1">
                          {latest.source === 'simulated' ? <Badge>Giả lập</Badge> : <LevelBadge level={latest.level} />}
                          <span className="text-xs text-muted">{formatTime(latest.measured_at)}</span>
                        </span>
                      </>
                    ) : (
                      <span className="mt-1 block text-sm text-muted">Chưa có số đo</span>
                    )}
                  </span>
                </button>
              );
            })}
          </div>

          <KindSection
            key={`${profile.id}-${shownKind}`}
            profile={profile}
            kind={shownKind}
            version={version}
            themeKey={themeKey}
            onChanged={onRefresh}
          />
        </>
      )}

      {(dialog === 'create-self' || dialog === 'create-other') && (
        <ProfileDialog
          forSelf={dialog === 'create-self'}
          defaultName={dialog === 'create-self' ? currentUser.full_name || currentUser.name : ''}
          onClose={close}
          onSaved={(id) => {
            close();
            setSelectedId(id);
            onRefresh();
          }}
        />
      )}
      {dialog === 'edit' && profile && (
        <ProfileDialog
          profile={profile}
          onClose={close}
          onSaved={() => {
            close();
            onRefresh();
          }}
        />
      )}
      {dialog === 'reading' && profile && (
        <ReadingDialog
          profileId={profile.id}
          profileName={profile.full_name}
          initialKind={shownKind}
          onClose={close}
          onSaved={(savedKind) => {
            close();
            setKind(savedKind);
            onRefresh();
          }}
        />
      )}
      {dialog === 'measure' && profile && (
        <MeasureDialog
          profile={profile}
          onClose={close}
          onSaved={() => {
            close();
            setKind('heart_rate');
            onRefresh();
          }}
        />
      )}
      {dialog === 'report' && profile && <ReportDialog profile={profile} onClose={close} />}
      {dialog === 'medications' && profile && (
        <MedicationsDialog profile={profile} devices={devices} onClose={close} onChanged={onRefresh} />
      )}
      {dialog === 'care' && profile && (
        <CareDialog
          profile={profile}
          onClose={close}
          onSaved={() => {
            close();
            onRefresh();
          }}
        />
      )}
      {dialog === 'sharing' && profile && <SharingDialog profile={profile} onClose={close} />}
      {dialog === 'thresholds' && profile && (
        <ThresholdsDialog profile={profile} initialKind={shownKind} onClose={close} onSaved={onRefresh} />
      )}
    </>
  );
}
