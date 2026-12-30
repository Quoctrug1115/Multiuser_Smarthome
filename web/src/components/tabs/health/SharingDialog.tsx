import { useEffect, useState } from 'react';
import type { FormEvent } from 'react';
import type { HealthProfile } from '../../../types/health';
import { errorText, healthApi } from '../../../utils/health';
import { Dialog } from '../../ui';
import { FormFooter } from './FormFooter';

interface Member {
  id: string;
  name: string;
  is_me: boolean;
}

type Permission = 'none' | 'view' | 'edit';

export function SharingDialog({ profile, onClose }: { profile: HealthProfile; onClose: () => void }) {
  const [members, setMembers] = useState<Member[] | null>(null);
  const [permissions, setPermissions] = useState<Record<string, Permission>>({});
  const [error, setError] = useState('');
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    Promise.all([
      healthApi<Member[]>('/members'),
      healthApi<{ user_id: string; can_edit: boolean }[]>(`/profiles/${profile.id}/viewers`),
    ])
      .then(([list, viewers]) => {
        setMembers(list.filter((m) => !m.is_me));
        setPermissions(Object.fromEntries(viewers.map((v) => [v.user_id, v.can_edit ? 'edit' : 'view'])));
      })
      .catch((e) => setError(errorText(e)));
  }, [profile.id]);

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (!members) return;
    setSaving(true);
    try {
      // Chỉ gửi người còn trong danh sách, để người đã rời nhà không chặn việc lưu
      const viewers = members
        .filter((m) => (permissions[m.id] ?? 'none') !== 'none')
        .map((m) => ({ user_id: m.id, can_edit: permissions[m.id] === 'edit' }));
      await healthApi(`/profiles/${profile.id}/viewers`, 'PUT', viewers);
      onClose();
    } catch (err) {
      setError(errorText(err));
      setSaving(false);
    }
  };

  return (
    <Dialog title={`Ai được xem hồ sơ của ${profile.full_name}`} onClose={onClose}>
      <p className="mt-1 text-[0.8125rem] text-muted">
        Người được chọn sẽ thấy mọi số đo, bệnh nền và nhận cảnh báo. Khách không bao giờ xem được.
        {!profile.has_account && ' Chủ nhà và Admin luôn xem được hồ sơ này.'}
      </p>
      <form onSubmit={submit} className="mt-4 space-y-4">
        {members === null && !error && <p className="text-sm text-muted">Đang tải danh sách thành viên...</p>}
        {members?.length === 0 && (
          <p className="text-sm text-muted">Trong nhà chưa có thành viên nào khác để chia sẻ.</p>
        )}
        {members && members.length > 0 && (
          <ul className="divide-y divide-line">
            {members.map((m) => (
              <li key={m.id} className="flex flex-wrap items-center justify-between gap-2 py-2.5">
                <span className="min-w-0 truncate font-medium">{m.name}</span>
                <select
                  aria-label={`Quyền của ${m.name}`}
                  value={permissions[m.id] ?? 'none'}
                  onChange={(e) => setPermissions({ ...permissions, [m.id]: e.target.value as Permission })}
                  className="field w-auto!"
                >
                  <option value="none">Không xem</option>
                  <option value="view">Chỉ xem</option>
                  <option value="edit">Xem và nhập giúp</option>
                </select>
              </li>
            ))}
          </ul>
        )}
        <FormFooter error={error} saving={saving || !members} submitLabel="Lưu chia sẻ" onClose={onClose} />
      </form>
    </Dialog>
  );
}
