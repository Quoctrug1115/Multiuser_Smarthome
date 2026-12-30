import { useEffect, useState } from 'react';
import { CalendarPlus, ChevronRight } from 'lucide-react';
import type { Appointment, HealthDocument, HealthProfile } from '../../../types/health';
import { apiBlob } from '../../../utils/api';
import { errorText, formatDay, formatNumber, healthApi, kindInfo } from '../../../utils/health';
import { Button, Dialog, Panel, SectionHeader } from '../../ui';
import { AppointmentDialog } from './AppointmentDialog';
import { AppointmentList } from './AppointmentList';

const COLLAPSED = 3;

const readingsText = (d: HealthDocument) =>
  d.readings
    .map((r) => {
      const { label, unit } = kindInfo(r.kind);
      const low = r.value2 === undefined ? '' : `/${formatNumber(r.value2)}`;
      return `${label} ${formatNumber(r.value)}${low} ${unit}`;
    })
    .join(', ');

interface DocumentsPanelProps {
  profile: HealthProfile;
  version: number;
  onChanged: () => void;
  onReport: () => void;
}

/** Lịch tái khám và giấy khám đã quét bằng app. Đặt `key` theo hồ sơ để không lẫn giấy của người khác. */
export function DocumentsPanel({ profile, version, onChanged, onReport }: DocumentsPanelProps) {
  const [documents, setDocuments] = useState<HealthDocument[] | null>(null);
  const [appointments, setAppointments] = useState<Appointment[]>([]);
  const [editing, setEditing] = useState<Appointment | 'new' | null>(null);
  const [error, setError] = useState('');
  const [showAll, setShowAll] = useState(false);
  const [open, setOpen] = useState<HealthDocument | null>(null);
  const canEdit = profile.access !== 'view';

  useEffect(() => {
    let stale = false;
    Promise.all([
      healthApi<HealthDocument[]>(`/profiles/${profile.id}/documents`),
      healthApi<Appointment[]>(`/profiles/${profile.id}/appointments`),
    ])
      .then(([docs, visits]) => {
        if (stale) return;
        setDocuments(docs);
        setAppointments(visits);
        setError('');
      })
      .catch((e) => !stale && setError(errorText(e)));
    return () => {
      stale = true;
    };
  }, [profile.id, version]);

  const setDone = async (a: Appointment, done: boolean) => {
    try {
      await healthApi(`/appointments/${a.id}`, 'PUT', { ...a, done });
    } catch (e) {
      alert(errorText(e));
    }
    onChanged();
  };

  // Người chỉ xem mà chưa có gì thì không cần thấy mục trống
  if (!canEdit && !error && !documents?.length && !appointments.length) return null;
  return (
    <Panel className="p-5">
      <SectionHeader title="Giấy khám và lịch hẹn">
        {canEdit && (
          <Button onClick={() => setEditing('new')}>
            <CalendarPlus size={16} /> Thêm lịch hẹn
          </Button>
        )}
      </SectionHeader>
      {error && <p role="alert" className="mt-3 text-sm text-danger">{error}</p>}
      {!error && documents === null && <p className="mt-3 text-sm text-muted">Đang tải giấy khám...</p>}
      {appointments.length > 0 && (
        <AppointmentList
          appointments={appointments}
          canEdit={canEdit}
          onEdit={setEditing}
          onDone={setDone}
          onReport={onReport}
        />
      )}
      {documents?.length === 0 && canEdit && (
        <p className="mt-3 text-sm text-muted">
          Đi khám về, mở app trên điện thoại và chọn "Quét giấy khám" để lưu ảnh và đưa các chỉ số vào sổ.
        </p>
      )}
      {documents && documents.length > 0 && (
        <ul className="mt-3 divide-y divide-line border-t border-line">
          {(showAll ? documents : documents.slice(0, COLLAPSED)).map((d) => (
            <li key={d.id}>
              <button
                type="button"
                onClick={() => setOpen(d)}
                className="flex w-full items-center gap-3 py-3 text-left hover:text-accent"
              >
                <span className="min-w-0 flex-1">
                  <span className="block font-semibold">
                    {[formatDay(d.examined_on), d.place].filter(Boolean).join(', ')}
                  </span>
                  <span className="block text-[0.8125rem] text-muted">{readingsText(d) || 'Chỉ lưu ảnh'}</span>
                </span>
                <ChevronRight size={18} aria-hidden="true" />
              </button>
            </li>
          ))}
        </ul>
      )}
      {documents && documents.length > COLLAPSED && (
        <Button size="sm" variant="ghost" onClick={() => setShowAll(!showAll)}>
          {showAll ? 'Thu gọn' : `Xem đủ ${documents.length} lần khám`}
        </Button>
      )}
      {editing && (
        <AppointmentDialog
          profile={profile}
          appointment={editing === 'new' ? null : editing}
          onClose={() => setEditing(null)}
          onSaved={() => {
            setEditing(null);
            onChanged();
          }}
        />
      )}
      {open && (
        <DocumentDialog
          document={open}
          canEdit={canEdit}
          onClose={() => setOpen(null)}
          onDeleted={() => {
            setOpen(null);
            onChanged();
          }}
        />
      )}
    </Panel>
  );
}

