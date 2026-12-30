import { useState } from 'react';
import type { FormEvent } from 'react';
import type { HealthKind } from '../../../types/health';
import { HEALTH_KINDS, errorText, healthApi, kindInfo, parseNumber } from '../../../utils/health';
import { Dialog, Field } from '../../ui';
import { FormFooter } from './FormFooter';

interface ReadingDialogProps {
  profileId: string;
  profileName: string;
  initialKind: HealthKind;
  onClose: () => void;
  onSaved: (kind: HealthKind) => void;
}

export function ReadingDialog({ profileId, profileName, initialKind, onClose, onSaved }: ReadingDialogProps) {
  const [kind, setKind] = useState<HealthKind>(
    kindInfo(initialKind).sensorOnly ? 'blood_pressure' : initialKind
  );
  const [value, setValue] = useState('');
  const [value2, setValue2] = useState('');
  const [note, setNote] = useState('');
  const [measuredAt, setMeasuredAt] = useState('');
  const [error, setError] = useState('');
  const [saving, setSaving] = useState(false);
  const info = kindInfo(kind);
  const isPressure = kind === 'blood_pressure';

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    const main = parseNumber(value);
    const low = isPressure ? parseNumber(value2) : null;
    if (main === null || Number.isNaN(main) || Number.isNaN(low)) {
      return setError(`Số đo phải là số, ví dụ ${info.placeholder}`);
    }
    setSaving(true);
    try {
      await healthApi(`/profiles/${profileId}/readings`, 'POST', {
        kind,
        value: main,
        value2: low,
        note,
        measured_at: measuredAt ? new Date(measuredAt).toISOString() : null,
      });
      onSaved(kind);
    } catch (err) {
      setError(errorText(err));
      setSaving(false);
    }
  };

  return (
    <Dialog title={`Nhập số đo cho ${profileName}`} onClose={onClose}>
      <form onSubmit={submit} className="mt-4 space-y-4">
        <Field label="Chỉ số">
          <select
            value={kind}
            onChange={(e) => {
              setKind(e.target.value as HealthKind);
              setValue('');
              setValue2('');
              setError('');
            }}
            className="field"
          >
            {HEALTH_KINDS.filter((k) => !k.sensorOnly).map((k) => (
              <option key={k.key} value={k.key}>
                {k.label}
              </option>
            ))}
          </select>
        </Field>
        <div className="grid gap-4 sm:grid-cols-2">
          <Field label={isPressure ? 'Số trên, tâm thu (mmHg)' : `${info.label} (${info.unit})`}>
            <input
              type="text"
              inputMode="decimal"
              required
              value={value}
              onChange={(e) => setValue(e.target.value)}
              placeholder={info.placeholder}
              className="field"
            />
          </Field>
          {isPressure && (
            <Field label="Số dưới, tâm trương (mmHg)">
              <input
                type="text"
                inputMode="decimal"
                required
                value={value2}
                onChange={(e) => setValue2(e.target.value)}
                placeholder="80"
                className="field"
              />
            </Field>
          )}
          <Field label="Đo lúc (để trống là bây giờ)">
            <input
              type="datetime-local"
              value={measuredAt}
              onChange={(e) => setMeasuredAt(e.target.value)}
              className="field"
            />
          </Field>
        </div>
        <Field label="Ghi chú">
          <input
            type="text"
            maxLength={300}
            value={note}
            onChange={(e) => setNote(e.target.value)}
            placeholder="Sau khi ăn, vừa vận động..."
            className="field"
          />
        </Field>
        <FormFooter error={error} saving={saving} submitLabel="Lưu số đo" onClose={onClose} />
      </form>
    </Dialog>
  );
}
