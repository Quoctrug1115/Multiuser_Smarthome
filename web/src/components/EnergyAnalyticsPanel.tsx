import React, { useState, useMemo } from 'react';
import { Banknote, Gauge, TrendingUp, Zap } from 'lucide-react';
import { Badge, EmptyState, PageHeader, Panel, SectionHeader, Segmented, StatGrid } from './ui';
import { UNIT_PRICE_VND, formatKwh } from './ui/energy';

export type EnergyPeriod = 'day' | 'week' | 'month';

export interface EnergyPoint {
  label: string;
  kwh: number;
  power_watt?: number;
}

export interface EnergyState {
  total_kwh: number;
  estimated_cost: number;
  peak_watt?: number;
  daily: EnergyPoint[];
}

interface DeviceItem {
  id: string;
  name: string;
  device_type: string;
  mqtt_topic: string;
  room_id?: string | null;
  room_name?: string | null;
  is_on: boolean;
  rated_power_watt?: number | string | null;
  power_watt?: number | string | null;
  wattage?: number | string | null;
  watt?: number | string | null;
}

interface RoomItem {
  id: string;
  name: string;
}

interface EnergyAnalyticsPanelProps {
  energyData: EnergyState;
  devices: DeviceItem[];
  rooms: RoomItem[];
  period: EnergyPeriod;
  onPeriodChange: (period: EnergyPeriod) => void;
}

const PERIOD_OPTIONS = [
  { key: 'day', label: 'Ngày' },
  { key: 'week', label: 'Tuần' },
  { key: 'month', label: 'Tháng' },
] as const;

const CHART_OPTIONS = [
  { key: 'bar', label: 'Cột' },
  { key: 'line', label: 'Đường' },
] as const;

function getDeviceWatt(dev: DeviceItem): number {
  // 1. Ưu tiên lấy công suất định mức thật từ Database
  const rawDbWatt =
    dev.rated_power_watt ?? dev.power_watt ?? dev.wattage ?? dev.watt;
  const parsedDbWatt = Number(rawDbWatt);
  if (!Number.isNaN(parsedDbWatt) && parsedDbWatt > 0) {
    return parsedDbWatt;
  }

  // 2. Dự phòng khi thiết bị trong DB chưa cấu hình công suất (0 hoặc NULL)
  const t = (dev.device_type || '').toLowerCase();
  const n = (dev.name || '').toLowerCase();
  if (
    t.includes('ac') ||
    t.includes('air') ||
    t.includes('heater') ||
    n.includes('điều hòa') ||
    n.includes('máy lạnh')
  ) {
    return 1200;
  }
  if (t.includes('fan') || n.includes('quạt')) return 45;
  if (t.includes('light') || n.includes('đèn')) return 15;
  if (t.includes('sensor') || n.includes('cảm biến') || n.includes('dht')) {
    return 0;
  }
  return 25;
}

