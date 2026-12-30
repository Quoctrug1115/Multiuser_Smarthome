import { useEffect, useState } from 'react';
import type { FormEvent } from 'react';
import type { HealthKind, HealthLimits, HealthProfile, HealthThreshold } from '../../../types/health';
import { HEALTH_KINDS, errorText, formatNumber, healthApi, kindInfo, parseNumber } from '../../../utils/health';
import { Badge, Button, Dialog, Field } from '../../ui';
import { FormFooter } from './FormFooter';

type LimitKey = keyof HealthLimits;

const FIELDS: { key: LimitKey; label: string }[] = [
  { key: 'notice_low', label: 'Nhắc khi dưới' },
  { key: 'urgent_low', label: 'Khẩn khi dưới' },
  { key: 'notice_high', label: 'Nhắc khi từ' },
  { key: 'urgent_high', label: 'Khẩn khi từ' },
];
const DIASTOLIC_FIELDS: { key: LimitKey; label: string }[] = [
  { key: 'notice_high2', label: 'Số dưới: nhắc khi từ' },
  { key: 'urgent_high2', label: 'Số dưới: khẩn khi từ' },
];

interface ThresholdsDialogProps {
  profile: HealthProfile;
  initialKind: HealthKind;
  onClose: () => void;
  onSaved: () => void;
}

export function ThresholdsDialog({ profile, initialKind, onClose, onSaved }: ThresholdsDialogProps) {
  const [kind, setKind] = useState<HealthKind>(initialKind);
  const [thresholds, setThresholds] = useState<HealthThreshold[] | null>(null);
  const [texts, setTexts] = useState<Partial<Record<LimitKey, string>>>({});
  const [error, setError] = useState('');
  const [saved, setSaved] = useState('');
  const [saving, setSaving] = useState(false);

  const show = (list: HealthThreshold[], next: HealthKind) => {
    const limits = list.find((t) => t.kind === next)?.limits;
    setTexts(
      Object.fromEntries(
        Object.entries(limits ?? {}).map(([key, v]) => [key, v === null ? '' : formatNumber(v)])
      )
    );
  };

  useEffect(() => {
    healthApi<HealthThreshold[]>(`/profiles/${profile.id}/thresholds`)
      .then((list) => {
        setThresholds(list);
        show(list, initialKind);
      })
      .catch((e) => setError(errorText(e)));
  }, [profile.id, initialKind]);

  const save = async (limits: Partial<HealthLimits> | null) => {
    setSaving(true);
    setError('');
    setSaved('');
    try {
      const list = await healthApi<HealthThreshold[]>(`/profiles/${profile.id}/thresholds`, 'PUT', { kind, limits });
      setThresholds(list);
      show(list, kind);
      setSaved(`Đã lưu ngưỡng ${kindInfo(kind).label}.`);
      onSaved();
    } catch (e) {
      setError(errorText(e));
    } finally {
      setSaving(false);
    }
  };

  const fields = kind === 'blood_pressure' ? [...FIELDS, ...DIASTOLIC_FIELDS] : FIELDS;
  const current = thresholds?.find((t) => t.kind === kind);

  const submit = (e: FormEvent) => {
    e.preventDefault();
    const limits = Object.fromEntries(fields.map((f) => [f.key, parseNumber(texts[f.key] ?? '')]));
    if (Object.values(limits).some((v) => Number.isNaN(v))) {
      return setError('Ngưỡng phải là số, hoặc để trống');
    }
    save(limits);
  };

  return (
    <Dialog title={`Ngưỡng nhắc nhở của ${profile.full_name}`} onClose={onClose}>
      <p className="mt-1 text-[0.8125rem] text-muted">
        Ngưỡng có sẵn chỉ là mốc chung cho người lớn. Người có bệnh nền, người đang dùng thuốc và trẻ
        em nên đặt theo lời dặn của bác sĩ. Để trống tất cả là không nhắc chỉ số này.
      </p>
      <form onSubmit={submit} className="mt-4 space-y-4">
        <Field label="Chỉ số">
          <select
            value={kind}
            onChange={(e) => {
              const next = e.target.value as HealthKind;
              setKind(next);
              setError('');
              setSaved('');
              show(thresholds ?? [], next);
            }}
            className="field"
          >
            {HEALTH_KINDS.map((k) => (
              <option key={k.key} value={k.key}>
                {k.label} ({k.unit})
              </option>
            ))}
          </select>
        </Field>
        {current && (
          <div className="flex min-h-8 flex-wrap items-center gap-2">
            {current.is_custom ? (
              <>
                <Badge tone="accent">Ngưỡng riêng</Badge>
                <Button size="sm" disabled={saving} onClick={() => save(null)}>
                  Quay về mặc định
                </Button>
              </>
            ) : (
              <Badge>{current.limits ? 'Ngưỡng mặc định' : 'Chưa có ngưỡng mặc định'}</Badge>
            )}
          </div>
        )}
        <div className="grid grid-cols-2 gap-4">
          {fields.map((f) => (
            <Field key={f.key} label={f.label}>
              <input
                type="text"
                inputMode="decimal"
                value={texts[f.key] ?? ''}
                onChange={(e) => setTexts({ ...texts, [f.key]: e.target.value })}
                className="field"
              />
            </Field>
          ))}
        </div>
        {saved && (
          <p role="status" className="text-sm font-semibold text-accent">
            {saved}
          </p>
        )}
        <FormFooter error={error} saving={saving || !thresholds} submitLabel="Lưu ngưỡng" onClose={onClose} />
      </form>
    </Dialog>
  );
}
