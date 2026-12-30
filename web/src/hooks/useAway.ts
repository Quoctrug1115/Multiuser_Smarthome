import { useCallback, useEffect, useState } from 'react';
import type { AwayState } from '../types/smarthome';
import { api, errorText } from '../utils/api';
import { describeRun } from '../utils/scenes';

const REFRESH_MS = 30_000;

/** Chế độ vắng nhà. `version` tăng lên khi có người vừa bật, tắt hoặc đổi cài đặt. */
export function useAway(version: number) {
  const [away, setAway] = useState<AwayState | null>(null);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState('');
  const [error, setError] = useState('');

  const load = useCallback(async () => {
    try {
      setAway(await api<AwayState>('/away'));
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
  }, [load, version]);

  const toggle = async (isOn: boolean) => {
    setBusy(true);
    setMessage('');
    try {
      const next = await api<AwayState>('/away', 'PUT', { is_on: isOn });
      setAway(next);
      setError('');
      if (next.scene_run) setMessage(describeRun(next.scene_run.name, next.scene_run));
    } catch (e) {
      setError(errorText(e));
    } finally {
      setBusy(false);
    }
  };

  // Kết quả chạy kịch bản chỉ còn đúng khi chế độ đang bật
  return { away, setAway, toggle, busy, message: away?.is_on ? message : '', error };
}