export const EnergyAnalyticsPanel: React.FC<EnergyAnalyticsPanelProps> = ({
  energyData,
  devices,
  period,
  onPeriodChange,
}) => {
  const [chartType, setChartType] = useState<'bar' | 'line'>('bar');
  const [hoveredIdx, setHoveredIdx] = useState<number | null>(null);

  // ==================== 1. TÍNH CÔNG SUẤT TỨC THỜI & PHÂN BỔ PHỤ TẢI ====================
  const deviceLoadBreakdown = useMemo(() => {
    const items = devices.map((dev) => {
      const ratedWatt = getDeviceWatt(dev);
      const currentWatt = dev.is_on ? ratedWatt : 0;
      return {
        ...dev,
        ratedWatt,
        currentWatt,
      };
    });

    const totalLiveWatt = items.reduce((sum, d) => sum + d.currentWatt, 0);
    const activeCount = items.filter((d) => d.is_on && d.ratedWatt > 0).length;

    let hvacWatt = 0; // Quạt & Điều hòa
    let lightWatt = 0; // Đèn chiếu sáng
    let switchWatt = 0; // Công tắc & Ổ cắm
    let sensorWatt = 0; // Cảm biến IoT

    items.forEach((d) => {
      if (!d.is_on || d.currentWatt <= 0) return;
      const t = (d.device_type || '').toLowerCase();
      if (t.includes('fan') || t.includes('ac') || t.includes('heater')) {
        hvacWatt += d.currentWatt;
      } else if (t.includes('light')) {
        lightWatt += d.currentWatt;
      } else if (t.includes('sensor')) {
        sensorWatt += d.currentWatt;
      } else {
        switchWatt += d.currentWatt;
      }
    });

    const groups = [
      {
        key: 'hvac',
        label: 'Quạt & Điều hòa',
        watt: hvacWatt,
        color: 'var(--chart-1)',
        pct: totalLiveWatt > 0 ? Math.round((hvacWatt / totalLiveWatt) * 100) : 0,
      },
      {
        key: 'light',
        label: 'Đèn chiếu sáng',
        watt: lightWatt,
        color: 'var(--chart-2)',
        pct: totalLiveWatt > 0 ? Math.round((lightWatt / totalLiveWatt) * 100) : 0,
      },
      {
        key: 'switch',
        label: 'Công tắc & Ổ cắm',
        watt: switchWatt,
        color: 'var(--chart-3)',
        pct: totalLiveWatt > 0 ? Math.round((switchWatt / totalLiveWatt) * 100) : 0,
      },
      {
        key: 'sensor',
        label: 'Cảm biến IoT',
        watt: sensorWatt,
        color: 'var(--chart-4)',
        pct: totalLiveWatt > 0 ? Math.round((sensorWatt / totalLiveWatt) * 100) : 0,
      },
    ];

    return { items, totalLiveWatt, activeCount, groups };
  }, [devices]);

  // ==================== 2. CHUẨN HÓA DỮ LIỆU BIỂU ĐỒ THEO KỲ ====================
  const chartStats = useMemo(() => {
    let points: EnergyPoint[] = energyData.daily || [];

    if (points.length === 0) {
      if (period === 'day') {
        points = Array.from({ length: 24 }, (_, h) => ({
          label: `${String(h).padStart(2, '0')}:00`,
          kwh: 0,
        }));
      } else if (period === 'week') {
        points = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'].map((d) => ({
          label: d,
          kwh: 0,
        }));
      } else {
        points = Array.from({ length: 30 }, (_, i) => ({
          label: `N${i + 1}`,
          kwh: 0,
        }));
      }
    }

    const totalKwh =
      energyData.total_kwh > 0
        ? energyData.total_kwh
        : points.reduce((s, p) => s + Number(p.kwh || 0), 0);

    const estimatedCost =
      energyData.estimated_cost > 0
        ? energyData.estimated_cost
        : Math.round(totalKwh * UNIT_PRICE_VND);

    const avgKwh = points.length > 0 ? totalKwh / points.length : 0;

    let peakPoint = points[0] || { label: '00:00', kwh: 0 };
    points.forEach((p) => {
      if (p.kwh > peakPoint.kwh) peakPoint = p;
    });

    const maxScale = Math.max(peakPoint.kwh * 1.2, 0.01);
    const peakAboveAvgPct =
      avgKwh > 0 ? Math.round(((peakPoint.kwh - avgKwh) / avgKwh) * 100) : 0;

    const avgCostPerUnit =
      points.length > 0 ? Math.round(estimatedCost / points.length) : 0;

    return {
      points,
      totalKwh,
      estimatedCost,
      avgKwh,
      peakPoint,
      maxScale,
      peakAboveAvgPct,
      avgCostPerUnit,
    };
  }, [energyData, period]);

  const periodBadge =
    period === 'day' ? '24 giờ' : period === 'week' ? '7 ngày' : '30 ngày';
  const unitLabel = period === 'day' ? 'giờ' : 'ngày';

  const radius = 42;
  const circumference = 2 * Math.PI * radius;
  let cumulativeOffset = 0;

  const points = chartStats.points;
  const hovered = hoveredIdx !== null ? points[hoveredIdx] : undefined;
  const toPct = (kwh: number) => Math.min(100, (kwh / chartStats.maxScale) * 100);
  const isPeak = (kwh: number) => kwh > 0 && kwh === chartStats.peakPoint.kwh;
  const labelStep = points.length <= 12 ? 1 : Math.ceil(points.length / 6);

  const handleChartKey = (e: React.KeyboardEvent) => {
    if (e.key !== 'ArrowLeft' && e.key !== 'ArrowRight') return;
    e.preventDefault();
    const step = e.key === 'ArrowRight' ? 1 : -1;
    setHoveredIdx((prev) =>
      prev === null ? 0 : Math.min(points.length - 1, Math.max(0, prev + step))
    );
  };

  return (
    <>
      <PageHeader title="Thống kê năng lượng">
        <Segmented
          label="Kỳ thống kê"
          options={PERIOD_OPTIONS}
          value={period}
          onChange={onPeriodChange}
          className="border border-line"
        />
      </PageHeader>

      <StatGrid
        stats={[
          {
            icon: Zap,
            label: 'Tổng điện năng tiêu thụ',
            value: formatKwh(chartStats.totalKwh),
            unit: 'kWh',
            status: `Công suất tức thời: ${deviceLoadBreakdown.totalLiveWatt} W`,
            note: periodBadge,
          },
          {
            icon: Banknote,
            label: 'Chi phí ước tính',
            value: chartStats.estimatedCost.toLocaleString('vi-VN'),
            unit: 'đ',
            status: `Trung bình ~${chartStats.avgCostPerUnit.toLocaleString('vi-VN')} đ/${unitLabel}`,
            note: '~2.500đ/kWh',
          },
          {
            icon: Gauge,
            label: `Trung bình mỗi ${unitLabel}`,
            value: formatKwh(chartStats.avgKwh),
            unit: 'kWh',
            status: 'Định mức',
            note: 'Đường nét đứt trên biểu đồ',
          },
          {
            icon: TrendingUp,
            label: `${period === 'day' ? 'Giờ' : 'Ngày'} tiêu thụ cao nhất`,
            value: chartStats.peakPoint.label,
            unit: `${formatKwh(chartStats.peakPoint.kwh)} kWh`,
            status: `Cao hơn TB ${Math.max(0, chartStats.peakAboveAvgPct)}%`,
            note: periodBadge,
          },
        ]}
      />

      <div className="grid grid-cols-1 gap-6 xl:grid-cols-3">
        <Panel className="min-w-0 p-5 xl:col-span-2">
          <SectionHeader
            title={`Biểu đồ tiêu thụ điện năng theo ${unitLabel} (kWh)`}
            hint="Rê chuột vào từng mốc để xem chi tiết sản lượng và chi phí tiền điện"
          >
            <Segmented
              label="Kiểu biểu đồ"
              options={CHART_OPTIONS}
              value={chartType}
              onChange={setChartType}
            />
          </SectionHeader>

          {/* Dòng chú giải; khi rê vào một mốc thì hiện số liệu của mốc đó */}
          <div className="mt-4 flex min-h-6 flex-wrap items-center gap-x-4 gap-y-1 text-[0.8125rem] text-muted">
            {hovered ? (
              <span aria-live="polite">
                <strong className="text-ink">{hovered.label}</strong> •{' '}
                <strong className="text-ink">{formatKwh(hovered.kwh)} kWh</strong> (~
                {Math.round(hovered.kwh * UNIT_PRICE_VND).toLocaleString('vi-VN')} đ)
              </span>
            ) : (
              <>
                <span className="inline-flex items-center gap-1.5">
                  <span className="size-2.5 rounded-xs bg-chart" /> Bình thường
                </span>
                <span className="inline-flex items-center gap-1.5">
                  <span className="size-2.5 rounded-xs bg-ink" /> Đỉnh (
                  {formatKwh(chartStats.peakPoint.kwh)} kWh)
                </span>
                <span className="inline-flex items-center gap-1.5">
                  <span className="w-4 border-t-2 border-dashed border-muted" /> Trung bình
                </span>
              </>
            )}
          </div>

          <div
            role="group"
            tabIndex={0}
            aria-label={`Biểu đồ điện năng ${periodBadge}. Dùng phím trái, phải để xem từng mốc.`}
            onKeyDown={handleChartKey}
            onBlur={() => setHoveredIdx(null)}
            className="mt-3 flex gap-3 rounded-md"
          >
            <div className="flex h-56 flex-col xl:h-76 justify-between text-right text-xs leading-none text-muted select-none">
              {[1, 0.75, 0.5, 0.25, 0].map((f) => (
                <span key={f} className="h-0 -translate-y-1.5">
                  {(chartStats.maxScale * f).toFixed(2)}
                </span>
              ))}
            </div>

            <div className="min-w-0 flex-1">
              <div className="relative h-56 xl:h-76">
                <div className="pointer-events-none absolute inset-0 flex flex-col justify-between">
                  {[0, 1, 2, 3, 4].map((line) => (
                    <div key={line} className="h-0 border-t border-line" />
                  ))}
                </div>

                <div className="absolute inset-0 flex">
                  {points.map((pt, idx) => {
                    const active = hoveredIdx === idx;
                    const color = isPeak(pt.kwh) ? 'bg-ink' : 'bg-chart';
                    return (
                      <div
                        key={`${pt.label}-${idx}`}
                        onMouseEnter={() => setHoveredIdx(idx)}
                        onMouseLeave={() => setHoveredIdx(null)}
                        className={`relative flex h-full flex-1 items-end justify-center px-px ${
                          active ? 'bg-accent-soft' : ''
                        }`}
                      >
                        {chartType === 'bar' ? (
                          <div
                            style={{ height: `${pt.kwh > 0 ? Math.max(1.5, toPct(pt.kwh)) : 0}%` }}
                            className={`w-full max-w-6 rounded-t-lg ${color}`}
                          />
                        ) : (
                          <span
                            style={{ bottom: `${toPct(pt.kwh)}%` }}
                            className={`absolute left-1/2 size-2 -translate-x-1/2 translate-y-1/2 rounded-full ${color}`}
                          />
                        )}
                      </div>
                    );
                  })}
                </div>

                {chartType === 'line' && (
                  <svg
                    viewBox="0 0 100 100"
                    preserveAspectRatio="none"
                    className="pointer-events-none absolute inset-0 size-full overflow-visible"
                    aria-hidden="true"
                  >
                    <polyline
                      points={points
                        .map((p, i) => `${((i + 0.5) / points.length) * 100},${100 - toPct(p.kwh)}`)
                        .join(' ')}
                      fill="none"
                      stroke="var(--chart-1)"
                      strokeWidth="2"
                      strokeLinejoin="round"
                      vectorEffect="non-scaling-stroke"
                    />
                  </svg>
                )}

                {chartStats.avgKwh > 0 && (
                  <div
                    style={{ bottom: `${toPct(chartStats.avgKwh)}%` }}
                    className="pointer-events-none absolute inset-x-0 border-t-2 border-dashed border-muted"
                  />
                )}
              </div>

              <div className="mt-2 flex h-4 text-xs leading-none text-muted">
                {points.map((pt, idx) => (
                  <span key={`${pt.label}-x-${idx}`} className="flex w-0 flex-1 justify-center whitespace-nowrap">
                    {idx % labelStep === 0 ? pt.label : ''}
                  </span>
                ))}
              </div>
            </div>
          </div>
        </Panel>

        {/* Tỷ trọng công suất tức thời */}
        <Panel className="flex flex-col gap-5 p-5 sm:max-xl:flex-row sm:max-xl:flex-wrap sm:max-xl:items-center">
          <SectionHeader
            className="sm:max-xl:w-full"
            title="Tỷ trọng Công suất Tức thời"
            hint="Phân bố phụ tải theo nhóm thiết bị đang bật"
          />

          <div className="relative mx-auto size-44 shrink-0">
            <svg viewBox="0 0 110 110" className="size-full -rotate-90" aria-hidden="true">
              <circle cx="55" cy="55" r={radius} fill="none" stroke="var(--line)" strokeWidth="10" />
              {deviceLoadBreakdown.totalLiveWatt > 0 &&
                deviceLoadBreakdown.groups.map((grp) => {
                  if (grp.watt <= 0) return null;
                  const fraction = grp.watt / deviceLoadBreakdown.totalLiveWatt;
                  const dashLength = fraction * circumference;
                  const dashOffset = -cumulativeOffset;
                  cumulativeOffset += dashLength;

                  return (
                    <circle
                      key={grp.key}
                      cx="55"
                      cy="55"
                      r={radius}
                      fill="none"
                      stroke={grp.color}
                      strokeWidth="10"
                      strokeDasharray={`${dashLength} ${circumference}`}
                      strokeDashoffset={dashOffset}
                    />
                  );
                })}
            </svg>
            <div className="absolute inset-0 flex flex-col items-center justify-center text-center">
              <span className="text-xs text-muted">Tổng tải</span>
              <span className="text-2xl font-semibold tracking-tight">
                {deviceLoadBreakdown.totalLiveWatt}W
              </span>
              <span className="text-xs text-muted">{deviceLoadBreakdown.activeCount} thiết bị bật</span>
            </div>
          </div>

          <ul className="flex-1 divide-y divide-line">
            {deviceLoadBreakdown.groups.map((grp) => (
              <li key={grp.key} className="flex items-center justify-between gap-3 py-2.5">
                <span className="flex items-center gap-2">
                  <span className="size-2.5 rounded-xs" style={{ background: grp.color }} />
                  {grp.label}
                </span>
                <span>
                  <strong>{grp.watt}W</strong> <span className="text-muted">({grp.pct}%)</span>
                </span>
              </li>
            ))}
          </ul>
        </Panel>
      </div>

      {/* Chi tiết công suất từng thiết bị */}
      <section>
        <SectionHeader
          className="mb-3"
          title="Chi tiết công suất từng thiết bị IoT"
          hint={`Tổng: ${deviceLoadBreakdown.items.length} thiết bị`}
        />

        {deviceLoadBreakdown.items.length === 0 ? (
          <EmptyState>Chưa có thiết bị IoT nào trong hệ thống.</EmptyState>
        ) : (
          <Panel className="overflow-x-auto">
            <table className="data-table">
              <thead>
                <tr>
                  <th className="sm:pl-5">Thiết bị</th>
                  <th className="max-sm:hidden">Phòng</th>
                  <th>Trạng thái</th>
                  <th className="max-md:hidden">Mức tải</th>
                  <th className="text-right sm:pr-5">Công suất</th>
                </tr>
              </thead>
              <tbody>
                {deviceLoadBreakdown.items.map((dev) => {
                  const loadSharePct =
                    deviceLoadBreakdown.totalLiveWatt > 0
                      ? Math.round((dev.currentWatt / deviceLoadBreakdown.totalLiveWatt) * 100)
                      : 0;
                  const isSensor = dev.device_type.toLowerCase().includes('sensor');
                  const roomName = dev.room_name || 'Chưa phân phòng';

                  return (
                    <tr key={dev.id}>
                      <td className="font-semibold sm:pl-5">
                        {dev.name}
                        <span className="block text-[0.8125rem] font-normal text-muted sm:hidden">
                          {roomName}
                        </span>
                      </td>
                      <td className="text-muted max-sm:hidden">{roomName}</td>
                      <td>
                        <Badge tone={dev.is_on ? 'live' : 'neutral'}>
                          {!dev.is_on ? 'Đang tắt' : isSensor ? 'Trực tuyến' : 'Đang bật'}
                        </Badge>
                      </td>
                      <td className="w-56 max-md:hidden">
                        <div className="flex items-center gap-2">
                          <div className="h-1.5 flex-1 overflow-hidden rounded-sm bg-line">
                            <div
                              style={{ width: `${loadSharePct}%` }}
                              className="h-full bg-chart"
                            />
                          </div>
                          <span className="w-10 text-right text-[0.8125rem] text-muted">
                            {loadSharePct}%
                          </span>
                        </div>
                      </td>
                      <td className="text-right font-semibold whitespace-nowrap sm:pr-5">
                        {dev.currentWatt} W
                        <span className="block text-[0.8125rem] font-normal text-muted md:hidden">
                          {loadSharePct}%
                        </span>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </Panel>
        )}
      </section>
    </>
  );
};
