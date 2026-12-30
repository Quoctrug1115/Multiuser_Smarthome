import type { HealthReport, ReportKind } from '../../../types/health';
import { SEX_LABEL, formatDay, formatDays, formatNumber, formatTime, formatValue, kindInfo } from '../../../utils/health';
import './report.css';

/** Nhiều hơn số này thì chỉ liệt kê các lần gần nhất, để báo cáo không dài hàng chục trang. */
const MAX_ROWS = 15;

const formatDate = (iso: string) => new Date(iso).toLocaleDateString('vi-VN');

/** Trang giấy của báo cáo. Màu và cỡ chữ cố định để in ra giống nhau ở mọi giao diện. */
export function ReportSheet({ report }: { report: HealthReport }) {
  const { profile, kinds, medications, documents } = report;
  const count = (source: string) => kinds.flatMap((k) => k.readings).filter((r) => r.source === source).length;
  const origins = [
    count('document') > 0 && `${count('document')} số đo chép từ giấy khám`,
    count('esp32') > 0 && `${count('esp32')} số đo từ cảm biến ESP32 chỉ có giá trị tham khảo`,
  ].filter(Boolean);
  return (
    <article className="report" lang="vi">
      <header>
        <h1>Báo cáo sức khỏe</h1>
        <p className="report-name">{profile.full_name}</p>
        <p>
          {[
            `Sinh ngày ${formatDate(profile.birth_date)} (${profile.age} tuổi)`,
            profile.sex && SEX_LABEL[profile.sex],
            profile.height_cm && `cao ${formatNumber(profile.height_cm)} cm`,
          ]
            .filter(Boolean)
            .join(', ')}
        </p>
        {profile.conditions && <p>Bệnh nền, dị ứng: {profile.conditions}</p>}
        <p>
          Từ {formatDate(report.from)} đến {formatDate(report.to)}, lập lúc {formatTime(report.to)}
        </p>
      </header>

      <section>
        <h2>Tóm tắt chỉ số</h2>
        {kinds.length === 0 ? (
          <p>Không có số đo nào trong khoảng thời gian này.</p>
        ) : (
          <table>
            <thead>
              <tr>
                <th>Chỉ số</th>
                <th>Số lần đo</th>
                <th>Trung bình</th>
                <th>Thấp nhất</th>
                <th>Cao nhất</th>
                <th>Vượt ngưỡng</th>
              </tr>
            </thead>
            <tbody>
              {kinds.map((k) => (
                <tr key={k.kind}>
                  <td>
                    {kindInfo(k.kind).label} ({kindInfo(k.kind).unit})
                  </td>
                  <td>{k.readings.length}</td>
                  {(['avg', 'min', 'max'] as const).map((s) => (
                    <td key={s}>{formatValue({ value: k.stats[s], value2: k.stats2?.[s] ?? null })}</td>
                  ))}
                  <td>
                    {k.limits === null
                      ? 'Chưa đặt ngưỡng'
                      : k.notice + k.urgent === 0
                        ? 'Không'
                        : `${k.notice + k.urgent} lần${k.urgent ? `, ${k.urgent} lần mức khẩn` : ''}`}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
        {kinds.some((k) => k.stats2) && (
          <p className="report-note">Huyết áp: số trên và số dưới được tính riêng, nên có thể thuộc hai lần đo khác nhau.</p>
        )}
      </section>

      {medications.length > 0 && (
        <section>
          <h2>Thuốc đang dùng và đã dùng</h2>
          <table>
            <thead>
              <tr>
                <th>Thuốc</th>
                <th>Lịch uống</th>
                <th>Đã uống</th>
                <th>Bỏ qua</th>
                <th>Chưa xác nhận</th>
              </tr>
            </thead>
            <tbody>
              {medications.map((m) => (
                <tr key={m.id}>
                  <td>
                    {[m.name, m.dose].filter(Boolean).join(', ')}
                    {!m.is_active && ' (đã ngừng)'}
                    {m.note && <div className="report-note">{m.note}</div>}
                  </td>
                  <td>
                    {m.times?.join(', ')} ({formatDays(m.days)})
                  </td>
                  <td>{m.due ? `${m.taken}/${m.due} (${Math.round((m.taken / m.due) * 100)}%)` : 'Chưa có'}</td>
                  <td>{m.skipped}</td>
                  <td>{m.missed}</td>
                </tr>
              ))}
            </tbody>
          </table>
          <p className="report-note">
            Tính theo những lần đến giờ mà hệ thống ghi được. "Chưa xác nhận" có thể là đã uống nhưng quên bấm.
          </p>
        </section>
      )}

      {documents.length > 0 && (
        <section>
          <h2>Các lần đi khám</h2>
          <table>
            <thead>
              <tr>
                <th>Ngày khám</th>
                <th>Nơi khám</th>
                <th>Kết luận trên giấy</th>
              </tr>
            </thead>
            <tbody>
              {documents.map((d) => (
                <tr key={d.id}>
                  <td>{formatDay(d.examined_on)}</td>
                  <td>{d.place}</td>
                  <td style={{ whiteSpace: 'pre-line' }}>{d.conclusion}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </section>
      )}

      {kinds.filter((k) => k.readings.length > 1 || k.notice + k.urgent > 0).map((k) => (
        <KindReport key={k.kind} data={k} from={Date.parse(report.from)} to={Date.parse(report.to)} />
      ))}

      <footer>
        Số liệu do người dùng tự đo và nhập tại nhà
        {origins.length > 0 && `, trong đó có ${origins.join(' và ')}`}. Báo cáo chỉ
        để theo dõi, không phải kết quả chẩn đoán.
      </footer>
    </article>
  );
}

function KindReport({ data, from, to }: { data: ReportKind; from: number; to: number }) {
  const info = kindInfo(data.kind);
  const isPressure = data.kind === 'blood_pressure';
  const over = data.readings.filter((r) => r.level === 'notice' || r.level === 'urgent');
  return (
    <section>
      <div className="report-keep">
        <h2>
          {info.label} ({info.unit})
        </h2>
        {/* Một lần đo thì bảng tóm tắt đã nói đủ, không cần biểu đồ */}
        {data.readings.length > 1 && <ReportChart data={data} from={from} to={to} />}
        {isPressure && data.readings.length > 1 && (
          <p className="report-note">Nét liền: số trên (tâm thu). Nét chấm: số dưới (tâm trương).</p>
        )}
      </div>
      {over.length > 0 && (
        <table>
          <caption>
            Các lần vượt ngưỡng{over.length > MAX_ROWS && ` (${MAX_ROWS} lần gần nhất trong ${over.length} lần)`}
          </caption>
          <thead>
            <tr>
              <th>Thời điểm</th>
              <th>Số đo</th>
              <th>Mức</th>
            </tr>
          </thead>
          <tbody>
            {over.slice(0, MAX_ROWS).map((r, i) => (
              <tr key={i}>
                <td>{formatTime(r.measured_at)}</td>
                <td>
                  {formatValue(r)}
                  {r.source === 'esp32' && ' (cảm biến)'}
                  {r.source === 'document' && ' (giấy khám)'}
                </td>
                <td>{r.level === 'urgent' ? 'Khẩn' : 'Nhắc nhở'}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </section>
  );
}

const W = 680;
const H = 170;
const PAD = { left: 40, right: 74, top: 10, bottom: 24 };

/** Bước chia đẹp (1, 2, 5 nhân lũy thừa 10) để có khoảng 4 vạch. */
function niceStep(range: number) {
  const rough = range / 4;
  const power = 10 ** Math.floor(Math.log10(rough));
  return ([1, 2, 5, 10].find((m) => m * power >= rough) ?? 10) * power;
}

function ReportChart({ data, from, to }: { data: ReportKind; from: number; to: number }) {
  const points = [...data.readings].reverse();
  const limits = [data.limits?.notice_low, data.limits?.notice_high, data.limits?.notice_high2].filter(
    (v): v is number => v != null
  );
  const values = [...points.flatMap((p) => (p.value2 === null ? [p.value] : [p.value, p.value2])), ...limits];
  const low = Math.min(...values);
  const high = Math.max(...values);
  const step = niceStep(Math.max(high - low, 1));
  const min = Math.floor(low / step) * step;
  const max = Math.max(Math.ceil(high / step) * step, min + step);
  const ticks = Array.from({ length: Math.round((max - min) / step) + 1 }, (_, i) => min + i * step);

  const x = (time: number) => PAD.left + ((time - from) / (to - from)) * (W - PAD.left - PAD.right);
  const y = (value: number) => H - PAD.bottom - ((value - min) / (max - min)) * (H - PAD.top - PAD.bottom);
  const line = (pick: (p: (typeof points)[number]) => number | null) =>
    points.flatMap((p) => {
      const v = pick(p);
      return v === null ? [] : [{ x: x(Date.parse(p.measured_at)), y: y(v) }];
    });
  const series = [line((p) => p.value), line((p) => p.value2)].filter((s) => s.length > 0);

  return (
    <svg viewBox={`0 0 ${W} ${H}`} role="img" aria-label={`Biểu đồ ${kindInfo(data.kind).label}`}>
      {ticks.map((t) => (
        <g key={t}>
          <line x1={PAD.left} x2={W - PAD.right} y1={y(t)} y2={y(t)} className="grid" />
          <text x={PAD.left - 6} y={y(t) + 3.5} textAnchor="end">
            {formatNumber(t)}
          </text>
        </g>
      ))}
      {[0, 1, 2, 3, 4].map((i) => {
        const time = from + ((to - from) * i) / 4;
        const date = new Date(time);
        return (
          <text key={i} x={x(time)} y={H - 7} textAnchor={i === 0 ? 'start' : i === 4 ? 'end' : 'middle'}>
            {date.getDate()}/{date.getMonth() + 1}
          </text>
        );
      })}
      {limits.map((v) => (
        <g key={v}>
          <line x1={PAD.left} x2={W - PAD.right} y1={y(v)} y2={y(v)} className="limit" />
          <text x={W - PAD.right + 6} y={y(v) + 3.5} className="limit-label">
            Ngưỡng {formatNumber(v)}
          </text>
        </g>
      ))}
      {series.map((dots, i) => (
        <g key={i} className={i === 0 ? 'series' : 'series second'}>
          <polyline points={dots.map((d) => `${d.x},${d.y}`).join(' ')} />
          {dots.map((d, j) => (
            <circle key={j} cx={d.x} cy={d.y} r={dots.length > 60 ? 1.5 : 2.5} />
          ))}
        </g>
      ))}
    </svg>
  );
}
