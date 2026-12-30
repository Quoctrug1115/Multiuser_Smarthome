import { Plus, X } from 'lucide-react';
import {
  MAX_CONDITIONS,
  OPERATORS,
  RANGE_LABEL,
  TIME_LABEL,
  metricOptions,
  newCondition,
  removeCondition,
} from '../../../utils/condition';
import type { Condition } from '../../../utils/condition';
import { Button, Field } from '../../ui';

interface ConditionFieldsProps {
  value: Condition[];
  onChange: (next: Condition[]) => void;
}

/** Các ô chọn điều kiện. Nhiều điều kiện thì phải đúng cùng lúc luật mới chạy. */
export function ConditionFields({ value, onChange }: ConditionFieldsProps) {
  const update = (index: number, change: Partial<Condition>) =>
    onChange(value.map((c, i) => (i === index ? { ...c, ...change } : c)));

  const time = (index: number, key: 'at' | 'from' | 'to', label: string, className: string) => (
    <Field label={label} className={className}>
      <input
        type="time"
        required
        value={value[index][key]}
        onChange={(e) => update(index, { [key]: e.target.value })}
        className="field"
      />
    </Field>
  );

  return (
    <div className="space-y-3">
      {value.map((c, i) => (
        <div key={i} role="group" aria-label={`Điều kiện ${i + 1}`}>
          {i > 0 && (
            <div className="mb-1 flex items-center justify-between">
              <span className="text-[0.8125rem] font-semibold">và</span>
              <Button
                variant="danger"
                size="icon"
                title="Bỏ điều kiện này"
                aria-label={`Bỏ điều kiện ${i + 1}`}
                onClick={() => onChange(removeCondition(value, i))}
              >
                <X size={16} />
              </Button>
            </div>
          )}
          <div className="grid grid-cols-12 gap-3">
            <Field label="Theo" className={c.metric === RANGE_LABEL ? 'col-span-12 sm:col-span-4' : 'col-span-12 sm:col-span-5'}>
              <select
                value={c.metric}
                onChange={(e) => onChange(value.map((old, j) => (j === i ? newCondition(e.target.value) : old)))}
                className="field"
              >
                {metricOptions(value, i).map((label) => (
                  <option key={label} value={label}>
                    {label}
                  </option>
                ))}
              </select>
            </Field>
            {c.metric === TIME_LABEL && time(i, 'at', 'Lúc (hằng ngày)', 'col-span-12 sm:col-span-7')}
            {c.metric === RANGE_LABEL && (
              <>
                {time(i, 'from', 'Từ', 'col-span-12 min-[420px]:col-span-6 sm:col-span-4')}
                {time(i, 'to', 'Đến', 'col-span-12 min-[420px]:col-span-6 sm:col-span-4')}
              </>
            )}
            {c.metric !== TIME_LABEL && c.metric !== RANGE_LABEL && (
              <>
                <Field label="So sánh" className="col-span-5 sm:col-span-3">
                  <select value={c.operator} onChange={(e) => update(i, { operator: e.target.value })} className="field">
                    {OPERATORS.map((op) => (
                      <option key={op} value={op}>
                        {op}
                      </option>
                    ))}
                  </select>
                </Field>
                <Field label="Ngưỡng" className="col-span-7 sm:col-span-4">
                  <input
                    type="number"
                    step="any"
                    required
                    value={c.threshold}
                    onChange={(e) => update(i, { threshold: e.target.value })}
                    className="field"
                  />
                </Field>
              </>
            )}
          </div>
        </div>
      ))}
      {value.length < MAX_CONDITIONS && (
        <Button
          size="sm"
          onClick={() => {
            const used = value.map((c) => c.metric);
            const next = metricOptions([...value, newCondition()], value.length).find((m) => !used.includes(m));
            onChange([...value, newCondition(next)]);
          }}
        >
          <Plus size={16} /> Thêm điều kiện
        </Button>
      )}
    </div>
  );
}