interface DocumentDialogProps {
  document: HealthDocument;
  canEdit: boolean;
  onClose: () => void;
  onDeleted: () => void;
}

function DocumentDialog({ document: doc, canEdit, onClose, onDeleted }: DocumentDialogProps) {
  const [photo, setPhoto] = useState<{ url: string; name: string } | null>(null);
  const [error, setError] = useState('');

  useEffect(() => {
    let url = '';
    let stale = false;
    apiBlob(`/health/documents/${doc.id}/image`)
      .then((blob) => {
        if (stale) return;
        url = URL.createObjectURL(blob);
        const extension = blob.type === 'image/png' ? 'png' : 'jpg';
        setPhoto({ url, name: `giay-kham-${doc.examined_on}.${extension}` });
      })
      .catch((e) => !stale && setError(errorText(e)));
    return () => {
      stale = true;
      if (url) URL.revokeObjectURL(url);
    };
  }, [doc.id, doc.examined_on]);

  const remove = async () => {
    if (!confirm(`Xóa giấy khám ngày ${formatDay(doc.examined_on)}?\n\nẢnh và các chỉ số chép từ tờ giấy này sẽ mất vĩnh viễn.`))
      return;
    try {
      await healthApi(`/documents/${doc.id}`, 'DELETE');
      onDeleted();
    } catch (e) {
      setError(errorText(e));
    }
  };

  const values = readingsText(doc);
  return (
    <Dialog title={`Khám ngày ${formatDay(doc.examined_on)}`} size="lg" onClose={onClose}>
      {doc.place && <p className="mt-1 text-muted">{doc.place}</p>}
      {values && <p className="mt-3">{values}</p>}
      {doc.conclusion && <p className="mt-3 whitespace-pre-line">Kết luận: {doc.conclusion}</p>}
      {error && <p role="alert" className="mt-3 text-sm text-danger">{error}</p>}
      {!photo && !error && <p className="mt-3 text-sm text-muted">Đang tải ảnh...</p>}
      {photo && <img src={photo.url} alt="Ảnh chụp giấy khám" className="mt-4 w-full rounded-xl" />}
      <div className="mt-5 flex flex-wrap justify-end gap-2">
        {canEdit && (
          <Button variant="danger" onClick={remove}>
            Xóa
          </Button>
        )}
        {photo && (
          <a href={photo.url} download={photo.name} className="inline-flex min-h-10 items-center rounded-full border border-control px-4 text-sm font-semibold hover:border-accent">
            Tải ảnh
          </a>
        )}
        <Button onClick={onClose}>Đóng</Button>
      </div>
    </Dialog>
  );
}
