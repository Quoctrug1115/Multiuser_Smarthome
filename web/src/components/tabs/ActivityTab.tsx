import { useCallback, useEffect, useRef, useState } from 'react';
import { Power, RefreshCw } from 'lucide-react';
import type { ActivityItem, Device } from '../../types/smarthome';
import { api, errorText } from '../../utils/api';
import { Badge, Button, EmptyState, Field, Orb, PageHeader, Panel } from '../ui';

const SOURCES = [
  { key: '', label: 'Tất cả' },
  { key: 'app', label: 'Bấm trên app' },
  { key: 'button', label: 'Công tắc tại chỗ' },
  { key: 'automation', label: 'Luật tự động' },
  { key: 'scene', label: 'Kịch bản một chạm' },
  { key: 'ai', label: 'Gợi ý AI' },
  { key: 'away', label: 'Vắng nhà' },
];

function describe(item: ActivityItem) {
  const person = item.person ?? 'Một thành viên';
  switch (item.source) {
    case 'button':
      return 'Nhấn công tắc tại chỗ';
    case 'automation':
      return `Luật "${item.rule ?? 'không rõ'}"${item.reason ? ` (${item.reason})` : ''}`;
    case 'scene':
      return `${person} chạy "${item.rule ?? 'kịch bản'}"`;
    case 'away':
      return 'Chế độ vắng nhà';
    case 'ai':
      return `${person} áp dụng gợi ý AI`;
    default:
      return `${person} bấm trên app`;
  }
}

const dayOf = (iso: string) =>
  new Date(iso).toLocaleDateString('vi-VN', { weekday: 'long', day: '2-digit', month: '2-digit', year: 'numeric' });

const clockOf = (iso: string) => new Date(iso).toLocaleTimeString('vi-VN', { hour12: false });

interface ActivityPage {
  items: ActivityItem[];
  next: string | null;
}

/** Ai, luật nào hay công tắc nào đã bật/tắt thiết bị, và lúc nào. */
export function ActivityTab({ devices }: { devices: Device[] }) {
  const [deviceId, setDeviceId] = useState('');
  const [source, setSource] = useState('');
  const [items, setItems] = useState<ActivityItem[] | null>(null);
  const [next, setNext] = useState<string | null>(null);
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  // Đổi bộ lọc khi trang cũ chưa tải xong thì bỏ kết quả cũ
  const request = useRef(0);

  const load = useCallback(
    async (cursor: string | null) => {
      const mine = ++request.current;
      setBusy(true);
      const query = new URLSearchParams();
      if (deviceId) query.set('device_id', deviceId);
      if (source) query.set('source', source);
      if (cursor) query.set('cursor', cursor);
      try {
        const page = await api<ActivityPage>(`/activity?${query}`);
        if (mine !== request.current) return;
        setItems((old) => (cursor && old ? [...old, ...page.items] : page.items));
        setNext(page.next);
        setError('');
      } catch (e) {
        if (mine === request.current) setError(errorText(e));
      }
      if (mine === request.current) setBusy(false);
    },
    [deviceId, source]
  );

  useEffect(() => {
    const timer = window.setTimeout(() => load(null), 0);
    return () => window.clearTimeout(timer);
  }, [load]);

  const days = new Map<string, ActivityItem[]>();
  for (const item of items ?? []) {
    const day = dayOf(item.created_at);
    days.set(day, [...(days.get(day) ?? []), item]);
  }
  const switchable = devices.filter((d) => !['sensor', 'dht22'].includes(d.device_type.toLowerCase()));

  return (
    <>
      <PageHeader title="Lịch sử hoạt động" hint="Ai, luật nào hay công tắc nào đã bật/tắt thiết bị trong nhà">
        <Button onClick={() => load(null)} disabled={busy}>
          <RefreshCw size={16} /> Tải lại
        </Button>
      </PageHeader>

      <Panel className="grid gap-4 p-5 sm:grid-cols-2">
        <Field label="Thiết bị">
          <select value={deviceId} onChange={(e) => setDeviceId(e.target.value)} className="field">
            <option value="">Tất cả thiết bị</option>
            {switchable.map((d) => (
              <option key={d.id} value={d.id}>
                {d.name}
              </option>
            ))}
          </select>
        </Field>
        <Field label="Bật/tắt bằng">
          <select value={source} onChange={(e) => setSource(e.target.value)} className="field">
            {SOURCES.map((s) => (
              <option key={s.key} value={s.key}>
                {s.label}
              </option>
            ))}
          </select>
        </Field>
      </Panel>

      {error && (
        <Panel role="alert" className="p-4 text-danger">
          {error}
        </Panel>
      )}
      {!items && !error && <p className="text-sm text-muted">Đang tải lịch sử...</p>}
      {items?.length === 0 && (
        <EmptyState>
          {deviceId || source ? 'Không có lần bật/tắt nào khớp bộ lọc.' : 'Chưa có lần bật/tắt nào được ghi lại.'}
        </EmptyState>
      )}

      {[...days].map(([day, list]) => (
        <Panel key={day} className="p-5">
          <h2 className="font-semibold first-letter:uppercase">{day}</h2>
          <ul className="mt-2 divide-y divide-line">
            {list.map((item) => (
              <li key={item.id} className="flex items-center gap-3 py-2.5 last:pb-0">
                <Orb icon={Power} on={item.is_on} />
                <div className="min-w-0 flex-1">
                  <div className="font-semibold">
                    {item.device}
                    {item.room && <span className="font-normal text-muted">, {item.room}</span>}
                  </div>
                  <div className="text-[0.8125rem] text-muted">
                    <time dateTime={item.created_at}>{clockOf(item.created_at)}</time>, {describe(item)}
                  </div>
                </div>
                <Badge tone={item.is_on ? 'live' : 'neutral'}>{item.is_on ? 'Bật' : 'Tắt'}</Badge>
              </li>
            ))}
          </ul>
        </Panel>
      ))}

      {next && (
        <div className="flex justify-center">
          <Button onClick={() => load(next)} disabled={busy}>
            {busy ? 'Đang tải...' : 'Xem thêm'}
          </Button>
        </div>
      )}
    </>
  );
}
