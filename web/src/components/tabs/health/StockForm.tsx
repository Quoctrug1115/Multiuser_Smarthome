import { useState } from 'react';
import type { FormEvent } from 'react';
import type { Medication } from '../../../types/health';
import { errorText, formatPills, healthApi, parseNumber } from '../../../utils/health';
import { Button, Field, Segmented } from '../../ui';
import { FormFooter } from './FormFooter';

const MODES = [
  { key: 'add', label: 'Mới mua thêm' },
  { key: 'set', label: 'Đếm lại' },
] as const;
type Mode = (typeof MODES)[number]['key'];

interface StockFormProps {
  medication: Medication;
  onClose: () => void;
  onSaved: () => void;
}

/** Nhập số viên đang có, hoặc cộng thêm khi mới mua. */
export function StockForm({ medication, onClose, onSaved }: StockFormProps) {
  const isTracked = medication.stock !== null;
  const [mode, setMode] = useState<Mode>(isTracked ? 'add' : 'set');
  const [amount, setAmount] = useState('');
  const [perDose, setPerDose] = useState(formatPills(medication.per_dose));
  const [error, setError] = useState('');
  const [saving, setSaving] = useState(false);

  const save = async (body: { mode: Mode; amount: number | null; per_dose: number }) => {
    setSaving(true);
    try {
      await healthApi(`/medications/${medication.id}/stock`, 'POST', body);
      onSaved();
    } catch (e) {
      setError(errorText(e));
      setSaving(false);
    }
  };

  const submit = (e: FormEvent) => {
    e.preventDefault();
    const count = parseNumber(amount);
    const per = parseNumber(perDose);
    if (count === null || per === null || Number.isNaN(count) || Number.isNaN(per)) {
      return setError('Số viên phải là số, ví dụ 30 hoặc 0,5');
    }
    save({ mode, amount: count, per_dose: per });
  };

  return (
    <form onSubmit={submit} className="mt-4 space-y-4">
      <p className="text-[0.8125rem] text-muted">
        {isTracked && `Đang còn ${formatPills(medication.stock ?? 0)} viên. `}
        Mỗi lần bấm "Đã uống", app trừ số viên của một lần. Quên bấm thì số này sẽ lệch, hãy đếm lại khi cần. Còn đủ
        dưới 5 ngày, app sẽ báo.
      </p>
      {isTracked && <Segmented label="Cách cập nhật" options={MODES} value={mode} onChange={setMode} />}
      <div className="grid gap-4 sm:grid-cols-2">
        <Field label={mode === 'add' ? 'Số viên mới mua' : 'Số viên đang có'}>
          <input
            type="text"
            inputMode="decimal"
            required
            value={amount}
            onChange={(e) => setAmount(e.target.value)}
            placeholder="30"
            className="field"
          />
        </Field>
        <Field label="Số viên mỗi lần uống">
          <input
            type="text"
            inputMode="decimal"
            required
            value={perDose}
            onChange={(e) => setPerDose(e.target.value)}
            placeholder="1"
            className="field"
          />
        </Field>
      </div>
      {isTracked && (
        <Button
          variant="ghost"
          disabled={saving}
          onClick={() => save({ mode: 'set', amount: null, per_dose: medication.per_dose })}
        >
          Thôi theo dõi số viên
        </Button>
      )}
      <FormFooter error={error} saving={saving} submitLabel="Lưu số viên" onClose={onClose} />
    </form>
  );
}
