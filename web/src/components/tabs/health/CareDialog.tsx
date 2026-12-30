import { useEffect, useState } from 'react';
import type { FormEvent } from 'react';
import type { CareInfo, CareSettings, HealthProfile } from '../../../types/health';
import { errorText, formatNumber, healthApi, parseNumber } from '../../../utils/health';
import { Dialog, Field } from '../../ui';
import { FormFooter } from './FormFooter';

const DEFAULTS: Omit<CareSettings, 'chip_id'> = {
  motion_enabled: true,
  motion_hours: 4,
  active_from: '07:00',
  active_to: '21:00',
  climate_enabled: true,
  max_temperature: 35,
  max_humidity: 80,
};

interface CareDialogProps {
  profile: HealthProfile;
  onClose: () => void;
  onSaved: () => void;
}

export function CareDialog({ profile, onClose, onSaved }: CareDialogProps) {
  const [chips, setChips] = useState<CareInfo['chips'] | null>(null);
  const [form, setForm] = useState<CareSettings | null>(null);
  const [error, setError] = useState('');

  useEffect(() => {
    healthApi<CareInfo>(`/profiles/${profile.id}/care`)
      .then((care) => {
        setChips(care.chips);
        setForm(care.settings ?? (care.chips[0] ? { chip_id: care.chips[0].chip_id, ...DEFAULTS } : null));
      })
      .catch((e) => setError(errorText(e)));
  }, [profile.id]);

  return (
    <Dialog title="Theo dõi bằng cảm biến trong nhà" onClose={onClose}>
      <p className="mt-1 text-[0.8125rem] text-muted">
        Hợp với người ở một mình hoặc phòng riêng, vì cảm biến chỉ biết có người, không biết là ai. Đây là
        tính năng nhắc nhở, không thay cho việc gọi hỏi thăm hay gọi 115.
      </p>
      {!form && (
        <p className={`mt-4 text-sm ${error ? 'text-danger' : 'text-muted'}`}>
          {error || (chips ? 'Nhà chưa có cảm biến nào. Hãy thêm thiết bị ở mục Phòng & Thiết bị trước.' : 'Đang tải...')}
        </p>
      )}
      {form && chips && (
        <CareForm profileId={profile.id} initial={form} chips={chips} onClose={onClose} onSaved={onSaved} />
      )}
    </Dialog>
  );
}

interface CareFormProps {
  profileId: string;
  initial: CareSettings;
  chips: CareInfo['chips'];
  onClose: () => void;
  onSaved: () => void;
}

function CareForm({ profileId, initial, chips, onClose, onSaved }: CareFormProps) {
  const [form, setForm] = useState(initial);
  const [numbers, setNumbers] = useState({
    motion_hours: formatNumber(initial.motion_hours),
    max_temperature: formatNumber(initial.max_temperature),
    max_humidity: formatNumber(initial.max_humidity),
  });
  const [error, setError] = useState('');
  const [saving, setSaving] = useState(false);
  const set = (patch: Partial<CareSettings>) => setForm({ ...form, ...patch });
  // Cảm biến đã chọn có thể đã bị gỡ khỏi nhà
  const isMissing = !chips.some((c) => c.chip_id === form.chip_id);

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    const parsed = {
      motion_hours: parseNumber(numbers.motion_hours),
      max_temperature: parseNumber(numbers.max_temperature),
      max_humidity: parseNumber(numbers.max_humidity),
    };
    if (Object.values(parsed).some((v) => v === null || Number.isNaN(v))) {
      return setError('Số giờ, nhiệt độ và độ ẩm phải là số');
    }
    setSaving(true);
    try {
      await healthApi(`/profiles/${profileId}/care`, 'PUT', { ...form, ...parsed });
      onSaved();
    } catch (err) {
      setError(errorText(err));
      setSaving(false);
    }
  };

  const numberField = (key: keyof typeof numbers, label: string) => (
    <Field label={label}>
      <input
        type="text"
        inputMode="decimal"
        value={numbers[key]}
        onChange={(e) => setNumbers({ ...numbers, [key]: e.target.value })}
        className="field"
      />
    </Field>
  );

  return (
    <form onSubmit={submit} className="mt-4 space-y-4">
      <Field label="Cảm biến">
        <select value={form.chip_id} onChange={(e) => set({ chip_id: e.target.value })} className="field">
          {isMissing && <option value={form.chip_id}>{form.chip_id} (không còn trong nhà)</option>}
          {chips.map((c) => (
            <option key={c.chip_id} value={c.chip_id}>
              {c.rooms ? `${c.rooms} (${c.chip_id})` : c.chip_id}
            </option>
          ))}
        </select>
      </Field>

      <Toggle checked={form.motion_enabled} onChange={(motion_enabled) => set({ motion_enabled })}>
        Báo khi lâu không thấy chuyển động
      </Toggle>
      {form.motion_enabled && (
        <div className="grid gap-4 min-[420px]:grid-cols-3">
          {numberField('motion_hours', 'Sau số giờ')}
          <Field label="Từ">
            <input
              type="time"
              required
              value={form.active_from}
              onChange={(e) => set({ active_from: e.target.value })}
              className="field"
            />
          </Field>
          <Field label="Đến">
            <input
              type="time"
              required
              // Ô nhập giờ không hiện được 24:00
              value={form.active_to === '24:00' ? '23:59' : form.active_to}
              onChange={(e) => set({ active_to: e.target.value })}
              className="field"
            />
          </Field>
        </div>
      )}

      <Toggle checked={form.climate_enabled} onChange={(climate_enabled) => set({ climate_enabled })}>
        Báo khi phòng quá nóng hoặc quá ẩm liên tục 10 phút
      </Toggle>
      {form.climate_enabled && (
        <div className="grid grid-cols-2 gap-4">
          {numberField('max_temperature', 'Nhiệt độ từ (°C)')}
          {numberField('max_humidity', 'Độ ẩm từ (%)')}
        </div>
      )}

      <FormFooter error={error} saving={saving} submitLabel="Lưu cài đặt" onClose={onClose} />
    </form>
  );
}

interface ToggleProps {
  checked: boolean;
  onChange: (checked: boolean) => void;
  children: React.ReactNode;
}

function Toggle({ checked, onChange, children }: ToggleProps) {
  return (
    <label className="flex min-h-10 items-center gap-3 text-sm font-medium">
      <input
        type="checkbox"
        checked={checked}
        onChange={(e) => onChange(e.target.checked)}
        className="size-5 shrink-0 accent-(--accent)"
      />
      {children}
    </label>
  );
}
