import { useEffect, useState } from 'react';
import type { HealthAlert, HealthProfile } from '../types/health';
import { errorText, healthApi } from '../utils/health';

interface HealthData {
  userId: string | null;
  profiles: HealthProfile[] | null;
  alerts: HealthAlert[];
  error: string;
}

const EMPTY: HealthData = { userId: null, profiles: null, alerts: [], error: '' };

/**
 * Hồ sơ và cảnh báo sức khỏe mà người đang đăng nhập được xem.
 * Tải lại mỗi khi `version` tăng: sau khi lưu, hoặc khi WebSocket báo có thay đổi.
 */
export function useHealthData(userId: string | null, version: number) {
  const [data, setData] = useState<HealthData>(EMPTY);

  useEffect(() => {
    if (!userId) return;
    let stale = false;
    Promise.all([healthApi<HealthProfile[]>('/profiles'), healthApi<HealthAlert[]>('/alerts')])
      .then(([profiles, alerts]) => !stale && setData({ userId, profiles, alerts, error: '' }))
      .catch(
        (e) =>
          !stale &&
          setData((prev) => ({
            ...(prev.userId === userId ? prev : EMPTY),
            userId,
            error: errorText(e),
          }))
      );
    return () => {
      stale = true;
    };
  }, [userId, version]);

  // Vừa đổi tài khoản thì không để lộ số liệu của người trước
  return data.userId === userId ? data : EMPTY;
}
