import { ArrowRight, ChevronLeft, ChevronRight, DoorOpen, House } from 'lucide-react';
import type { Device, Room } from '../types/smarthome';
import { Button, Orb } from './ui';

interface RoomStageProps {
  rooms: Room[];
  housesCount: number;
  devices: Device[];
  /** null là tất cả phòng. */
  selectedId: string | null;
  onSelect: (id: string | null) => void;
  onOpenRooms: () => void;
}

const isOn = (devices: Device[], types: string[]) =>
  devices.some((d) => d.is_on && types.includes((d.device_type || '').toLowerCase()));

/** Khung cảnh phòng kèm dãy nút chọn phòng. Đèn trong tranh sáng khi phòng có đèn đang bật. */
export function RoomStage({
  rooms,
  housesCount,
  devices,
  selectedId,
  onSelect,
  onOpenRooms,
}: RoomStageProps) {
  const ids = [null, ...rooms.map((r) => r.id)];
  const index = Math.max(0, ids.indexOf(selectedId));
  const room = rooms.find((r) => r.id === selectedId);
  const inRoom = room ? devices.filter((d) => d.room_id === room.id) : devices;
  const onCount = inRoom.filter((d) => d.is_on).length;
  const step = (by: number) => onSelect(ids[(index + by + ids.length) % ids.length]);

  return (
    <section aria-label="Không gian Nhà & Phòng" className="glass p-2.5">
      <div className="relative overflow-hidden rounded-[1.125rem]">
        <RoomScene lightOn={isOn(inRoom, ['light'])} airOn={isOn(inRoom, ['ac', 'fan'])} />

        <div className="absolute inset-x-3 top-3 flex items-start justify-between gap-2">
          <div className="glass-bar min-w-0 rounded-2xl px-4 py-2" aria-live="polite">
            <div className="truncate font-semibold">{room ? room.name : 'Tất cả phòng'}</div>
            <div className="text-xs text-muted">
              {room
                ? `${room.house_name || 'Nhà chính'} • Tầng ${room.floor}`
                : `${housesCount} nhà • ${rooms.length} phòng`}{' '}
              • {onCount}/{inRoom.length} thiết bị bật
            </div>
          </div>
          <Button size="sm" className="glass-bar min-h-10 shrink-0" onClick={onOpenRooms}>
            <span className="max-sm:sr-only">Xem phòng</span> <ArrowRight size={16} aria-hidden="true" />
          </Button>
        </div>
      </div>

      <div className="mt-2.5 flex items-start gap-1">
        <Button variant="ghost" size="icon" className="mt-1.5" onClick={() => step(-1)} aria-label="Phòng trước">
          <ChevronLeft size={20} />
        </Button>
        <div className="flex min-w-0 flex-1 snap-x gap-1 overflow-x-auto p-1">
          {ids.map((id, i) => {
            const r = rooms.find((x) => x.id === id);
            const active = i === index;
            return (
              <button
                key={id ?? 'all'}
                type="button"
                aria-pressed={active}
                onClick={() => onSelect(id)}
                className="flex w-24 shrink-0 snap-start flex-col items-center gap-1 rounded-2xl py-1 text-center first:ml-auto last:mr-auto"
              >
                <Orb icon={r ? DoorOpen : House} active={active} size="lg" />
                <span
                  className={`line-clamp-2 text-xs leading-tight ${active ? 'font-semibold text-ink' : 'text-muted'}`}
                >
                  {r ? r.name : 'Tất cả'}
                </span>
              </button>
            );
          })}
        </div>
        <Button variant="ghost" size="icon" className="mt-1.5" onClick={() => step(1)} aria-label="Phòng sau">
          <ChevronRight size={20} />
        </Button>
      </div>
    </section>
  );
}

