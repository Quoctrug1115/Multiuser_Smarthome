import { useEffect, useRef } from 'react';
import type { ButtonHTMLAttributes, HTMLAttributes, ReactNode } from 'react';
import type { LucideIcon } from 'lucide-react';

type ButtonVariant = 'primary' | 'secondary' | 'ghost' | 'danger' | 'dangerSolid';

const BUTTON_VARIANTS: Record<ButtonVariant, string> = {
  primary: 'bg-accent text-on-accent hover:bg-accent-strong',
  secondary: 'border border-control bg-sunken text-ink hover:border-accent hover:text-accent',
  ghost: 'text-muted hover:bg-accent-soft hover:text-ink',
  danger: 'text-danger hover:bg-danger-soft',
  dangerSolid: 'bg-danger text-on-danger hover:opacity-90',
};

interface ButtonProps extends ButtonHTMLAttributes<HTMLButtonElement> {
  variant?: ButtonVariant;
  size?: 'md' | 'sm' | 'icon';
}

export function Button({
  variant = 'secondary',
  size = 'md',
  type = 'button',
  className = '',
  ...rest
}: ButtonProps) {
  const sizing =
    size === 'icon'
      ? 'size-9 shrink-0'
      : size === 'sm'
      ? 'min-h-8 px-2.5 text-[0.8125rem]'
      : 'min-h-10 px-4 text-sm';
  return (
    <button
      type={type}
      className={`inline-flex items-center justify-center gap-2 rounded-full font-semibold transition-colors duration-150 disabled:cursor-not-allowed disabled:opacity-50 ${sizing} ${BUTTON_VARIANTS[variant]} ${className}`}
      {...rest}
    />
  );
}

interface SwitchProps {
  checked: boolean;
  onChange: () => void;
  /** Tên đối tượng được bật/tắt, dành cho trình đọc màn hình. */
  label: string;
  disabled?: boolean;
}

/** Công tắc bật/tắt. Luôn kèm chữ để trạng thái không chỉ dựa vào màu. */
export function Switch({ checked, onChange, label, disabled }: SwitchProps) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={checked}
      aria-label={label}
      disabled={disabled}
      onClick={onChange}
      className="group inline-flex min-h-10 shrink-0 items-center gap-2 rounded-full disabled:cursor-not-allowed disabled:opacity-50"
    >
      <span className={`w-7 text-right text-[0.8125rem] font-semibold ${checked ? 'text-live-ink' : 'text-muted'}`}>
        {checked ? 'Bật' : 'Tắt'}
      </span>
      <span
        className={`relative h-7 w-12 rounded-full border transition-colors duration-150 ${
          checked ? 'border-live-line bg-live' : 'border-control bg-sunken'
        }`}
      >
        <span
          className={`absolute top-[3px] left-[3px] h-5 w-5 rounded-full transition-transform duration-150 ${
            checked ? 'translate-x-5 bg-knob-on' : 'bg-control'
          }`}
        />
      </span>
    </button>
  );
}

export function Panel({ className = '', ...rest }: HTMLAttributes<HTMLDivElement>) {
  return <div className={`glass ${className}`} {...rest} />;
}

interface SectionHeaderProps {
  title: ReactNode;
  hint?: ReactNode;
  children?: ReactNode;
  className?: string;
}

export function SectionHeader({ title, hint, children, className = '' }: SectionHeaderProps) {
  return (
    <div className={`flex flex-wrap items-start justify-between gap-x-4 gap-y-2 ${className}`}>
      <div className="min-w-0 flex-1 basis-40">
        <h2 className="text-base font-semibold">{title}</h2>
        {hint && <p className="mt-0.5 text-[0.8125rem] text-muted">{hint}</p>}
      </div>
      {children}
    </div>
  );
}

export function PageHeader({ title, hint, children }: SectionHeaderProps) {
  return (
    <div className="flex flex-wrap items-end justify-between gap-4">
      <div className="min-w-0 max-w-[68ch]">
        <h1 className="text-2xl font-semibold tracking-tight text-balance">{title}</h1>
        {hint && <p className="mt-1 text-sm text-muted">{hint}</p>}
      </div>
      {children && <div className="flex flex-wrap items-center gap-2">{children}</div>}
    </div>
  );
}

type BadgeTone = 'neutral' | 'accent' | 'live' | 'danger';

const BADGE_TONES: Record<BadgeTone, string> = {
  neutral: 'bg-canvas text-muted',
  accent: 'bg-accent-soft text-accent',
  live: 'bg-live-badge text-live-badge-ink',
  danger: 'bg-danger-soft text-danger',
};

export function Badge({ tone = 'neutral', children }: { tone?: BadgeTone; children: ReactNode }) {
  return (
    <span
      className={`inline-flex items-center gap-1 rounded-full px-2.5 py-0.5 text-xs font-semibold whitespace-nowrap ${BADGE_TONES[tone]}`}
    >
      {children}
    </span>
  );
}

