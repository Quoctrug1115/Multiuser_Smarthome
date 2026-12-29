import { useEffect, useState } from 'react';
import { Menu, Moon, Sun, Tv } from 'lucide-react';
import { Button } from '../ui';

interface TopHeaderProps {
  housesCount: number;
  roomsCount: number;
  devicesCount: number;
  userRole: string;
  isDark: boolean;
  onToggleTheme: () => void;
  isTvMode: boolean;
  onToggleTvMode: () => void;
  onOpenMenu: () => void;
}

export function TopHeader({
  housesCount,
  roomsCount,
  devicesCount,
  userRole,
  isDark,
  onToggleTheme,
  isTvMode,
  onToggleTvMode,
  onOpenMenu,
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
    <header className="glass-bar sticky top-4 z-20 mx-4 mt-4 flex flex-wrap items-center gap-x-2 gap-y-1 rounded-full py-1.5 pr-2 pl-4 sm:gap-x-4 sm:pl-5">
      <Button variant="ghost" size="icon" className="-ml-2 lg:hidden" onClick={onOpenMenu} aria-label="Mở menu">
        <Menu size={20} />
      </Button>

      <div className="text-[0.8125rem] text-muted">
        <strong className="text-ink">{housesCount}</strong> nhà •{' '}
        <strong className="text-ink">{roomsCount}</strong> phòng •{' '}
        <strong className="text-ink">{devicesCount}</strong> thiết bị
      </div>

      <div className="ml-auto flex items-center gap-2 text-[0.8125rem] text-muted sm:gap-4">
        <span className="hidden md:inline">
          Vai trò: <strong className="text-ink">{userRole}</strong>
        </span>
        <span className="hidden whitespace-pre sm:inline">{clockText}</span>
        <Button
          variant={isTvMode ? 'primary' : 'ghost'}
          size="icon"
          onClick={onToggleTvMode}
          aria-pressed={isTvMode}
          title="Chế độ tivi: phóng to chữ và nút"
          aria-label="Chế độ tivi: phóng to chữ và nút"
        >
          <Tv size={18} />
        </Button>
        <Button
          variant="ghost"
          size="icon"
          onClick={onToggleTheme}
          title="Đổi giao diện Sáng / Tối"
          aria-label="Đổi giao diện Sáng / Tối"
        >
          {isDark ? <Moon size={18} /> : <Sun size={18} />}
        </Button>
      </div>
    </header>
  );
}
