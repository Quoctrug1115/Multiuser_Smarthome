import { useCallback, useEffect, useState } from 'react';
import { API_BASE, getAuthHeaders } from '../utils/api';

export interface SosEvent {
  id: string;
  rooms: string;
  created_at: string;
  handled_at: string | null;
  handled_by: string | null;
  contacts: { profile_name: string; name: string | null; phone: string }[];
}

const POLL_MS = 15000;

/**
 * SOS cần hiện lên màn hình của người đang đăng nhập.
 * Ngoài WebSocket còn hỏi lại định kỳ, vì tín hiệu này không được phép lỡ.
 */
export function useSos(userId: string | null) {
  const [state, setState] = useState<{ userId: string | null; events: SosEvent[] }>({
    userId: null,
    events: [],
  });
  // Việc đã hiện trên màn hình này thì giữ lại tới khi bấm đóng, để thấy ai đang xử lý
  const [following, setFollowing] = useState<ReadonlySet<string>>(new Set());
  const [version, setVersion] = useState(0);
  const refresh = useCallback(() => setVersion((v) => v + 1), []);

  useEffect(() => {
    if (!userId) return;
    let stale = false;
    const load = () =>
      fetch(`${API_BASE}/sos`, { headers: getAuthHeaders() })
        .then((res) => (res.ok ? (res.json() as Promise<SosEvent[]>) : null))
        .then((events) => {
          if (stale || !events) return;
          setState({ userId, events });
          setFollowing((prev) => {
            const fresh = events.filter((e) => !e.handled_at && !prev.has(e.id));
            return fresh.length ? new Set([...prev, ...fresh.map((e) => e.id)]) : prev;
          });
        })
        .catch(() => {}); // mất mạng: giữ danh sách cũ, lần sau hỏi lại
    load();
    const timer = setInterval(load, POLL_MS);
    return () => {
      stale = true;
      clearInterval(timer);
    };
  }, [userId, version]);

  /** Trả về lỗi để hiện ra, hoặc chuỗi rỗng khi đã nhận xử lý. */
  const handle = async (id: string): Promise<string> => {
    try {
      const res = await fetch(`${API_BASE}/sos/${id}/handle`, {
        method: 'POST',
        headers: getAuthHeaders(),
      });
      refresh();
      // 409: người khác vừa nhận trước, màn hình sẽ hiện tên người đó
      return res.ok || res.status === 409 ? '' : 'Chưa gửi được, hãy bấm lại.';
    } catch {
      return 'Không kết nối được máy chủ, hãy bấm lại.';
    }
  };

  const close = (id: string) =>
    setFollowing((prev) => new Set([...prev].filter((x) => x !== id)));

  const visible =
    state.userId === userId ? state.events.filter((e) => !e.handled_at || following.has(e.id)) : [];
  return { visible, handle, close, refresh };
}
