import { useState } from 'react';
import { ArrowRight, Zap } from 'lucide-react';
import type { EnergyPeriod, EnergyState } from './EnergyAnalyticsPanel';
import { Button, EmptyState, Orb, Panel, SectionHeader } from './ui';
import { UNIT_PRICE_VND, formatKwh } from './ui/energy';

interface EnergySummaryProps {
  energyData: EnergyState;
  period: EnergyPeriod;
  onOpen: () => void;
}

const PERIOD_LABEL = { day: '24 giờ', week: '7 ngày', month: '30 ngày' };

/** Cột thống kê điện năng ở tab Tổng quan: đường tiêu thụ và các mốc cao nhất. */
export function EnergySummary({ energyData, period, onOpen }: EnergySummaryProps) {
  const [hovered, setHovered] = useState<number | null>(null);
  const points = energyData.daily || [];
  const max = Math.max(0, ...points.map((p) => p.kwh));
  const peak = points.findIndex((p) => p.kwh === max);
  const active = hovered !== null && hovered < points.length ? hovered : peak;
  const n = points.length;

  const x = (i: number) => ((i + 0.5) / n) * 100;
  const y = (kwh: number) => 78 - (kwh / max) * 52;
  const path = points
    .map((p, i) => {
      if (i === 0) return `M0 ${y(p.kwh)} L${x(0)} ${y(p.kwh)}`;
      const mid = (x(i - 1) + x(i)) / 2;
      return `C${mid} ${y(points[i - 1].kwh)} ${mid} ${y(p.kwh)} ${x(i)} ${y(p.kwh)}`;
    })
    .concat(n ? `L100 ${y(points[n - 1].kwh)}` : '')
    .join(' ');

  // Khi có nhiều mốc, cột chọn vẫn đủ rộng để chứa nhãn
  const spotWidth = Math.max(100 / n, 17);
  const spotLeft = Math.min(100 - spotWidth, Math.max(0, x(active) - spotWidth / 2));
  const labelStep = n <= 7 ? 1 : Math.ceil(n / 5);
  const nearSpot = (i: number) => x(i) > spotLeft - 5 && x(i) < spotLeft + spotWidth + 5;

  const top = points
    .filter((p) => p.kwh > 0)
    .sort((a, b) => b.kwh - a.kwh)
    .slice(0, 5);

  const line = (stroke: string) => (
    <svg viewBox="0 0 100 100" preserveAspectRatio="none" className="absolute inset-0 size-full">
      <path d={path} fill="none" stroke={stroke} strokeWidth="2" vectorEffect="non-scaling-stroke" />
    </svg>
  );

  return (
    <Panel className="flex flex-col p-5">
      <SectionHeader title="Thống kê điện năng" hint={`${PERIOD_LABEL[period]} • ${formatKwh(energyData.total_kwh)} kWh`}>
        <Button variant="primary" size="icon" onClick={onOpen} aria-label="Mở thống kê năng lượng">
          <ArrowRight size={18} />
        </Button>
      </SectionHeader>

      {top.length === 0 ? (
        <div className="mt-4">
          <EmptyState>Chưa có dữ liệu điện năng.</EmptyState>
        </div>
      ) : (
        <>
          <div
            className="relative mt-4 h-44 rounded-2xl bg-sunken"
            onMouseLeave={() => setHovered(null)}
            aria-hidden="true"
          >
            <div className="absolute inset-0">{line('var(--ink)')}</div>
            <div
              className="absolute -inset-y-1.5 rounded-2xl bg-spot"
              style={{ left: `${spotLeft}%`, width: `${spotWidth}%` }}
            />
            <div
              className="absolute inset-0"
              style={{ clipPath: `inset(0 ${100 - spotLeft - spotWidth}% 0 ${spotLeft}%)` }}
            >
              {line('var(--spot-line)')}
            </div>
            <div
              className="absolute top-1 text-center text-xs leading-tight font-semibold text-spot-ink"
              style={{ left: `${spotLeft}%`, width: `${spotWidth}%` }}
            >
              {formatKwh(points[active].kwh)}
              <br />
              kWh
            </div>
            <div className="absolute inset-0 flex">
              {points.map((p, i) => (
                <div key={`${p.label}-${i}`} className="relative flex-1" onMouseEnter={() => setHovered(i)}>
                  {(n <= 12 || i === active) && (
                    <span
                      className={`absolute left-1/2 size-1.5 -translate-x-1/2 -translate-y-1/2 rounded-full ${
                        nearSpot(i) && i === active ? 'bg-spot-ink' : 'bg-ink'
                      }`}
                      style={{ top: `${y(p.kwh)}%` }}
                    />
                  )}
                  {i !== active && i % labelStep === 0 && (n <= 7 || !nearSpot(i)) && (
                    <span className="absolute bottom-2 left-1/2 -translate-x-1/2 text-xs whitespace-nowrap text-muted">
                      {p.label}
                    </span>
                  )}
                </div>
              ))}
            </div>
            <div
              className="pointer-events-none absolute bottom-2 text-center text-xs font-semibold text-spot-ink"
              style={{ left: `${spotLeft}%`, width: `${spotWidth}%` }}
            >
              {points[active].label}
            </div>
          </div>

          <h3 className="mt-5 mb-2 text-[0.8125rem] font-semibold">Mốc tiêu thụ cao nhất</h3>
          <ul className="space-y-2">
            {top.map((p, i) => (
              <li key={`${p.label}-${i}`} className="flex items-center gap-3 rounded-2xl bg-sunken py-2.5 pr-4 pl-2.5">
                <Orb icon={Zap} active={i === 0} />
                <span className="min-w-0 flex-1">
                  <span className="block font-semibold">{p.label}</span>
                  <span className="block text-xs text-muted">{formatKwh(p.kwh)} kWh</span>
                </span>
                <span className="text-base font-semibold whitespace-nowrap">
                  ~{Math.round(p.kwh * UNIT_PRICE_VND).toLocaleString('vi-VN')} đ
                </span>
              </li>
            ))}
          </ul>
        </>
      )}
    </Panel>
  );
}
