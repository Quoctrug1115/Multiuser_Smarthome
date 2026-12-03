import { useEffect, useState } from 'react';

interface TopHeaderProps {
  housesCount: number;
  roomsCount: number;
  devicesCount: number;
  wsConnected: boolean;
  userRole: string;
  isDark: boolean;
  onToggleTheme: () => void;
  sidebarBg: string;
}

export function TopHeader({
  housesCount,
  roomsCount,
  devicesCount,
  // wsConnected,
  userRole,
  isDark,
  onToggleTheme,
  sidebarBg,
}: TopHeaderProps) {
  const [clockText, setClockText] = useState('');

  useEffect(() => {
    const updateClock = () => {
      const now = new Date();
      const timePart = now.toLocaleTimeString('vi-VN', { hour12: false });
      const datePart = now.toLocaleDateString('vi-VN');
      setClockText(`${timePart}  ${datePart}`);
    };
    updateClock();
    const timer = setInterval(updateClock, 1000);
    return () => clearInterval(timer);
  }, []);

  return (
    <header
      className={`px-6 py-3 border-b flex flex-wrap items-center justify-between gap-3 ${sidebarBg}`}
    >
      <div
        className={`px-3.5 py-1.5 rounded-xl border text-[13px] font-semibold ${
          isDark
            ? 'bg-slate-900/70 border-slate-800 text-slate-300'
            : 'bg-slate-100 border-slate-300 text-slate-800'
        }`}
      >
        🗄️ : <strong className={isDark ? 'text-white' : 'text-slate-950'}>{housesCount}</strong> nhà •{' '}
        <strong className={isDark ? 'text-white' : 'text-slate-950'}>{roomsCount}</strong> phòng •{' '}
        <strong className={isDark ? 'text-white' : 'text-slate-950'}>{devicesCount}</strong> thiết bị
      </div>

      <div className="flex flex-wrap items-center gap-2 text-xs">
        {/* <span
          className={`px-3 py-1.5 rounded-full border font-bold ${
            wsConnected
              ? isDark
                ? 'bg-emerald-500/10 border-emerald-500/30 text-emerald-400'
                : 'bg-emerald-50 border-emerald-300 text-emerald-800'
              : isDark
              ? 'bg-amber-500/10 border-amber-500/30 text-amber-400'
              : 'bg-amber-50 border-amber-300 text-amber-800'
          }`}
        > */}
          {/* • WebSocket: {wsConnected ? 'Connected' : 'Reconnecting'} */}
        {/* </span>

        <span
          className={`px-3 py-1.5 rounded-full border font-bold ${
            isDark
              ? 'bg-sky-500/10 border-sky-500/30 text-sky-400'
              : 'bg-sky-50 border-sky-300 text-sky-800'
          }`}
        > */}
          {/* • MQTT Broker: Online */}
        {/* </span> */}

        <span
          className={`px-3 py-1.5 rounded-full border font-semibold ${
            isDark
              ? 'bg-amber-500/10 border-amber-500/30 text-slate-300'
              : 'bg-amber-50 border-amber-300 text-slate-800'
          }`}
        >
          Vai trò: <strong className={isDark ? 'text-amber-400' : 'text-amber-800'}>{userRole}</strong>
        </span>

        <button
          onClick={onToggleTheme}
          className={`w-8 h-8 rounded-full border flex items-center justify-center transition ${
            isDark
              ? 'bg-slate-800/80 border-slate-700 text-amber-300 hover:bg-slate-700'
              : 'bg-slate-100 border-slate-300 text-amber-600 hover:bg-slate-200'
          }`}
          title="Đổi giao diện Sáng / Tối"
        >
          {isDark ? '🌙' : '☀️'}
        </button>

        <span
          className={`px-3 py-1.5 rounded-full border font-mono font-bold ${
            isDark
              ? 'bg-slate-900/80 border-slate-800 text-slate-200'
              : 'bg-slate-100 border-slate-300 text-slate-900'
          }`}
        >
          {clockText}
        </span>
      </div>
    </header>
  );
}
