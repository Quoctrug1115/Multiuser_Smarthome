import type { ActiveTab, UserProfile } from '../../types/smarthome';

interface SidebarProps {
  currentUser: UserProfile;
  isOwnerOrAdmin: boolean;
  activeTab: ActiveTab;
  onSelectTab: (tab: ActiveTab) => void;
  onLogout: () => void;
  roomsCount: number;
  devicesCount: number;
  automationsCount: number;
  aiAlertsCount: number;
  usersCount: number;
  isDark?: boolean;
  sidebarBg: string;
}

export function Sidebar({
  currentUser,
  isOwnerOrAdmin,
  activeTab,
  onSelectTab,
  onLogout,
  roomsCount,
  devicesCount,
  automationsCount,
  aiAlertsCount,
  usersCount,
  isDark = true,
  sidebarBg,
}: SidebarProps) {
  const navBtnClass = (tab: ActiveTab) =>
    `w-full flex items-center justify-between px-3.5 py-2.5 rounded-xl transition ${
      activeTab === tab
        ? isDark
          ? 'bg-cyan-500/15 text-cyan-300 border border-cyan-500/35 font-bold'
          : 'bg-sky-100 text-sky-900 border border-sky-300 font-bold'
        : isDark
        ? 'text-slate-300 hover:bg-slate-800/60 hover:text-white font-medium'
        : 'text-slate-800 hover:bg-slate-100 hover:text-slate-950 font-semibold'
    }`;

  return (
    <aside className={`w-64 shrink-0 border-r flex flex-col justify-between p-4 ${sidebarBg}`}>
      <div>
        <div className="flex items-center gap-3 px-2 py-2 mb-6">
          <div
            className={`w-10 h-10 rounded-xl border flex items-center justify-center text-lg ${
              isDark ? 'bg-cyan-500/15 border-cyan-500/30' : 'bg-sky-100 border-sky-300'
            }`}
          >
          </div>
          <div className="min-w-0">
            <div className={`font-bold text-base truncate ${isDark ? 'text-cyan-400' : 'text-sky-800'}`}>
              SmartHome IoT
            </div>
            <div className={`text-xs font-semibold truncate ${isDark ? 'text-slate-300' : 'text-slate-700'}`}>
              {currentUser.name}
            </div>
          </div>
        </div>

        <div
          className={`text-[11px] font-bold uppercase tracking-wider px-3 mb-2 ${
            isDark ? 'text-slate-400' : 'text-slate-600'
          }`}
        >
          ĐIỀU KHIỂN NHÀ THÔNG MINH
        </div>

        <nav className="space-y-1.5 text-[13px]">
          <button onClick={() => onSelectTab('overview')} className={navBtnClass('overview')}>
            <span>Tổng quan</span>
          </button>

          <button onClick={() => onSelectTab('devices')} className={navBtnClass('devices')}>
            <span>Phòng & Thiết bị</span>
            <span
              className={`px-2 py-0.5 rounded text-[11px] font-mono font-bold ${
                isDark
                  ? 'bg-cyan-500/20 text-cyan-300'
                  : 'bg-sky-200 text-sky-900 border border-sky-300'
              }`}
            >
              {roomsCount}P • {devicesCount}
            </span>
          </button>

          <button onClick={() => onSelectTab('automations')} className={navBtnClass('automations')}>
            <span>Tự động hóa (IF-THEN)</span>
            <span
              className={`px-2 py-0.5 rounded text-[11px] font-mono font-bold ${
                isDark
                  ? 'bg-amber-500/20 text-amber-300'
                  : 'bg-amber-100 text-amber-900 border border-amber-300'
              }`}
            >
              {automationsCount}
            </span>
          </button>

          <button onClick={() => onSelectTab('energy')} className={navBtnClass('energy')}>
            <span>Thống kê Năng lượng</span>
          </button>

          <button onClick={() => onSelectTab('ai')} className={navBtnClass('ai')}>
            <span>Trí tuệ Nhân tạo (AI)</span>
            <span
              className={`px-2 py-0.5 rounded text-[11px] font-mono font-bold ${
                isDark
                  ? 'bg-rose-500/20 text-rose-300'
                  : 'bg-rose-100 text-rose-900 border border-rose-300'
              }`}
            >
              {aiAlertsCount}
            </span>
          </button>

          {isOwnerOrAdmin && (
            <button onClick={() => onSelectTab('accounts')} className={navBtnClass('accounts')}>
              <span>Quản lý Tài khoản</span>
              <span
                className={`px-2 py-0.5 rounded text-[11px] font-mono font-bold ${
                  isDark
                    ? 'bg-emerald-500/20 text-emerald-300'
                    : 'bg-emerald-100 text-emerald-900 border border-emerald-300'
                }`}
              >
                {usersCount}
              </span>
            </button>
          )}
        </nav>
      </div>

      {/* User Footer */}
      <div
        className={`p-3 rounded-xl border flex items-center justify-between gap-2 ${
          isDark ? 'bg-slate-900/70 border-slate-800' : 'bg-slate-100 border-slate-300'
        }`}
      >
        <div className="min-w-0">
          <div className={`text-xs font-bold truncate ${isDark ? 'text-slate-100' : 'text-slate-950'}`}>
            {currentUser.email}
          </div>
          <div className={`text-xs font-bold truncate ${isDark ? 'text-emerald-400' : 'text-emerald-800'}`}>
            {currentUser.name} ({currentUser.role})
          </div>
        </div>
        <button
          onClick={onLogout}
          title="Đăng xuất"
          className={`p-2 rounded-lg text-xs font-bold shrink-0 ${
            isDark
              ? 'bg-red-500/15 text-red-400 hover:bg-red-500/25'
              : 'bg-rose-100 text-rose-700 hover:bg-rose-200 border border-rose-300'
          }`}
        >
          🚪
        </button>
      </div>
    </aside>
  );
}
