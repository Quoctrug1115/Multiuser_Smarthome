import { useState } from 'react';
import type { FormEvent } from 'react';
import { Trash2 } from 'lucide-react';
import type { Appointment, HealthProfile } from '../../../types/health';
import { errorText, healthApi, localToday } from '../../../utils/health';
import { Button, Dialog, Field } from '../../ui';
import { FormFooter } from './FormFooter';

interface AppointmentDialogProps {
  profile: HealthProfile;
  /** null khi thêm lịch mới. */
  appointment: Appointment | null;
  onClose: () => void;
  onSaved: () => void;
}

export function AppointmentDialog({ profile, appointment, onClose, onSaved }: AppointmentDialogProps) {
  const [form, setForm] = useState({
    due_on: appointment?.due_on ?? '',
    due_time: appointment?.due_time ?? '',
    place: appointment?.place ?? '',
    note: appointment?.note ?? '',
  });
  const [error, setError] = useState('');
  const [saving, setSaving] = useState(false);
  const set = (patch: Partial<typeof form>) => setForm({ ...form, ...patch });

  const run = async (action: () => Promise<unknown>) => {
    setSaving(true);
    try {
      await action();
      onSaved();
    } catch (e) {
      setError(errorText(e));
      setSaving(false);
    }
  };

  const submit = (e: FormEvent) => {
    e.preventDefault();
    const body = { ...form, done: appointment?.done ?? false };
    run(() =>
      appointment
        ? healthApi(`/appointments/${appointment.id}`, 'PUT', body)
        : healthApi(`/profiles/${profile.id}/appointments`, 'POST', body)
    );
  };

  const remove = () => {
    if (appointment && confirm('Xóa lịch tái khám này?\n\nApp sẽ không nhắc lịch này nữa.'))
      run(() => healthApi(`/appointments/${appointment.id}`, 'DELETE'));
  };

  const today = localToday();
  return (
    <Dialog title={appointment ? 'Sửa lịch tái khám' : `Thêm lịch tái khám cho ${profile.full_name}`} onClose={onClose}>
      <p className="mt-1 text-[0.8125rem] text-muted">App nhắc trước một ngày.</p>
      <form onSubmit={submit} className="mt-4 space-y-4">
        <div className="grid gap-4 sm:grid-cols-2">
          <Field label="Ngày tái khám">
            <input
              type="date"
              required
              // Lịch đã qua vẫn phải sửa được ghi chú
              min={form.due_on && form.due_on === appointment?.due_on ? undefined : today}
              value={form.due_on}
              onChange={(e) => set({ due_on: e.target.value })}
              className="field"
            />
          </Field>
          <Field label="Giờ hẹn (không bắt buộc)">
            <input type="time" value={form.due_time} onChange={(e) => set({ due_time: e.target.value })} className="field" />
          </Field>
        </div>
        <Field label="Nơi khám">
          <input type="text" maxLength={200} value={form.place} onChange={(e) => set({ place: e.target.value })} className="field" />
        </Field>
        <Field label="Ghi chú (không bắt buộc)">
          <input
            type="text"
            maxLength={300}
            value={form.note}
            onChange={(e) => set({ note: e.target.value })}
            placeholder="Nhịn ăn sáng, mang kết quả cũ"
            className="field"
          />
        </Field>
        {appointment && (
          <Button variant="danger" disabled={saving} onClick={remove}>
            <Trash2 size={16} /> Xóa lịch hẹn
          </Button>
        )}
        <FormFooter error={error} saving={saving} submitLabel="Lưu lịch hẹn" onClose={onClose} />
      </form>
    </Dialog>
  );
}
