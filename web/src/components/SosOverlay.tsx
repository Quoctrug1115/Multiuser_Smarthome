import { useEffect, useRef, useState } from 'react';
import { Phone, Siren } from 'lucide-react';
import type { SosEvent } from '../hooks/useSos';
import { formatTime } from '../utils/health';
import { Button } from './ui';

interface SosOverlayProps {
  event: SosEvent;
  onHandle: (id: string) => Promise<string>;
  onClose: (id: string) => void;
}

/** Ba tiếng bíp ngắn. Trình duyệt chặn âm thanh khi chưa ai bấm vào trang thì bỏ qua. */
function beep(audio: AudioContext) {
  for (const at of [0, 0.3, 0.6]) {
    const tone = audio.createOscillator();
    const volume = audio.createGain();
    tone.frequency.value = 880;
    volume.gain.value = 0.25;
    tone.connect(volume).connect(audio.destination);
    tone.start(audio.currentTime + at);
    tone.stop(audio.currentTime + at + 0.18);
  }
}

/** Cảnh báo SOS phủ kín màn hình, chỉ đóng được khi đã có người nhận xử lý. */
export function SosOverlay({ event, onHandle, onClose }: SosOverlayProps) {
  const ref = useRef<HTMLDialogElement | null>(null);
  const [error, setError] = useState('');
  const [isSending, setIsSending] = useState(false);
  const isHandled = !!event.handled_at;

  useEffect(() => {
    const node = ref.current;
    if (node && !node.open) node.showModal();
    return () => node?.close();
  }, []);

  useEffect(() => {
    if (isHandled) return;
    const audio = new AudioContext();
    beep(audio);
    const timer = setInterval(() => beep(audio), 3000);
    return () => {
      clearInterval(timer);
      void audio.close();
    };
  }, [isHandled]);

  const accept = async () => {
    setIsSending(true);
    setError(await onHandle(event.id));
    setIsSending(false);
  };

  return (
    <dialog
      ref={ref}
      role="alertdialog"
      aria-labelledby="sos-title"
      aria-describedby="sos-detail"
      onCancel={(e) => {
        e.preventDefault();
        if (isHandled) onClose(event.id);
      }}
      // Chrome vẫn đóng hộp thoại khi bấm Esc hai lần liền: mở lại nếu chưa ai nhận
      onClose={() => !isHandled && ref.current?.isConnected && ref.current.showModal()}
      className="m-0 h-dvh max-h-none w-full max-w-none overflow-y-auto border-0 bg-[#7a1420] p-5 text-white"
    >
      <div className="mx-auto flex min-h-full max-w-xl flex-col items-center justify-center gap-5 text-center">
        <span className="flex size-20 items-center justify-center rounded-full bg-white text-[#9c1c2b]">
          <Siren size={42} aria-hidden="true" />
        </span>
        <div>
          <h2 id="sos-title" className="text-3xl font-bold text-balance">
            {isHandled ? 'Đã có người xử lý' : 'Có người bấm nút SOS'}
          </h2>
          <p id="sos-detail" className="mt-2 text-lg">
            {event.rooms && <span className="block font-semibold">{event.rooms}</span>}
            <span className="block">Lúc {formatTime(event.created_at)}</span>
            {isHandled && (
              <span className="mt-2 block font-semibold">
                {event.handled_by ?? 'Một thành viên'} đang xử lý
              </span>
            )}
          </p>
        </div>

        <div className="flex w-full flex-col gap-3">
          {isHandled ? (
            <Button className="min-h-14! bg-white! text-lg! text-[#7a1420]!" onClick={() => onClose(event.id)}>
              Đóng
            </Button>
          ) : (
            <Button
              className="min-h-14! bg-white! text-lg! text-[#7a1420]!"
              disabled={isSending}
              onClick={accept}
            >
              Tôi đang xử lý
            </Button>
          )}
          {error && (
            <p role="alert" className="font-semibold">
              {error}
            </p>
          )}
          <CallLink phone="115" label="Gọi cấp cứu 115" />
          {event.contacts.map((c) => (
            <CallLink
              key={`${c.profile_name}-${c.phone}`}
              phone={c.phone}
              label={`Gọi ${c.name || 'người liên hệ'} (${c.profile_name})`}
            />
          ))}
        </div>

        <p className="text-sm">
          Nút SOS chỉ báo cho người nhà, không tự gọi cấp cứu. Nếu nguy hiểm tính mạng, hãy gọi 115 ngay.
        </p>
      </div>
    </dialog>
  );
}

/** Hiện cả số để đọc và bấm bằng điện thoại khác khi đang xem trên tivi. */
function CallLink({ phone, label }: { phone: string; label: string }) {
  return (
    <a
      href={`tel:${phone.replace(/[^\d+]/g, '')}`}
      className="flex min-h-12 flex-wrap items-center justify-center gap-x-2 rounded-3xl border border-white/70 px-4 py-2 font-semibold outline-white hover:bg-white/15"
    >
      <Phone size={18} className="shrink-0" aria-hidden="true" />
      <span className="min-w-0 wrap-anywhere">{label}</span>
      {phone !== '115' && <span className="whitespace-nowrap">{phone}</span>}
    </a>
  );
}