/** Nhãn + ô nhập. Bọc ô nhập trong <label> để bấm nhãn là chọn đúng ô. */
export function Field({
  label,
  children,
  className = '',
}: {
  label: string;
  children: ReactNode;
  className?: string;
}) {
  return (
    <label className={`block min-w-0 ${className}`}>
      <span className="mb-1 block text-[0.8125rem] font-medium text-muted">{label}</span>
      {children}
    </label>
  );
}

export function EmptyState({ children }: { children: ReactNode }) {
  return (
    <div className="rounded-3xl border border-dashed border-control px-6 py-8 text-center text-sm text-muted">
      {children}
    </div>
  );
}

interface OrbProps {
  icon: LucideIcon;
  /** Thiết bị đang bật. */
  on?: boolean;
  /** Mục đang chọn hoặc cần nhấn mạnh. */
  active?: boolean;
  size?: 'md' | 'lg';
}

/** Biểu tượng trong vòng tròn. */
export function Orb({ icon: Icon, on, active, size = 'md' }: OrbProps) {
  const tone = on
    ? 'bg-orb-on text-orb-on-ink'
    : active
    ? 'bg-accent text-on-accent'
    : 'bg-orb text-orb-ink';
  return (
    <span
      className={`flex shrink-0 items-center justify-center rounded-full transition-colors duration-150 ${
        size === 'lg' ? 'size-12' : 'size-10'
      } ${tone}`}
    >
      <Icon size={size === 'lg' ? 22 : 19} aria-hidden="true" />
    </span>
  );
}

interface Stat {
  label: string;
  value: string;
  unit: string;
  status: string;
  note: string;
  icon: LucideIcon;
}

/** Dải chỉ số: mỗi chỉ số một thẻ, biểu tượng tròn bên trái. */
export function StatGrid({ stats }: { stats: Stat[] }) {
  return (
    <dl className="grid grid-cols-2 gap-3 xl:grid-cols-4">
      {stats.map((s) => (
        <div key={s.label} className="glass flex items-start gap-x-3 gap-y-2 p-4 max-sm:flex-col max-sm:p-3.5">
          <Orb icon={s.icon} />
          <div className="min-w-0 flex-1">
            <dt className="text-[0.8125rem] font-medium text-muted">{s.label}</dt>
            <dd className="flex flex-wrap items-baseline gap-x-1.5">
              <span className="text-2xl font-semibold tracking-tight">{s.value}</span>
              <span className="text-sm text-muted">{s.unit}</span>
            </dd>
            <dd className="mt-1 text-[0.8125rem] font-semibold">{s.status}</dd>
            <dd className="text-xs text-muted">{s.note}</dd>
          </div>
        </div>
      ))}
    </dl>
  );
}

/** Nhóm nút chọn một trong vài lựa chọn. */
export function Segmented<T extends string>({
  options,
  value,
  onChange,
  label,
  className = '',
}: {
  options: readonly { key: T; label: string }[];
  value: T;
  onChange: (key: T) => void;
  label: string;
  className?: string;
}) {
  return (
    <div role="group" aria-label={label} className={`flex gap-1 rounded-full bg-canvas p-1 ${className}`}>
      {options.map((o) => (
        <button
          key={o.key}
          type="button"
          aria-pressed={value === o.key}
          onClick={() => onChange(o.key)}
          className={`min-h-8 flex-1 rounded-full px-3 text-[0.8125rem] font-semibold whitespace-nowrap transition-colors duration-150 ${
            value === o.key ? 'bg-accent text-on-accent' : 'text-muted hover:text-ink'
          }`}
        >
          {o.label}
        </button>
      ))}
    </div>
  );
}

/** Hộp thoại dùng <dialog> của trình duyệt: có sẵn giữ focus và phím Esc. */
export function Dialog({
  title,
  size = 'md',
  onClose,
  children,
}: {
  title: string;
  size?: 'md' | 'lg';
  onClose: () => void;
  children: ReactNode;
}) {
  const ref = useRef<HTMLDialogElement | null>(null);

  useEffect(() => {
    const node = ref.current;
    if (node && !node.open) node.showModal();
    return () => node?.close();
  }, []);

  return (
    <dialog
      ref={ref}
      aria-label={title}
      onCancel={(e) => {
        e.preventDefault();
        onClose();
      }}
      className={`m-auto max-h-[92dvh] w-[calc(100%-2rem)] ${size === 'lg' ? 'max-w-4xl' : 'max-w-lg'} overflow-y-auto rounded-3xl border border-line glass-sheet p-6 text-ink shadow-pop backdrop:bg-black/55`}
    >
      <h2 className="text-lg font-semibold">{title}</h2>
      {children}
    </dialog>
  );
}