function RoomScene({ lightOn, airOn }: { lightOn: boolean; airOn: boolean }) {
  const glow = { opacity: lightOn ? 1 : 0, transition: 'opacity 200ms' };
  return (
    <svg
      viewBox="0 0 800 300"
      preserveAspectRatio="xMidYMax slice"
      className="block h-56 w-full sm:h-64"
      aria-hidden="true"
    >
      <defs>
        <radialGradient id="scene-glow">
          <stop offset="0" stopColor="var(--scene-glow)" stopOpacity="0.5" />
          <stop offset="1" stopColor="var(--scene-glow)" stopOpacity="0" />
        </radialGradient>
      </defs>

      <rect width="800" height="300" fill="var(--scene-wall)" />
      <rect y="238" width="800" height="62" fill="var(--scene-floor)" />

      {/* Cửa sổ và rèm */}
      <g fill="var(--scene-far)">
        <rect x="52" y="52" width="132" height="142" rx="6" opacity="0.7" />
        <path d="M36 40h34c4 60-2 120-14 192H36zM200 40h-34c-4 60 2 120 14 192h20z" />
        <rect x="26" y="34" width="184" height="8" rx="4" />
      </g>
      <path d="M118 52v142M52 122h132" stroke="var(--scene-cut)" strokeWidth="5" />

      {/* Vách, kệ và tivi */}
      <g fill="var(--scene-far)">
        <rect x="286" y="84" width="250" height="154" rx="8" opacity="0.45" />
        <rect x="286" y="206" width="250" height="26" rx="6" />
      </g>
      <rect x="342" y="112" width="138" height="78" rx="7" fill="var(--scene-floor)" />
      <rect x="348" y="118" width="126" height="66" rx="4" fill="var(--scene-mid)" opacity="0.55" />
      <path d="M411 206v26" stroke="var(--scene-cut)" strokeWidth="3" />

      {/* Máy lạnh, có luồng gió khi quạt hoặc điều hòa đang bật */}
      <rect x="566" y="88" width="120" height="32" rx="9" fill="var(--scene-near)" />
      <path d="M578 111h96" stroke="var(--scene-cut)" strokeWidth="3" strokeLinecap="round" />
      <path
        d="M588 130c-6 10 6 16 0 28M626 130c-6 10 6 16 0 28M664 130c-6 10 6 16 0 28"
        fill="none"
        stroke="var(--scene-near)"
        strokeWidth="4"
        strokeLinecap="round"
        style={{ opacity: airOn ? 0.9 : 0, transition: 'opacity 200ms' }}
      />

      {/* Đèn thả trần và đèn cây */}
      <circle cx="411" cy="72" r="130" fill="url(#scene-glow)" style={glow} />
      <path d="M411 0v46" stroke="var(--scene-mid)" strokeWidth="3" />
      <path d="M385 70a26 26 0 0 1 52 0z" fill="var(--scene-near)" />
      <circle cx="411" cy="72" r="8" fill="var(--scene-glow)" style={glow} />
      <circle cx="752" cy="158" r="100" fill="url(#scene-glow)" style={glow} />
      <path d="M752 160v104M734 264h36" stroke="var(--scene-mid)" strokeWidth="4" strokeLinecap="round" />
      <path d="M738 134h28l10 30h-48z" fill="var(--scene-near)" />

      {/* Thảm, bàn trà, sofa và ghế */}
      <ellipse cx="420" cy="274" rx="210" ry="18" fill="var(--scene-far)" opacity="0.6" />
      <g fill="var(--scene-mid)">
        <rect x="356" y="240" width="118" height="9" rx="4.5" />
        <path d="M368 249h6v24h-6zM456 249h6v24h-6z" />
      </g>
      <g fill="var(--scene-near)">
        <rect x="560" y="176" width="150" height="62" rx="16" />
        <rect x="546" y="206" width="26" height="58" rx="12" />
        <rect x="698" y="206" width="26" height="58" rx="12" />
      </g>
      <rect x="566" y="222" width="138" height="38" rx="9" fill="var(--scene-mid)" />
      <rect x="584" y="190" width="38" height="36" rx="8" fill="var(--scene-far)" />
      <g fill="var(--scene-near)">
        <path d="M118 184q34-8 44 6l12 48h-62z" />
        <rect x="102" y="232" width="86" height="18" rx="9" />
      </g>
      <path d="M116 250l-8 24M176 250l8 24" stroke="var(--scene-mid)" strokeWidth="5" strokeLinecap="round" />

      {/* Chậu cây */}
      <g fill="none" stroke="var(--scene-mid)" strokeWidth="7" strokeLinecap="round">
        <path d="M518 226c0-36-16-48-26-62M518 226c0-40 2-58 2-78M518 226c0-34 16-44 26-58" />
      </g>
      <path d="M502 226h32l-5 38h-22z" fill="var(--scene-near)" />
    </svg>
  );
}
