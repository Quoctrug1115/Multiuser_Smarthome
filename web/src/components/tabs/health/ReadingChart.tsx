import { useMemo } from 'react';
import {
  Chart as ChartJS,
  LineElement,
  LinearScale,
  PointElement,
  Tooltip,
  type ChartData,
  type ChartOptions,
} from 'chart.js';
import { Line } from 'react-chartjs-2';
import type { HealthLimits, HealthReading } from '../../../types/health';
import { formatNumber, formatTime, kindInfo } from '../../../utils/health';

ChartJS.register(LineElement, LinearScale, PointElement, Tooltip);

type Pt = { x: number; y: number };

// Đọc màu lúc vẽ để biểu đồ đổi theo giao diện sáng / tối
const token = (name: string) => () =>
  getComputedStyle(document.documentElement).getPropertyValue(name).trim();

interface ReadingChartProps {
  readings: HealthReading[];
  limits: HealthLimits | null;
  days: number;
  /** Chỉ để vẽ lại khi đổi giao diện hoặc chế độ tivi. */
  themeKey: string;
}

export function ReadingChart({ readings, limits, days, themeKey }: ReadingChartProps) {
  const info = kindInfo(readings[0].kind);
  const isPressure = readings[0].kind === 'blood_pressure';

  const { data, options } = useMemo(() => {
    const now = Date.now();
    const start = now - days * 86_400_000;
    const sorted = [...readings].reverse();
    const series = (label: string, color: string, pick: (r: HealthReading) => number | null) => ({
      label,
      data: sorted.flatMap((r): Pt[] => {
        const y = pick(r);
        return y === null ? [] : [{ x: Date.parse(r.measured_at), y }];
      }),
      borderColor: token(color),
      backgroundColor: token(color),
      borderWidth: 2,
      // Cho điểm đo mới nhất nằm sát mép phải không bị cắt mất nửa
      clip: 8,
      pointRadius: sorted.length > 60 ? 2 : 4,
      pointHoverRadius: 6,
    });
    const line = (y: number | null | undefined) =>
      y === null || y === undefined
        ? []
        : [
            {
              label: 'Ngưỡng nhắc',
              data: [
                { x: start, y },
                { x: now, y },
              ],
              borderColor: token('--muted'),
              borderWidth: 1.5,
              borderDash: [6, 5],
              pointRadius: 0,
              pointHitRadius: 0,
              pointHoverRadius: 0,
            },
          ];

    const chartData: ChartData<'line', Pt[]> = {
      datasets: [
        series(isPressure ? 'Tâm thu' : info.label, '--chart-1', (r) => r.value),
        ...(isPressure ? [series('Tâm trương', '--chart-2', (r) => r.value2)] : []),
        ...line(limits?.notice_low),
        ...line(limits?.notice_high),
        ...line(limits?.notice_high2),
      ],
    };

    const font = () => ({
      family: getComputedStyle(document.body).fontFamily,
      size: parseFloat(getComputedStyle(document.documentElement).fontSize) * 0.75,
    });
    const chartOptions: ChartOptions<'line'> = {
      responsive: true,
      maintainAspectRatio: false,
      animation: false,
      interaction: { mode: 'x', intersect: false },
      scales: {
        x: {
          type: 'linear',
          min: start,
          max: now,
          grid: { display: false },
          border: { display: false },
          ticks: {
            color: token('--muted'),
            font,
            maxRotation: 0,
            stepSize: (Math.max(1, Math.round(days / 6))) * 86_400_000,
            autoSkip: true,
            autoSkipPadding: 12,
            callback: (v) => {
              const date = new Date(Number(v));
              return `${date.getDate()}/${date.getMonth() + 1}`;
            },
          },
        },
        y: {
          grace: '15%',
          border: { display: false },
          grid: { color: token('--line') },
          ticks: { color: token('--muted'), font, maxTicksLimit: 6, callback: (v) => formatNumber(Number(v)) },
        },
      },
      plugins: {
        tooltip: {
          filter: (item) => item.dataset.label !== 'Ngưỡng nhắc',
          titleFont: font,
          bodyFont: font,
          callbacks: {
            title: (items) =>
              items.length ? formatTime(new Date(items[0].parsed.x ?? 0).toISOString()) : '',
            label: (item) => `${item.dataset.label}: ${formatNumber(item.parsed.y ?? 0)} ${info.unit}`,
          },
        },
      },
    };
    return { data: chartData, options: chartOptions };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [readings, limits, days, themeKey]);

  const hasLimit = [limits?.notice_low, limits?.notice_high, limits?.notice_high2].some((v) => v != null);
  return (
    <figure>
      <div className="h-64">
        <Line
          data={data}
          options={options}
          aria-label={`Biểu đồ ${info.label} trong ${days} ngày, số liệu chi tiết ở bảng bên dưới`}
          role="img"
        />
      </div>
      {(isPressure || hasLimit) && (
        <figcaption className="mt-3 flex flex-wrap gap-x-5 gap-y-1 text-[0.8125rem] text-muted">
          {isPressure && (
            <>
              <LegendItem color="var(--chart-1)" label="Tâm thu (số trên)" />
              <LegendItem color="var(--chart-2)" label="Tâm trương (số dưới)" />
            </>
          )}
          {hasLimit && <LegendItem color="var(--muted)" label="Ngưỡng nhắc" dashed />}
        </figcaption>
      )}
    </figure>
  );
}

function LegendItem({ color, label, dashed }: { color: string; label: string; dashed?: boolean }) {
  return (
    <span className="inline-flex items-center gap-2">
      <span
        aria-hidden="true"
        className="w-5 border-t-2"
        style={{ borderColor: color, borderStyle: dashed ? 'dashed' : 'solid' }}
      />
      {label}
    </span>
  );
}
