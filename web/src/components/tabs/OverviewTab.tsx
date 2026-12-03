import { useMemo } from 'react';
import type {
  ActiveTab,
  AiAlert,
  AutomationRule,
  Device,
  EnergyState,
  House,
  Room,
  SensorData,
} from '../../types/smarthome';

interface OverviewTabProps {
  houses: House[];
  rooms: Room[];
  devices: Device[];
  automations: AutomationRule[];
  aiAlerts: AiAlert[];
  energyData: EnergyState;
  sensorData: SensorData | null;
  systemLogs: string[];
  onClearLogs: () => void;
  onNavigateTab: (tab: ActiveTab) => void;
  onToggleDevice: (device: Device) => void;
  isDark?: boolean;
  cardBg: string;
}

export function OverviewTab({
  houses,
  rooms,
  devices,
  automations,
  aiAlerts,
  energyData,
  sensorData,
  systemLogs,
  onClearLogs,
  onNavigateTab,
  onToggleDevice,
  isDark = true,
  cardBg,
}: OverviewTabProps) {
  const hasLiveSensor = sensorData !== null && devices.length > 0;

  const activeDevices = useMemo(() => devices.filter((d) => d.is_on), [devices]);

  const estimatedLiveWatt = useMemo(() => {
    return activeDevices.reduce((sum, d) => {
      const t = (d.device_type || '').toLowerCase();
      if (t.includes('ac') || t.includes('air') || t.includes('heater')) return sum + 1200;
      if (t.includes('fan')) return sum + 45;
      if (t.includes('light')) return sum + 15;
      if (t.includes('sensor')) return sum + 2;
      return sum + 25;
    }, 0);
  }, [activeDevices]);

  const subCardClass = isDark
    ? 'bg-slate-900/60 border-slate-800'
    : 'bg-slate-50 border-slate-300';
  const titleText = isDark ? 'text-slate-100' : 'text-slate-950';
  const bodyText = isDark ? 'text-slate-300' : 'text-slate-800';
  const mutedText = isDark ? 'text-slate-400' : 'text-slate-600';

  return (
    <>
      {/* 4 KPI Cards */}
      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
        <div className={`p-5 rounded-2xl border ${cardBg}`}>
          <div className={`flex items-center justify-between text-[13px] font-bold mb-1.5 ${mutedText}`}>
            <span>Nhiệt độ phòng</span>
            <span
              className={`px-2.5 py-0.5 rounded text-xs font-bold ${
                isDark
                  ? 'bg-amber-500/15 text-amber-400'
                  : 'bg-amber-100 text-amber-900 border border-amber-300'
              }`}
            >
              {!hasLiveSensor || !sensorData
                ? 'Chưa kết nối'
                : sensorData.temperature > 31
                ? 'Nóng'
                : sensorData.temperature < 20
                ? 'Lạnh'
                : 'Ổn định'}
            </span>
          </div>
          <div className={`text-2xl font-bold ${isDark ? 'text-amber-400' : 'text-amber-700'}`}>
            {hasLiveSensor && sensorData ? `${sensorData.temperature.toFixed(1)}°C` : '--°C'}
          </div>
          <div className={`text-xs font-medium mt-1.5 ${mutedText}`}>
            {hasLiveSensor && sensorData
              ? 'Cảm biến DHT22 thời gian thực'
              : 'Chưa có dữ liệu cảm biến nhiệt độ'}
          </div>
        </div>

        <div className={`p-5 rounded-2xl border ${cardBg}`}>
          <div className={`flex items-center justify-between text-[13px] font-bold mb-1.5 ${mutedText}`}>
            <span>Độ ẩm không khí</span>
            <span
              className={`px-2.5 py-0.5 rounded text-xs font-bold ${
                isDark
                  ? 'bg-cyan-500/15 text-cyan-400'
                  : 'bg-sky-100 text-sky-900 border border-sky-300'
              }`}
            >
              {!hasLiveSensor || !sensorData
                ? 'Chưa kết nối'
                : sensorData.humidity > 80
                ? 'Ẩm cao'
                : 'Thoáng'}
            </span>
          </div>
          <div className={`text-2xl font-bold ${isDark ? 'text-cyan-400' : 'text-sky-700'}`}>
            {hasLiveSensor && sensorData ? `${sensorData.humidity.toFixed(0)}%` : '--%'}
          </div>
          <div className={`text-xs font-medium mt-1.5 ${mutedText}`}>Ngưỡng khuyến nghị: 50% – 70%</div>
        </div>

        <div className={`p-5 rounded-2xl border ${cardBg}`}>
          <div className={`flex items-center justify-between text-[13px] font-bold mb-1.5 ${mutedText}`}>
            <span>Ánh sáng / PIR</span>
            <span
              className={`px-2.5 py-0.5 rounded text-xs font-bold ${
                hasLiveSensor && sensorData?.motion
                  ? isDark
                    ? 'bg-emerald-500/20 text-emerald-400'
                    : 'bg-emerald-100 text-emerald-900 border border-emerald-300'
                  : isDark
                  ? 'bg-slate-800 text-slate-300'
                  : 'bg-slate-200 text-slate-800'
              }`}
            >
              {!hasLiveSensor || !sensorData
                ? 'Chưa kết nối'
                : sensorData.motion
                ? 'Phát hiện người'
                : 'Yên tĩnh'}
            </span>
          </div>
          <div className={`text-2xl font-bold ${isDark ? 'text-emerald-400' : 'text-emerald-700'}`}>
            {hasLiveSensor && sensorData ? `${sensorData.lux} Lux` : '-- Lux'}
          </div>
          <div className={`text-xs font-medium mt-1.5 ${mutedText}`}>
            Cảm biến quang trở LDR & chuyển động
          </div>
        </div>

        <div className={`p-5 rounded-2xl border ${cardBg}`}>
          <div className={`flex items-center justify-between text-[13px] font-bold mb-1.5 ${mutedText}`}>
            <span>Thiết bị & Công suất</span>
            <span
              className={`px-2.5 py-0.5 rounded text-xs font-mono font-bold ${
                isDark
                  ? 'bg-sky-500/15 text-sky-400'
                  : 'bg-blue-100 text-blue-900 border border-blue-300'
              }`}
            >
              ~{estimatedLiveWatt}W
            </span>
          </div>
          <div className={`text-2xl font-bold ${isDark ? 'text-sky-400' : 'text-blue-700'}`}>
            {activeDevices.length} / {devices.length} Bật
          </div>
          <div className={`text-xs font-medium mt-1.5 ${mutedText}`}>
            Điện năng tích lũy: {energyData.total_kwh.toFixed(3)} kWh
          </div>
        </div>
      </div>

      {/* Row 2: Quick Device Control + Houses & Rooms */}
      <div className="grid grid-cols-1 lg:grid-cols-3 gap-4">
        <div className={`lg:col-span-2 p-5 rounded-2xl border ${cardBg}`}>
          <div className="flex items-center justify-between mb-4">
            <div>
              <h2 className={`font-bold text-[15px] ${titleText}`}>Điều khiển nhanh Thiết bị IoT</h2>
              <p className={`text-xs font-medium mt-0.5 ${mutedText}`}>
                Bật/tắt trực tiếp thiết bị và theo dõi chỉ số cảm biến thời gian thực qua MQTT
              </p>
            </div>
            <button
              onClick={() => onNavigateTab('devices')}
              className={`text-[13px] hover:underline font-bold ${isDark ? 'text-cyan-400' : 'text-sky-700'}`}
            >
              Xem tất cả ({devices.length}) →
            </button>
          </div>

          {devices.length === 0 ? (
            <div className={`p-8 rounded-xl border border-dashed text-center text-[13px] font-medium ${subCardClass} ${mutedText}`}>
              Chưa có thiết bị IoT nào được kết nối.
            </div>
          ) : (
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
              {devices.slice(0, 6).map((dev) => (
                <div
                  key={dev.id}
                  className={`p-3.5 rounded-xl border flex items-center justify-between gap-3 ${subCardClass}`}
                >
                  <div className="min-w-0">
                    <div className={`font-bold text-sm truncate ${titleText}`}>{dev.name}</div>
                    <div className={`text-xs font-medium truncate mt-0.5 ${mutedText}`}>
                      {dev.room_name || 'Chưa phân phòng'} • {dev.mqtt_topic}
                    </div>

                    {dev.device_type === 'sensor' && (
                      <div className="mt-2 flex flex-wrap items-center gap-1.5 text-xs font-mono font-bold">
                        {hasLiveSensor && sensorData ? (
                          <>
                            <span
                              className={`px-2 py-0.5 rounded ${
                                isDark
                                  ? 'bg-amber-500/15 text-amber-300'
                                  : 'bg-amber-100 text-amber-900 border border-amber-300'
                              }`}
                            >
                              {sensorData.temperature.toFixed(1)}°C
                            </span>
                            <span
                              className={`px-2 py-0.5 rounded ${
                                isDark
                                  ? 'bg-cyan-500/15 text-cyan-300'
                                  : 'bg-sky-100 text-sky-900 border border-sky-300'
                              }`}
                            >
                              {sensorData.humidity.toFixed(0)}%
                            </span>
                            <span
                              className={`px-2 py-0.5 rounded ${
                                isDark
                                  ? 'bg-emerald-500/15 text-emerald-300'
                                  : 'bg-emerald-100 text-emerald-900 border border-emerald-300'
                              }`}
                            >
                              {sensorData.lux} Lux
                            </span>
                          </>
                        ) : (
                          <span
                            className={`px-2 py-0.5 rounded ${
                              isDark
                                ? 'bg-slate-800 text-slate-300'
                                : 'bg-slate-200 text-slate-800'
                            }`}
                          >
                            Đang chờ gói tin MQTT...
                          </span>
                        )}
                      </div>
                    )}
                  </div>

                  <button
                    onClick={() => onToggleDevice(dev)}
                    className={`px-3.5 py-2 rounded-lg text-xs font-bold transition shrink-0 ${
                      dev.is_on
                        ? 'bg-emerald-600 text-white hover:bg-emerald-500'
                        : isDark
                        ? 'bg-slate-800 text-slate-200 hover:bg-slate-700'
                        : 'bg-slate-200 text-slate-900 hover:bg-slate-300 border border-slate-300'
                    }`}
                  >
                    {dev.is_on ? 'ĐANG BẬT' : 'TẮT'}
                  </button>
                </div>
              ))}
            </div>
          )}
        </div>

        <div className={`p-5 rounded-2xl border ${cardBg}`}>
          <div className="flex items-center justify-between mb-4">
            <h2 className={`font-bold text-[15px] ${titleText}`}>Không gian Nhà & Phòng</h2>
            <span className={`text-xs font-mono font-bold ${mutedText}`}>
              {houses.length}N • {rooms.length}P
            </span>
          </div>

          {rooms.length === 0 ? (
            <div className={`p-8 text-center text-[13px] font-medium ${mutedText}`}>Chưa có phòng nào.</div>
          ) : (
            <div className="space-y-2.5">
              {rooms.slice(0, 5).map((r) => (
                <div
                  key={r.id}
                  onClick={() => onNavigateTab('devices')}
                  className={`p-3 rounded-xl border hover:border-sky-500 transition flex items-center justify-between text-xs cursor-pointer ${subCardClass}`}
                >
                  <div>
                    <div className={`font-bold text-sm ${titleText}`}>{r.name}</div>
                    <div className={`text-xs font-medium mt-0.5 ${mutedText}`}>
                      {r.house_name || 'Nhà chính'} • Tầng {r.floor}
                    </div>
                  </div>
                  <span className={`text-xs font-mono font-bold ${isDark ? 'text-cyan-400' : 'text-sky-700'}`}>
                    {devices.filter((d) => d.room_id === r.id).length} TB →
                  </span>
                </div>
              ))}
            </div>
          )}
        </div>
      </div>

      {/* Row 3: Automations + AI Alerts */}
      <div className="grid grid-cols-1 lg:grid-cols-2 gap-4">
        <div className={`p-5 rounded-2xl border ${cardBg}`}>
          <div className="flex items-center justify-between mb-3">
            <h2 className={`font-bold text-[15px] ${titleText}`}>
              Kịch bản Tự động hóa ({automations.length})
            </h2>
            <button
              onClick={() => onNavigateTab('automations')}
              className={`text-[13px] hover:underline font-bold ${isDark ? 'text-cyan-400' : 'text-sky-700'}`}
            >
              Chi tiết →
            </button>
          </div>

          {automations.length === 0 ? (
            <div className={`text-[13px] font-medium py-4 ${mutedText}`}>
              Chưa thiết lập kịch bản tự động hóa nào.
            </div>
          ) : (
            <div className="space-y-2.5">
              {automations.slice(0, 3).map((a) => (
                <div
                  key={a.id}
                  className={`p-3 rounded-xl border flex items-center justify-between gap-3 text-xs ${subCardClass}`}
                >
                  <div>
                    <div className={`font-bold text-sm ${titleText}`}>{a.name}</div>
                    <div className={`text-xs font-medium mt-0.5 ${mutedText}`}>
                      IF {a.condition_text} → {a.action_text}
                    </div>
                  </div>
                  <span
                    className={`px-2.5 py-1 rounded text-xs font-bold shrink-0 ${
                      a.is_active
                        ? isDark
                          ? 'bg-emerald-500/20 text-emerald-400'
                          : 'bg-emerald-100 text-emerald-900 border border-emerald-300'
                        : isDark
                        ? 'bg-slate-800 text-slate-300'
                        : 'bg-slate-200 text-slate-800'
                    }`}
                  >
                    {a.is_active ? 'BẬT' : 'TẮT'}
                  </span>
                </div>
              ))}
            </div>
          )}
        </div>

        <div className={`p-5 rounded-2xl border ${cardBg}`}>
          <div className="flex items-center justify-between mb-3">
            <h2 className={`font-bold text-[15px] ${titleText}`}>
              Cảnh báo An ninh & AI ({aiAlerts.length})
            </h2>
            <button
              onClick={() => onNavigateTab('ai')}
              className={`text-[13px] hover:underline font-bold ${isDark ? 'text-cyan-400' : 'text-sky-700'}`}
            >
              Trung tâm AI →
            </button>
          </div>

          {aiAlerts.length === 0 ? (
            <div className={`text-[13px] font-bold py-4 ${isDark ? 'text-emerald-400' : 'text-emerald-800'}`}>
              ✓ Hệ thống vận hành ổn định, không có bất thường.
            </div>
          ) : (
            <div className="space-y-2.5">
              {aiAlerts.slice(0, 3).map((al) => (
                <div
                  key={al.id}
                  className={`p-3 rounded-xl border text-xs ${
                    isDark
                      ? 'bg-rose-500/10 border-rose-500/30'
                      : 'bg-rose-50 border-rose-300'
                  }`}
                >
                  <div className={`font-bold text-sm ${isDark ? 'text-rose-400' : 'text-rose-800'}`}>
                    {al.title || al.alert_type}
                  </div>
                  <div className={`mt-0.5 font-medium ${bodyText}`}>{al.message}</div>
                </div>
              ))}
            </div>
          )}
        </div>
      </div>

      {/* Row 4: System Logs */}
      <div className={`p-5 rounded-2xl border ${cardBg}`}>
        <div className="flex items-center justify-between mb-3">
          <h2 className={`font-bold text-[15px] ${titleText}`}>Nhật ký hoạt động hệ thống</h2>
          <button
            onClick={onClearLogs}
            className={`text-xs font-bold ${isDark ? 'text-slate-400 hover:text-slate-200' : 'text-slate-700 hover:text-slate-950'}`}
          >
            Xóa nhật ký
          </button>
        </div>
        <div className={`space-y-1 font-mono text-xs max-h-32 overflow-y-auto ${bodyText}`}>
          {systemLogs.length === 0 ? (
            <div>Không có nhật ký.</div>
          ) : (
            systemLogs.map((log, i) => <div key={i}>{log}</div>)
          )}
        </div>
      </div>
    </>
  );
}
