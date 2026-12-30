export const API_BASE = import.meta.env.VITE_API_URL || 'http://127.0.0.1:3000/api/v1';

export const WS_URL =
  import.meta.env.VITE_WS_URL ||
  API_BASE.replace(/^http/, 'ws').replace(/\/api\/v1\/?$/, '/ws');

export function getAuthHeaders(): HeadersInit {
  const token = localStorage.getItem('token') || '';
  return {
    'Content-Type': 'application/json',
    Authorization: `Bearer ${token}`,
    'ngrok-skip-browser-warning': 'true',
  };
}

async function send(path: string, method: string, body?: unknown): Promise<Response> {
  let res: Response;
  try {
    res = await fetch(`${API_BASE}${path}`, {
      method,
      headers: getAuthHeaders(),
      body: body === undefined ? undefined : JSON.stringify(body),
    });
  } catch {
    throw new Error('Không kết nối được máy chủ. Hãy kiểm tra mạng rồi thử lại.');
  }
  if (!res.ok) {
    const data = await res.json().catch(() => null);
    throw new Error(data?.error || 'Không thực hiện được, vui lòng thử lại.');
  }
  return res;
}

/** Gọi API; lỗi thì ném ra câu báo dành cho người dùng. */
export async function api<T>(path: string, method = 'GET', body?: unknown): Promise<T> {
  const res = await send(path, method, body);
  return res.status === 204 ? (undefined as T) : res.json();
}

/** Tải một file cần đăng nhập mới xem được, ví dụ ảnh giấy khám. */
export const apiBlob = async (path: string): Promise<Blob> => (await send(path, 'GET')).blob();

export const errorText = (e: unknown) => (e instanceof Error ? e.message : String(e));
