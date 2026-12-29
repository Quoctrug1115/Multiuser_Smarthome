import { Pencil, Trash2 } from 'lucide-react';

interface FilterChipProps {
  label: string;
  selected: boolean;
  onSelect: () => void;
  kind?: string;
  onEdit?: () => void;
  onDelete?: () => void;
}

/** Nút lọc nhà / phòng, kèm nút sửa và xóa khi có quyền. */
export function FilterChip({ label, selected, onSelect, kind, onEdit, onDelete }: FilterChipProps) {
  const action =
    'flex size-8 items-center justify-center rounded-full transition-colors duration-150';
  return (
    <div
      className={`inline-flex min-h-10 max-w-full items-center rounded-full border text-sm transition-colors duration-150 ${
        selected ? 'border-accent bg-accent-soft text-accent' : 'border-control text-ink hover:border-accent'
      }`}
    >
      <button
        type="button"
        aria-pressed={selected}
        onClick={onSelect}
        className="min-h-10 min-w-0 truncate rounded-full px-4 font-semibold"
      >
        {label}
      </button>
      {onEdit && (
        <button
          type="button"
          onClick={onEdit}
          title={`Sửa ${kind}`}
          aria-label={`Sửa ${kind} ${label}`}
          className={`${action} shrink-0 text-muted hover:bg-canvas hover:text-ink`}
        >
          <Pencil size={14} />
        </button>
      )}
      {onDelete && (
        <button
          type="button"
          onClick={onDelete}
          title={`Xóa ${kind}`}
          aria-label={`Xóa ${kind} ${label}`}
          className={`${action} mr-1 shrink-0 text-danger hover:bg-danger-soft`}
        >
          <Trash2 size={14} />
        </button>
      )}
    </div>
  );
}
