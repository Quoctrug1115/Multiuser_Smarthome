import { useEffect, useState } from 'react';
import type { FormEvent } from 'react';
import { Pencil, Plus, Trash2, X } from 'lucide-react';
import type { HealthProfile, Medication } from '../../../types/health';
import type { Device } from '../../../types/smarthome';
import { WEEKDAYS, errorText, formatDays, healthApi, stockText } from '../../../utils/health';
import { Badge, Button, Dialog, Field } from '../../ui';
import { FormFooter } from './FormFooter';
import { StockForm } from './StockForm';

interface MedicationsDialogProps {
  profile: HealthProfile;
  devices: Device[];
  onClose: () => void;
  onChanged: () => void;
}

type MedicationFields = Omit<Medication, 'id' | 'stock' | 'per_dose' | 'covered_until' | 'is_low'>;

const NEW_MEDICATION: MedicationFields = {
  name: '',
  dose: null,
  note: null,
  times: ['07:00'],
  days: 127,
  light_device_id: null,
  is_active: true,
};

export function MedicationsDialog({ profile, devices, onClose, onChanged }: MedicationsDialogProps) {
  const [list, setList] = useState<Medication[] | null>(null);
  const [editing, setEditing] = useState<Medication | 'new' | null>(null);
  const [counting, setCounting] = useState<Medication | null>(null);
  const [reload, setReload] = useState(0);
  const [error, setError] = useState('');
  const canEdit = profile.access !== 'view';

  useEffect(() => {
    healthApi<Medication[]>(`/profiles/${profile.id}/medications`)
      .then((meds) => {
        setList(meds);
        setError('');
      })
      .catch((e) => setError(errorText(e)));
  }, [profile.id, reload]);

  const changed = () => {
    setEditing(null);
    setCounting(null);
    setReload((n) => n + 1);
    onChanged();
  };

  const remove = async (m: Medication) => {
    if (!confirm(`Xóa "${m.name}" và toàn bộ lịch sử uống thuốc này?\n\nNếu chỉ tạm ngừng, hãy bấm sửa rồi bỏ chọn "Đang dùng".`)) return;
    try {
      await healthApi(`/medications/${m.id}`, 'DELETE');
      changed();
    } catch (e) {
      setError(errorText(e));
    }
  };

  if (editing) {
    return (
      <Dialog
        key="form"
        title={editing === 'new' ? 'Thêm thuốc' : `Sửa ${editing.name}`}
        onClose={() => setEditing(null)}
      >
        <MedicationForm
          profileId={profile.id}
          medication={editing === 'new' ? null : editing}
          lights={devices.filter((d) => d.device_type.toLowerCase().includes('light'))}
          onClose={() => setEditing(null)}
          onSaved={changed}
        />
      </Dialog>
    );
  }

  if (counting) {
    return (
      <Dialog key="stock" title={`Số thuốc ${counting.name}`} onClose={() => setCounting(null)}>
        <StockForm medication={counting} onClose={() => setCounting(null)} onSaved={changed} />
      </Dialog>
    );
  }

  return (
    <Dialog key="list" title={`Thuốc của ${profile.full_name}`} onClose={onClose}>
      <p className="mt-1 text-[0.8125rem] text-muted">
        Ứng dụng chỉ nhắc theo lịch bạn nhập. Thuốc và liều dùng phải theo chỉ định của bác sĩ.
      </p>
      {error && <p role="alert" className="mt-3 text-sm text-danger">{error}</p>}
      {!list && !error && <p className="mt-4 text-sm text-muted">Đang tải...</p>}
      {list?.length === 0 && <p className="mt-4 text-sm text-muted">Chưa có thuốc nào.</p>}
      <ul className="mt-4 divide-y divide-line">
        {list?.map((m) => (
          <li key={m.id} className="flex items-start gap-3 py-3">
            <div className="min-w-0 flex-1">
              <div className="flex flex-wrap items-center gap-2 font-semibold">
                {m.name}
                {!m.is_active && <Badge>Đã ngừng</Badge>}
              </div>
              <div className="text-[0.8125rem] text-muted">
                {[m.dose, m.times.join(', '), formatDays(m.days)].filter(Boolean).join(' · ')}
              </div>
              {m.note && <div className="text-[0.8125rem] text-muted">{m.note}</div>}
              {m.stock !== null && (
                <div className={`text-[0.8125rem] ${m.is_low ? 'font-semibold text-danger' : 'text-muted'}`}>
                  {stockText(m)}
                </div>
              )}
              {canEdit && m.is_active && (
                <Button size="sm" className="mt-1.5" onClick={() => setCounting(m)}>
                  {m.stock === null ? 'Theo dõi số thuốc' : 'Cập nhật số thuốc'}
                </Button>
              )}
            </div>
            {canEdit && (
              <>
                <Button variant="ghost" size="icon" title="Sửa thuốc" aria-label={`Sửa ${m.name}`} onClick={() => setEditing(m)}>
                  <Pencil size={16} />
                </Button>
                <Button variant="danger" size="icon" title="Xóa thuốc" aria-label={`Xóa ${m.name}`} onClick={() => remove(m)}>
                  <Trash2 size={16} />
                </Button>
              </>
            )}
          </li>
        ))}
      </ul>
      <div className="mt-4 flex justify-end gap-2">
        <Button onClick={onClose}>Đóng</Button>
        {canEdit && (
          <Button variant="primary" onClick={() => setEditing('new')}>
            <Plus size={16} /> Thêm thuốc
          </Button>
        )}
      </div>
    </Dialog>
  );
}

