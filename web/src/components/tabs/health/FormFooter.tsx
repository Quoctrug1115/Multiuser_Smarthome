import { Button } from '../../ui';

interface FormFooterProps {
  error: string;
  saving: boolean;
  submitLabel: string;
  onClose: () => void;
}

/** Dòng báo lỗi và hai nút ở cuối các hộp thoại sức khỏe. */
export function FormFooter({ error, saving, submitLabel, onClose }: FormFooterProps) {
  return (
    <>
      {error && (
        <p role="alert" className="rounded-2xl bg-danger-soft px-4 py-2.5 text-sm text-danger">
          {error}
        </p>
      )}
      <div className="flex justify-end gap-2 pt-1">
        <Button onClick={onClose}>Đóng</Button>
        <Button type="submit" variant="primary" disabled={saving}>
          {saving ? 'Đang lưu...' : submitLabel}
        </Button>
      </div>
    </>
  );
}
