import { useCallback, useEffect, useState } from 'react';
import type { Scene } from '../types/smarthome';
import { api, errorText } from '../utils/api';
import { describeRun } from '../utils/scenes';

/** Kịch bản một chạm của nhà. Khách không dùng được nên không tải. */
export function useScenes(enabled: boolean) {
  const [scenes, setScenes] = useState<Scene[]>([]);
  const [runningId, setRunningId] = useState<string | null>(null);
  const [message, setMessage] = useState('');

  const reload = useCallback(async () => {
    if (!enabled) return;
    try {
      setScenes(await api<Scene[]>('/scenes'));
    } catch (e) {
      setMessage(errorText(e));
    }
  }, [enabled]);

  useEffect(() => {
    let active = true;
    if (enabled) {
      api<Scene[]>('/scenes')
        .then((list) => active && setScenes(list))
        .catch((e) => active && setMessage(errorText(e)));
    }
    return () => {
      active = false;
    };
  }, [enabled]);

  const run = async (scene: Scene) => {
    setRunningId(scene.id);
    setMessage('');
    try {
      const result = await api<{ sent: number; missed: string[] }>(`/scenes/${scene.id}/run`, 'POST');
      setMessage(describeRun(scene.name, result));
    } catch (e) {
      setMessage(errorText(e));
    } finally {
      setRunningId(null);
    }
  };

  return { scenes: enabled ? scenes : [], reload, run, runningId, message };
}