interface MedicationFormProps {
  profileId: string;
  medication: Medication | null;
  lights: Device[];
  onClose: () => void;
  onSaved: () => void;
}

function MedicationForm({ profileId, medication, lights, onClose, onSaved }: MedicationFormProps) {
  const [form, setForm] = useState<MedicationFields>(medication ?? NEW_MEDICATION);
  const [error, setError] = useState('');
  const [saving, setSaving] = useState(false);
  const set = (patch: Partial<Medication>) => setForm({ ...form, ...patch });

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    setSaving(true);
    try {
      if (medication) await healthApi(`/medications/${medication.id}`, 'PUT', form);
      else await healthApi(`/profiles/${profileId}/medications`, 'POST', form);
      onSaved();
    } catch (err) {
      setError(errorText(err));
      setSaving(false);
    }
  };

  return (
    <form onSubmit={submit} className="mt-4 space-y-4">
      <div className="grid gap-4 sm:grid-cols-2">
        <Field label="Tên thuốc">
          <input
            type="text"
            required
            maxLength={100}
            value={form.name}
            onChange={(e) => set({ name: e.target.value })}
            className="field"
          />
        </Field>
        <Field label="Liều dùng mỗi lần">
          <input
            type="text"
            maxLength={100}
            value={form.dose ?? ''}
            onChange={(e) => set({ dose: e.target.value })}
            placeholder="1 viên"
            className="field"
          />
        </Field>
      </div>

      <fieldset>
        <legend className="mb-1 text-[0.8125rem] font-medium text-muted">Giờ uống</legend>
        <div className="flex flex-wrap gap-2">
          {form.times.map((time, i) => (
            // Các ô giờ chỉ thêm ở cuối, nên thứ tự là đủ để phân biệt
            <span key={i} className="inline-flex items-center gap-1">
              <input
                type="time"
                required
                aria-label={`Giờ uống ${i + 1}`}
                value={time}
                onChange={(e) => set({ times: form.times.map((t, j) => (j === i ? e.target.value : t)) })}
                className="field w-auto!"
              />
              {form.times.length > 1 && (
                <Button
                  variant="ghost"
                  size="icon"
                  title="Bỏ giờ này"
                  aria-label={`Bỏ giờ uống ${i + 1}`}
                  onClick={() => set({ times: form.times.filter((_, j) => j !== i) })}
                >
                  <X size={16} />
                </Button>
              )}
            </span>
          ))}
          {form.times.length < 8 && (
            <Button onClick={() => set({ times: [...form.times, '19:00'] })}>
              <Plus size={16} /> Thêm giờ
            </Button>
          )}
        </div>
      </fieldset>

      <fieldset>
        <legend className="mb-1 text-[0.8125rem] font-medium text-muted">Ngày trong tuần</legend>
        <div className="flex flex-wrap gap-1.5">
          {WEEKDAYS.map((label, i) => {
            const on = (form.days & (1 << i)) !== 0;
            return (
              <button
                key={label}
                type="button"
                aria-pressed={on}
                onClick={() => set({ days: form.days ^ (1 << i) })}
                className={`min-h-10 min-w-10 rounded-full border px-2.5 text-sm font-semibold transition-colors duration-150 ${
                  on ? 'border-accent bg-accent text-on-accent' : 'border-control text-muted hover:border-accent'
                }`}
              >
                {label}
              </button>
            );
          })}
        </div>
      </fieldset>

      <Field label="Bật đèn để nhắc (không bắt buộc)">
        <select
          value={form.light_device_id ?? ''}
          onChange={(e) => set({ light_device_id: e.target.value || null })}
          className="field"
        >
          <option value="">Không dùng đèn</option>
          {lights.map((d) => (
            <option key={d.id} value={d.id}>
              {d.name}
              {d.room_name ? `, ${d.room_name}` : ''}
            </option>
          ))}
        </select>
      </Field>

      <Field label="Ghi chú">
        <input
          type="text"
          maxLength={300}
          value={form.note ?? ''}
          onChange={(e) => set({ note: e.target.value })}
          placeholder="Uống sau ăn"
          className="field"
        />
      </Field>

      <label className="flex min-h-10 items-center gap-3 text-sm font-medium">
        <input
          type="checkbox"
          checked={form.is_active}
          onChange={(e) => set({ is_active: e.target.checked })}
          className="size-5 accent-(--accent)"
        />
        Đang dùng (bỏ chọn để tạm ngừng nhắc)
      </label>

      <FormFooter error={error} saving={saving} submitLabel="Lưu thuốc" onClose={onClose} />
    </form>
  );
}
