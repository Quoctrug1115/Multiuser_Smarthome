import { useCallback, useEffect, useRef, useState } from 'react';
import type { CareInfo, HealthProfile, Measurement } from '../../../types/health';
import { chipLabel, errorText, formatNumber, healthApi, kindInfo } from '../../../utils/health';
import { Badge, Button, Dialog, Field, Orb } from '../../ui';

const POLL_MS = 1000;
/** Mạng chập chờn vài giây thì vẫn chờ tiếp, không bỏ lần đo. */
const MAX_POLL_ERRORS = 5;

const PHASE_TEXT = {
  connecting: 'Đang gọi máy đo...',
  waiting_finger: 'Đặt nhẹ đầu ngón tay lên cảm biến MAX30102',
  measuring: 'Đang đo, hãy ngồi yên và giữ nguyên ngón tay',
};

const failed = (error: string): Measurement => ({
  phase: 'failed',
  progress: 0,
  simulated: false,
  error,
  values: [],
});

interface MeasureDialogProps {
  profile: HealthProfile;
  onClose: () => void;
  onSaved: () => void;
}

/** Đo nhịp tim, SpO2 và nhiệt độ da bằng ESP32, xem kết quả rồi mới lưu. */
export function MeasureDialog({ profile, onClose, onSaved }: MeasureDialogProps) {
  const [chips, setChips] = useState<CareInfo['chips'] | null>(null);
  const [chipId, setChipId] = useState('');
  const [sessionId, setSessionId] = useState<string | null>(null);
  const [state, setState] = useState<Measurement | null>(null);
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  /** Phiên chưa lưu, để báo máy đo dừng khi đóng hộp thoại. */
  const openSession = useRef<string | null>(null);
  const isClosed = useRef(false);

  const drop = useCallback((id: string) => {
    healthApi(`/measure/${id}`, 'DELETE').catch(() => {
      // Không báo được thì máy chủ tự bỏ phiên sau ít phút
    });
  }, []);

  useEffect(() => {
    isClosed.current = false;
    return () => {
      isClosed.current = true;
      if (openSession.current) drop(openSession.current);
      openSession.current = null;
    };
  }, [drop]);

  useEffect(() => {
    healthApi<CareInfo>(`/profiles/${profile.id}/care`)
      .then((care) => {
        setChips(care.chips);
        setChipId(care.settings?.chip_id ?? care.chips[0]?.chip_id ?? '');
      })
      .catch((e) => setError(errorText(e)));
  }, [profile.id]);

  const isRunning = state !== null && state.phase !== 'done' && state.phase !== 'failed';

  useEffect(() => {
    if (!sessionId || !isRunning) return;
    let stale = false;
    let errors = 0;
    let timer = 0;
    const poll = async () => {
      try {
        const next = await healthApi<Measurement>(`/measure/${sessionId}`);
        errors = 0;
        if (!stale) setState(next);
      } catch (e) {
        if (++errors >= MAX_POLL_ERRORS && !stale) setState(failed(errorText(e)));
      }
      if (!stale) timer = window.setTimeout(poll, POLL_MS);
    };
    timer = window.setTimeout(poll, POLL_MS);
    return () => {
      stale = true;
      window.clearTimeout(timer);
    };
  }, [sessionId, isRunning]);

  const start = async () => {
    setBusy(true);
    setError('');
    if (openSession.current) drop(openSession.current);
    openSession.current = null;
    try {
      const { id } = await healthApi<{ id: string }>(`/profiles/${profile.id}/measure`, 'POST', {
        chip_id: chipId,
      });
      if (isClosed.current) return drop(id);
      openSession.current = id;
      setSessionId(id);
      setState({ ...failed(''), phase: 'connecting' });
    } catch (e) {
      setState(null);
      setError(errorText(e));
    }
    setBusy(false);
  };

  const save = async () => {
    setBusy(true);
    setError('');
    try {
      await healthApi(`/measure/${sessionId}/save`, 'POST');
      openSession.current = null;
      onSaved();
    } catch (e) {
      setError(errorText(e));
      setBusy(false);
    }
  };

  return (
    <Dialog title={`Đo cho ${profile.full_name}`} onClose={onClose}>
      <p className="mt-1 text-[0.8125rem] text-muted">
        Số đo từ cảm biến chỉ để tham khảo, không thay thế máy đo y tế hay bác sĩ.
      </p>

      <div className="mt-4 space-y-4">
        {!state && chips && chips.length > 0 && (
          <>
            <Field label="Máy đo">
              <select value={chipId} onChange={(e) => setChipId(e.target.value)} className="field">
                {chips.map((c) => (
                  <option key={c.chip_id} value={c.chip_id}>
                    {chipLabel(c)}
                  </option>
                ))}
              </select>
            </Field>
            <ol className="list-decimal space-y-1.5 pl-5 text-sm">
              <li>Ngồi nghỉ vài phút, tay ấm và khô.</li>
              <li>Đặt nhẹ đầu ngón tay lên cảm biến MAX30102, không ấn mạnh.</li>
              <li>Để cảm biến MLX90614 cách trán hoặc cổ tay 2-3 cm. Không có thì bỏ qua bước này.</li>
              <li>Bấm bắt đầu rồi giữ yên khoảng 30 giây.</li>
            </ol>
          </>
        )}
        {!chips && !error && <p className="text-sm text-muted">Đang tìm máy đo...</p>}
        {chips?.length === 0 && (
          <p className="text-sm text-muted">
            Nhà chưa có ESP32 nào. Hãy thêm thiết bị ở mục Phòng & Thiết bị trước.
          </p>
        )}

        <div aria-live="polite" className="space-y-4">
          {state && isRunning && (
            <>
              <p className="font-semibold">{PHASE_TEXT[state.phase as keyof typeof PHASE_TEXT]}</p>
              <div
                role="progressbar"
                aria-label="Tiến độ đo"
                aria-valuemin={0}
                aria-valuemax={100}
                aria-valuenow={state.progress}
                className="h-2.5 overflow-hidden rounded-full bg-sunken"
              >
                <div
                  className="h-full rounded-full bg-accent transition-[width] duration-700"
                  style={{ width: `${state.progress}%` }}
                />
              </div>
            </>
          )}
          {state?.phase === 'done' && (
            <>
              {state.simulated && (
                <p className="flex flex-wrap items-center gap-2 text-sm">
                  <Badge>Giả lập</Badge> Số mẫu để chạy thử, không phải số đo thật.
                </p>
              )}
              <ul className="divide-y divide-line">
                {state.values.map(({ kind, value }) => (
                  <li key={kind} className="flex items-center gap-3 py-2.5">
                    <Orb icon={kindInfo(kind).icon} />
                    <span className="flex-1 text-sm text-muted">{kindInfo(kind).label}</span>
                    <span>
                      <span className="text-2xl font-semibold tracking-tight">{formatNumber(value)}</span>{' '}
                      <span className="text-sm text-muted">{kindInfo(kind).unit}</span>
                    </span>
                  </li>
                ))}
              </ul>
            </>
          )}
        </div>

        {(error || state?.phase === 'failed') && (
          <p role="alert" className="rounded-2xl bg-danger-soft px-4 py-2.5 text-sm text-danger">
            {error || state?.error}
          </p>
        )}

        <div className="flex flex-wrap justify-end gap-2 pt-1">
          <Button onClick={onClose}>{isRunning ? 'Dừng đo' : state?.phase === 'done' ? 'Bỏ kết quả' : 'Đóng'}</Button>
          {state && !isRunning && (
            <Button variant={state.phase === 'done' ? 'secondary' : 'primary'} disabled={busy} onClick={start}>
              Đo lại
            </Button>
          )}
          {state?.phase === 'done' && (
            <Button variant="primary" autoFocus disabled={busy} onClick={save}>
              {busy ? 'Đang lưu...' : 'Lưu kết quả'}
            </Button>
          )}
          {!state && chips && chips.length > 0 && (
            <Button variant="primary" disabled={busy} onClick={start}>
              Bắt đầu đo
            </Button>
          )}
        </div>
      </div>
    </Dialog>
  );
}
