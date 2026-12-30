import { useEffect, useState } from 'react';
import { createPortal } from 'react-dom';
import { Printer } from 'lucide-react';
import type { HealthProfile, HealthReport } from '../../../types/health';
import { errorText, healthApi } from '../../../utils/health';
import { Button, Dialog, Segmented } from '../../ui';
import { ReportSheet } from './ReportSheet';

const RANGES = [
  { key: '30', label: '30 ngày' },
  { key: '90', label: '90 ngày' },
  { key: '180', label: '6 tháng' },
] as const;
type Range = (typeof RANGES)[number]['key'];

/** Xem trước báo cáo sức khỏe rồi in hoặc lưu PDF bằng hộp thoại in của trình duyệt. */
export function ReportDialog({ profile, onClose }: { profile: HealthProfile; onClose: () => void }) {
  const [range, setRange] = useState<Range>('30');
  const [loaded, setLoaded] = useState<{ range: Range; report: HealthReport } | null>(null);
  const [error, setError] = useState('');

  useEffect(() => {
    let stale = false;
    healthApi<HealthReport>(`/profiles/${profile.id}/report?days=${range}`)
      .then((report) => {
        if (stale) return;
        setLoaded({ range, report });
        setError('');
      })
      .catch((e) => !stale && setError(errorText(e)));
    return () => {
      stale = true;
    };
  }, [profile.id, range]);

  const print = () => {
    // Trình duyệt lấy tiêu đề trang làm tên file PDF; không ghi tên người vào tên file
    const title = document.title;
    document.title = `bao-cao-suc-khoe-${new Date().toLocaleDateString('sv')}`;
    window.print();
    document.title = title;
  };

  const report = loaded?.range === range ? loaded.report : null;
  return (
    <Dialog title="Báo cáo sức khỏe" size="lg" onClose={onClose}>
      <p className="mt-1 text-[0.8125rem] text-muted">
        In ra hoặc lưu PDF để mang đi khám. Báo cáo chứa thông tin riêng tư, hãy cẩn thận khi gửi cho người khác.
      </p>
      <div className="mt-4 flex flex-wrap items-center justify-between gap-3">
        <Segmented label="Khoảng thời gian" options={RANGES} value={range} onChange={setRange} />
        <div className="flex gap-2">
          <Button onClick={onClose}>Đóng</Button>
          <Button variant="primary" disabled={!report} onClick={print}>
            <Printer size={16} /> In hoặc lưu PDF
          </Button>
        </div>
      </div>
      {error && (
        <p role="alert" className="mt-4 text-sm text-danger">
          {error}
        </p>
      )}
      {!report && !error && <p className="mt-4 text-sm text-muted">Đang lập báo cáo...</p>}
      {report && (
        <>
          <div className="mt-4 overflow-x-auto rounded-xl bg-white p-4 sm:p-8" tabIndex={0} aria-label="Xem trước báo cáo">
            <ReportSheet report={report} />
          </div>
          {/* Bản dùng để in nằm ngoài hộp thoại, để trình duyệt chia trang được */}
          {createPortal(
            <div className="print-only" aria-hidden="true">
              <ReportSheet report={report} />
            </div>,
            document.body
          )}
        </>
      )}
    </Dialog>
  );
}
