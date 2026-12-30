import { useEffect } from 'react';
import {
  HeartPulse,
  History,
  LayoutDashboard,
  LogOut,
  ShieldAlert,
  ToggleRight,
  Users,
  Workflow,
  X,
  Zap,
} from 'lucide-react';
import type { ActiveTab, UserProfile } from '../../types/smarthome';
import { HubLogoIcon } from '../HubLogoIcon';
import { Button } from '../ui';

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
  /** null khi tài khoản là Khách: không có sổ sức khỏe và lịch sử hoạt động. */
  healthAlertsCount: number | null;
  usersCount: number;
  /** Trạng thái ngăn kéo trên màn hình hẹp (dưới 1024px). */
  isOpen: boolean;
  onClose: () => void;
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
  healthAlertsCount,
  usersCount,
  isOpen,
  onClose,
}: SidebarProps) {
  useEffect(() => {
    if (!isOpen) return;
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && onClose();
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [isOpen, onClose]);

  const items: {
    tab: ActiveTab;
    label: string;
    icon: typeof Zap;
    count?: string;
    alert?: boolean;
  }[] = [
    { tab: 'overview', label: 'Tổng quan', icon: LayoutDashboard },
    {
      tab: 'devices',
      label: 'Phòng & Thiết bị',
      icon: ToggleRight,
      count: `${roomsCount}P • ${devicesCount}`,
    },
    {
      tab: 'automations',
      label: 'Tự động hóa',
      icon: Workflow,
      count: String(automationsCount),
    },
    { tab: 'energy', label: 'Thống kê năng lượng', icon: Zap },
    {
      tab: 'ai',
      label: 'Trí tuệ nhân tạo (AI)',
      icon: ShieldAlert,
      count: String(aiAlertsCount),
      alert: aiAlertsCount > 0,
    },
  ];
  if (healthAlertsCount !== null) {
    items.splice(4, 0, {
      tab: 'health',
      label: 'Sức khỏe',
      icon: HeartPulse,
      count: healthAlertsCount > 0 ? String(healthAlertsCount) : undefined,
      alert: healthAlertsCount > 0,
    });
  }
  if (healthAlertsCount !== null) {
    items.push({ tab: 'activity', label: 'Lịch sử hoạt động', icon: History });
  }
  if (isOwnerOrAdmin) {
    items.push({
      tab: 'accounts',
      label: 'Quản lý tài khoản',
      icon: Users,
      count: String(usersCount),
    });
  }

  return (
    <>
      {isOpen && (
        <div className="fixed inset-0 z-30 bg-black/50 lg:hidden" onClick={onClose} aria-hidden="true" />
      )}
      <aside
        className={`fixed inset-y-0 left-0 z-40 flex w-68 shrink-0 flex-col glass rounded-none! max-lg:bg-(--sheet)! transition-[translate,visibility] duration-150 lg:visible lg:sticky lg:inset-y-4 lg:my-4 lg:ml-4 lg:h-[calc(100dvh-2rem)] lg:translate-x-0 lg:rounded-3xl! ${
          isOpen ? 'visible translate-x-0' : 'invisible -translate-x-full'
        }`}
      >
        <div className="flex items-center gap-3 px-5 pt-5 pb-6">
          <HubLogoIcon size={38} />
          <div className="min-w-0 flex-1">
            <div className="truncate text-base font-semibold">SmartHome IoT</div>
            <div className="truncate text-[0.8125rem] text-muted">{currentUser.name}</div>
          </div>
          <Button variant="ghost" size="icon" className="lg:hidden" onClick={onClose} aria-label="Đóng menu">
            <X size={18} />
          </Button>
        </div>

        <nav aria-label="Điều khiển nhà thông minh" className="flex-1 space-y-1 overflow-y-auto px-3">
          {items.map(({ tab, label, icon: Icon, count, alert }) => {
            const active = activeTab === tab;
            return (
              <button
                key={tab}
                type="button"
                aria-current={active ? 'page' : undefined}
                onClick={() => {
                  onSelectTab(tab);
                  onClose();
                }}
                className={`flex min-h-11 w-full items-center gap-3 rounded-full border px-4 text-left text-sm transition-colors duration-150 ${
                  active
                    ? 'border-nav-on-line bg-nav-on font-semibold text-nav-on-ink'
                    : 'border-transparent font-medium text-muted hover:bg-canvas hover:text-ink'
                }`}
              >
                <Icon size={18} className="shrink-0" aria-hidden="true" />
                <span className="min-w-0 flex-1 truncate">{label}</span>
                {count !== undefined && (
                  <span className={`text-xs font-semibold ${alert && !active ? 'text-danger' : ''}`}>{count}</span>
                )}
              </button>
            );
          })}
        </nav>

        <div className="flex items-center gap-2 border-t border-line py-4 pr-3 pl-5">
          <div className="min-w-0 flex-1">
            <div className="truncate text-[0.8125rem] font-semibold">
              {currentUser.name} ({currentUser.role})
            </div>
            <div className="truncate text-xs text-muted">{currentUser.email}</div>
          </div>
          <Button variant="danger" size="icon" onClick={onLogout} title="Đăng xuất" aria-label="Đăng xuất">
            <LogOut size={18} />
          </Button>
        </div>
      </aside>
    </>
  );
}
