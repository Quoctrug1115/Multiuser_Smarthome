import { useCallback, useEffect, useState } from 'react';
import type { FormEvent } from 'react';
import type { EnergyBudget } from '../types/smarthome';
import { api, errorText } from '../utils/api';
import { Badge, Button, Dialog, Field, Panel, SectionHeader } from './ui';
import { formatKwh, formatVnd, parseAmount } from './ui/energy';
import { FormFooter } from './tabs/health/FormFooter';

const REFRESH_MS = 60_000;

interface EnergyBudgetCardProps {
  /** Chủ nhà và Admin. */
  canEdit: boolean;
  /** Đổi đơn giá thì số tiền trên biểu đồ cũng phải tính lại. */
  onSaved: () => void;
}

/** Tiền điện tháng này so với hạn mức, kèm dự báo cuối tháng. */
export function EnergyBudgetCard({ canEdit, onSaved }: EnergyBudgetCardProps) {
  const [budget, setBudget] = useState<EnergyBudget | null>(null);
  const [error, setError] = useState('');
  const [editing, setEditing] = useState(false);

  const load = useCallback(async () => {
    try {
      setBudget(await api<EnergyBudget>('/energy/budget'));
      setError('');
    } catch (e) {
      setError(errorText(e));
    }
  }, []);

  useEffect(() => {
    const first = setTimeout(load, 0);
    const timer = setInterval(load, REFRESH_MS);
    return () => {
      clearTimeout(first);
      clearInterval(timer);
    };
  }, [load]);

  const limit = budget?.monthly_limit ?? null;
  const percent = Math.floor(budget?.percent ?? 0);
  const mayExceed = budget?.status !== 'over' && limit !== null && (budget?.forecast_cost ?? 0) > limit;

  return (
    <Panel className="p-5">
      <SectionHeader
        title={budget ? `Tiền điện tháng ${budget.month}` : 'Tiền điện tháng này'}
        hint="Chỉ tính thiết bị trong app, không phải cả hóa đơn"
      >
        {canEdit && budget && (
          <Button onClick={() => setEditing(true)}>{limit === null ? 'Đặt hạn mức' : 'Sửa hạn mức'}</Button>
        )}
      </SectionHeader>

      {error && (
        <p role="alert" className="mt-4 text-sm text-danger">
          {error}
        </p>
      )}

      {budget && (
        <>
          <dl className="mt-4 grid gap-4 sm:grid-cols-3">
            <div>
              <dt className="text-[0.8125rem] text-muted">Đã dùng</dt>
              <dd className="text-2xl font-semibold tracking-tight">{formatVnd(budget.used_cost)}</dd>
              <dd className="text-[0.8125rem] text-muted">
                {formatKwh(budget.used_kwh)} kWh × {formatVnd(budget.unit_price)}
              </dd>
            </div>
            <div>
              <dt className="text-[0.8125rem] text-muted">Dự báo cuối tháng</dt>
              {budget.forecast_cost === null ? (
                <>
                  <dd className="text-base font-semibold">Chưa đủ dữ liệu</dd>
                  <dd className="text-[0.8125rem] text-muted">Cần ít nhất 3 ngày có số liệu trong tuần qua</dd>
                </>
              ) : (
                <>
                  <dd className="text-2xl font-semibold tracking-tight">~{formatVnd(budget.forecast_cost)}</dd>
                  <dd className="text-[0.8125rem] text-muted">
                    {mayExceed ? <Badge tone="accent">Có thể vượt hạn mức</Badge> : 'Theo mức dùng 7 ngày gần nhất'}
                  </dd>
                </>
              )}
            </div>
            <div>
              <dt className="text-[0.8125rem] text-muted">Hạn mức</dt>
              {limit === null ? (
                <dd className="text-base font-semibold">Chưa đặt</dd>
              ) : (
                <>
                  <dd className="text-2xl font-semibold tracking-tight">{formatVnd(limit)}</dd>
                  <dd className="text-[0.8125rem] text-muted">
                    {budget.status === 'over' ? (
                      <Badge tone="danger">Đã vượt hạn mức</Badge>
                    ) : (
                      `Còn ${formatVnd(limit - budget.used_cost)}`
                    )}
                  </dd>
                </>
              )}
            </div>
          </dl>

          {limit !== null && (
            <div className="mt-4 flex items-center gap-3">
              <div
                role="progressbar"
                aria-label="Đã dùng so với hạn mức"
                aria-valuemin={0}
                aria-valuemax={100}
                aria-valuenow={Math.min(100, percent)}
                aria-valuetext={`${percent}%`}
                className="h-2.5 flex-1 overflow-hidden rounded-full bg-line"
              >
                <div
                  style={{ width: `${Math.min(100, percent)}%` }}
                  className={`h-full rounded-full ${budget.status === 'over' ? 'bg-danger' : 'bg-chart'}`}
                />
              </div>
              <span className="text-sm font-semibold">{percent}%</span>
            </div>
          )}
        </>
      )}

      {editing && budget && (
        <BudgetDialog
          budget={budget}
          onClose={() => setEditing(false)}
          onSaved={(saved) => {
            setBudget(saved);
            setEditing(false);
            onSaved();
          }}
        />
      )}
    </Panel>
  );
}

interface BudgetDialogProps {
  budget: EnergyBudget;
  onClose: () => void;
  onSaved: (budget: EnergyBudget) => void;
}

function BudgetDialog({ budget, onClose, onSaved }: BudgetDialogProps) {
  const [price, setPrice] = useState(budget.unit_price.toLocaleString('vi-VN'));
  const [limit, setLimit] = useState(budget.monthly_limit?.toLocaleString('vi-VN') ?? '');
  const [error, setError] = useState('');
  const [saving, setSaving] = useState(false);

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    const unitPrice = parseAmount(price);
    const monthlyLimit = parseAmount(limit);
    if (unitPrice === null || Number.isNaN(unitPrice) || Number.isNaN(monthlyLimit)) {
      return setError('Vui lòng nhập số tiền, ví dụ 500.000');
    }
    setSaving(true);
    try {
      onSaved(
        await api<EnergyBudget>('/energy/budget', 'PUT', { unit_price: unitPrice, monthly_limit: monthlyLimit })
      );
    } catch (e) {
      setError(errorText(e));
      setSaving(false);
    }
  };

  return (
    <Dialog title="Hạn mức tiền điện" onClose={onClose}>
      <form onSubmit={submit} className="mt-4 space-y-4">
        <Field label="Hạn mức mỗi tháng (đ), để trống nếu không đặt">
          <input
            type="text"
            inputMode="decimal"
            value={limit}
            onChange={(e) => setLimit(e.target.value)}
            placeholder="500.000"
            className="field"
          />
        </Field>
        <Field label="Giá điện trung bình (đ/kWh)">
          <input
            type="text"
            inputMode="decimal"
            required
            value={price}
            onChange={(e) => setPrice(e.target.value)}
            placeholder={budget.default_unit_price.toLocaleString('vi-VN')}
            className="field"
          />
        </Field>
        <p className="text-[0.8125rem] text-muted">
          Giá trung bình: lấy tổng tiền trên hóa đơn chia cho số kWh. App báo cả nhà khi dùng tới 80% và khi vượt hạn
          mức, mỗi mức một lần trong tháng.
        </p>
        <FormFooter error={error} saving={saving} submitLabel="Lưu hạn mức" onClose={onClose} />
      </form>
    </Dialog>
  );
}
