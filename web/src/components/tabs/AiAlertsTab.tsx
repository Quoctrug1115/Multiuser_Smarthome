import { useEffect, useState } from 'react';
import { Check, Plus, ScanSearch, TriangleAlert } from 'lucide-react';
import type { AiAlert } from '../../types/smarthome';
import { API_BASE, getAuthHeaders } from '../../utils/api';
import { Button, EmptyState, PageHeader, Panel, SectionHeader } from '../ui';

interface AiSuggestionItem {
  id: string;
  title: string;
  description: string;
  suggestion_type?: string;
  confidence?: number;
  device_name?: string;
  condition_text?: string;
  action_text?: string;
}

interface AiAlertsTabProps {
  aiAlerts: AiAlert[];
  isOwnerOrAdmin: boolean;
  appendLog: (msg: string) => void;
  onRefresh: () => Promise<void>;
}

export function AiAlertsTab({
  aiAlerts,
  isOwnerOrAdmin,
  appendLog,
  onRefresh,
}: AiAlertsTabProps) {
  const [suggestions, setSuggestions] = useState<AiSuggestionItem[]>([]);
  const [isScanning, setIsScanning] = useState(false);
  const [applyingId, setApplyingId] = useState<string | null>(null);

  const loadSuggestions = async () => {
    try {
      const res = await fetch(`${API_BASE}/ai/suggestions`, {
        headers: getAuthHeaders(),
      });
      if (!res.ok) return;
      const data = await res.json();
      const list = Array.isArray(data) ? data : data?.data || [];
      setSuggestions(list);
    } catch {
      // Giữ danh sách hiện tại nếu endpoint chưa khả dụng
    }
  };

  useEffect(() => {
    loadSuggestions();
  }, []);

  const handleScanSuggestions = async () => {
    setIsScanning(true);
    try {
      const res = await fetch(`${API_BASE}/ai/suggestions/analyze`, {
        method: 'POST',
        headers: getAuthHeaders(),
      });
      if (res.ok) {
        await loadSuggestions();
        appendLog('Đã quét gợi ý tự động hóa AI.');
      }
    } finally {
      setIsScanning(false);
    }
  };

  const handleApplySuggestion = async (item: AiSuggestionItem) => {
    setApplyingId(item.id);
    try {
      const applyRes = await fetch(
        `${API_BASE}/ai/suggestions/${item.id}/apply`,
        {
          method: 'POST',
          headers: getAuthHeaders(),
        }
      );

      if (!applyRes.ok && item.condition_text && item.action_text) {
        await fetch(`${API_BASE}/automations`, {
          method: 'POST',
          headers: getAuthHeaders(),
          body: JSON.stringify({
            name: item.title,
            condition_text: item.condition_text,
            action_text: item.action_text,
          }),
        });
      }

      setSuggestions((prev) => prev.filter((s) => s.id !== item.id));
      appendLog(`Đã áp dụng gợi ý AI: "${item.title}".`);
      await onRefresh();
    } finally {
      setApplyingId(null);
    }
  };

  const handleSimulateAnomaly = async () => {
    const res = await fetch(`${API_BASE}/ai/simulate-anomaly`, {
      method: 'POST',
      headers: getAuthHeaders(),
      body: JSON.stringify({ temperature: 65.0, sensor_id: 'ESP32-DHT22-01' }),
    });
    if (res.ok) {
      appendLog('Đã kích hoạt mô phỏng cảnh báo quá nhiệt AI.');
      onRefresh();
    }
  };

  return (
    <>
      <PageHeader
        title="Trung tâm Giám sát An ninh & Bất thường AI"
        hint="Phân tích Z-Score cảm biến thời gian thực và gợi ý kịch bản tự động"
      >
        {isOwnerOrAdmin && (
          <>
            <Button variant="primary" onClick={handleScanSuggestions} disabled={isScanning}>
              <ScanSearch size={16} /> {isScanning ? 'Đang quét...' : 'Quét gợi ý AI'}
            </Button>
            <Button onClick={handleSimulateAnomaly}>Mô phỏng bất thường</Button>
          </>
        )}
      </PageHeader>

      {/* Danh sách cảnh báo Z-Score */}
      {aiAlerts.length === 0 ? (
        <Panel className="flex items-center gap-3 p-5 font-semibold text-accent">
          <Check size={20} className="shrink-0" aria-hidden="true" />
          Không phát hiện sự cố hay bất thường nào trong ngôi nhà của bạn.
        </Panel>
      ) : (
        <ul className="divide-y divide-line overflow-hidden glass border-danger!">
          {aiAlerts.map((al) => (
            <li key={al.id} className="flex flex-wrap items-start gap-x-4 gap-y-1 p-4 sm:px-5">
              <TriangleAlert size={20} className="mt-0.5 shrink-0 text-danger" aria-hidden="true" />
              <div className="min-w-0 flex-1 basis-56">
                <div className="font-semibold text-danger">{al.title || al.alert_type}</div>
                <div>{al.message}</div>
              </div>
              <div className="text-[0.8125rem] text-muted">{al.created_at}</div>
            </li>
          ))}
        </ul>
      )}

      {/* Khối gợi ý AI */}
      <section>
        <SectionHeader className="mb-3" title={`Gợi ý kịch bản từ AI (${suggestions.length})`} />

        {suggestions.length === 0 ? (
          <EmptyState>
            Chưa có gợi ý AI mới. Bấm &ldquo;Quét gợi ý AI&rdquo; để phân tích dữ liệu cảm biến và
            thói quen sử dụng.
          </EmptyState>
        ) : (
          <div className="grid grid-cols-1 gap-3 md:grid-cols-2">
            {suggestions.map((sug) => (
              <Panel key={sug.id} className="flex flex-col justify-between gap-4 p-5">
                <div>
                  <h3 className="font-semibold">{sug.title}</h3>
                  {sug.description && <p className="mt-1 text-muted">{sug.description}</p>}
                  {(sug.condition_text || sug.action_text) && (
                    <p className="mt-2 text-[0.8125rem] font-medium">
                      IF {sug.condition_text || '...'} → THEN {sug.action_text || '...'}
                    </p>
                  )}
                </div>
                <Button
                  className="self-start"
                  disabled={applyingId === sug.id}
                  onClick={() => handleApplySuggestion(sug)}
                >
                  <Plus size={16} /> {applyingId === sug.id ? 'Đang thêm...' : 'Thêm kịch bản'}
                </Button>
              </Panel>
            ))}
          </div>
        )}
      </section>
    </>
  );
}
