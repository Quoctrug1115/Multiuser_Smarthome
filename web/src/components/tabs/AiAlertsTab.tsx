import { useEffect, useState } from 'react';
import type { AiAlert } from '../../types/smarthome';
import { API_BASE, getAuthHeaders } from '../../utils/api';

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
  isDark?: boolean;
  cardBg: string;
  appendLog: (msg: string) => void;
  onRefresh: () => Promise<void>;
}

export function AiAlertsTab({
  aiAlerts,
  isOwnerOrAdmin,
  isDark = true,
  cardBg,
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
    <div className="space-y-6">
      <div className="flex items-center justify-between gap-3">
        <div>
          <h1
            className={`text-xl font-bold ${
              isDark ? 'text-slate-100' : 'text-slate-950'
            }`}
          >
            Trung tâm Giám sát An ninh & Bất thường AI
          </h1>
          <p
            className={`text-[13px] font-medium mt-0.5 ${
              isDark ? 'text-slate-300' : 'text-slate-700'
            }`}
          >
            Phân tích Z-Score cảm biến thời gian thực và gợi ý kịch bản tự động
          </p>
        </div>
        <div className="flex items-center gap-2">
          {isOwnerOrAdmin && (
            <>
              <button
                type="button"
                onClick={handleScanSuggestions}
                disabled={isScanning}
                className="px-4 py-2.5 rounded-xl bg-cyan-500 hover:bg-cyan-400 text-slate-950 font-bold text-[13px] disabled:opacity-50"
              >
                {isScanning ? 'Đang quét...' : 'Quét gợi ý AI'}
              </button>
              <button
                type="button"
                onClick={handleSimulateAnomaly}
                className="px-4 py-2.5 rounded-xl bg-rose-600 hover:bg-rose-500 text-white font-bold text-[13px]"
              >
                Mô phỏng bất thường
              </button>
            </>
          )}
        </div>
      </div>

      {/* Khối gợi ý AI */}
      <div className={`p-5 rounded-2xl border space-y-3 ${cardBg}`}>
        <div className="flex items-center justify-between">
          <h2
            className={`text-sm font-bold uppercase tracking-wide ${
              isDark ? 'text-cyan-400' : 'text-sky-700'
            }`}
          >
            Gợi ý kịch bản từ AI ({suggestions.length})
          </h2>
        </div>

        {suggestions.length === 0 ? (
          <div
            className={`p-6 rounded-xl border text-center text-xs ${
              isDark
                ? 'border-slate-800 text-slate-400'
                : 'border-slate-200 text-slate-600'
            }`}
          >
            Chưa có gợi ý AI mới. Bấm &ldquo;Quét gợi ý AI&rdquo; để phân tích
            dữ liệu cảm biến và thói quen sử dụng.
          </div>
        ) : (
          <div className="grid grid-cols-1 md:grid-cols-2 gap-3">
            {suggestions.map((sug) => (
              <div
                key={sug.id}
                className={`p-4 rounded-xl border flex flex-col justify-between gap-3 ${
                  isDark
                    ? 'bg-slate-900/60 border-slate-800'
                    : 'bg-slate-50 border-slate-200'
                }`}
              >
                <div>
                  <div className="font-bold text-sm">{sug.title}</div>
                  {sug.description && (
                    <p
                      className={`text-xs mt-1 ${
                        isDark ? 'text-slate-300' : 'text-slate-600'
                      }`}
                    >
                      {sug.description}
                    </p>
                  )}
                  {(sug.condition_text || sug.action_text) && (
                    <div className="text-[11px] font-mono mt-2 text-amber-500">
                      IF {sug.condition_text || '...'} → THEN{' '}
                      {sug.action_text || '...'}
                    </div>
                  )}
                </div>
                <div className="flex justify-end gap-2">
                  <button
                    type="button"
                    disabled={applyingId === sug.id}
                    onClick={() => handleApplySuggestion(sug)}
                    className="px-3 py-1.5 rounded-lg bg-emerald-600 hover:bg-emerald-500 text-white text-xs font-bold disabled:opacity-50"
                  >
                    {applyingId === sug.id
                      ? 'Đang thêm...'
                      : 'Thêm kịch bản'}
                  </button>
                </div>
              </div>
            ))}
          </div>
        )}
      </div>

      {/* Danh sách cảnh báo Z-Score */}
      {aiAlerts.length === 0 ? (
        <div
          className={`p-10 rounded-2xl border text-center text-[13px] font-bold ${
            isDark ? 'text-emerald-400' : 'text-emerald-800'
          } ${cardBg}`}
        >
          ✓ Không phát hiện sự cố hay bất thường nào trong ngôi nhà của bạn.
        </div>
      ) : (
        <div className="space-y-3">
          {aiAlerts.map((al) => (
            <div
              key={al.id}
              className={`p-4 rounded-2xl border flex items-center justify-between gap-4 ${
                isDark
                  ? 'bg-rose-500/10 border-rose-500/30'
                  : 'bg-rose-50 border-rose-300'
              }`}
            >
              <div>
                <div
                  className={`text-[13px] font-bold ${
                    isDark ? 'text-rose-400' : 'text-rose-800'
                  }`}
                >
                  {al.title || al.alert_type}
                </div>
                <div
                  className={`text-sm font-medium mt-0.5 ${
                    isDark ? 'text-slate-200' : 'text-slate-900'
                  }`}
                >
                  {al.message}
                </div>
              </div>
              <div
                className={`text-xs font-mono font-semibold shrink-0 ${
                  isDark ? 'text-slate-300' : 'text-slate-700'
                }`}
              >
                {al.created_at}
              </div>
            </div>
          ))}
        </div>
      )}
    </div>
  );
}