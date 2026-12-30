import { useState } from 'react';
import type { FormEvent } from 'react';
import type { HealthProfile } from '../../../types/health';
import { errorText, formatNumber, healthApi, parseNumber } from '../../../utils/health';
import { Dialog, Field } from '../../ui';
import { FormFooter } from './FormFooter';

interface ProfileDialogProps {
  /** Có thì sửa hồ sơ này, không thì tạo mới. */
  profile?: HealthProfile;
  forSelf?: boolean;
  defaultName?: string;
  onClose: () => void;
  onSaved: (id: string) => void;
}

export function ProfileDialog({ profile, forSelf = false, defaultName = '', onClose, onSaved }: ProfileDialogProps) {
  const [form, setForm] = useState({
    full_name: profile?.full_name ?? defaultName,
    birth_date: profile?.birth_date ?? '',
    sex: profile?.sex ?? '',
    height: profile?.height_cm ? formatNumber(profile.height_cm) : '',
    conditions: profile?.conditions ?? '',
    emergency_name: profile?.emergency_name ?? '',
    emergency_phone: profile?.emergency_phone ?? '',
  });
  const [error, setError] = useState('');
  const [saving, setSaving] = useState(false);

  const bind = (key: keyof typeof form) => ({
    value: form[key],
    onChange: (e: { target: { value: string } }) => setForm({ ...form, [key]: e.target.value }),
    className: 'field',
  });

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    const { height, sex, ...rest } = form;
    const height_cm = parseNumber(height);
    if (Number.isNaN(height_cm)) return setError('Chiều cao phải là số, ví dụ 165');
    setSaving(true);
    try {
      const body = { ...rest, sex: sex || null, height_cm, for_self: forSelf };
      const saved = await healthApi<{ id: string }>(
        profile ? `/profiles/${profile.id}` : '/profiles',
        profile ? 'PUT' : 'POST',
        body
      );
      onSaved(saved.id);
    } catch (err) {
      setError(errorText(err));
      setSaving(false);
    }
  };

  const title = profile ? 'Sửa hồ sơ sức khỏe' : forSelf ? 'Tạo hồ sơ của tôi' : 'Thêm hồ sơ người thân';
  return (
    <Dialog title={title} onClose={onClose}>
      <p className="mt-1 text-[0.8125rem] text-muted">
        {profile?.is_mine || forSelf
          ? 'Chỉ mình bạn xem được, cho tới khi bạn chia sẻ với người khác.'
          : 'Dành cho người không có tài khoản, như ông bà hoặc trẻ nhỏ. Chủ nhà và Admin cùng quản lý hồ sơ này.'}
      </p>
      <form onSubmit={submit} className="mt-4 space-y-4">
        <Field label="Họ tên">
          <input type="text" required maxLength={100} {...bind('full_name')} />
        </Field>
        <div className="grid gap-4 sm:grid-cols-3">
          <Field label="Ngày sinh">
            <input type="date" required {...bind('birth_date')} />
          </Field>
          <Field label="Giới tính">
            <select {...bind('sex')}>
              <option value="">Không ghi</option>
              <option value="female">Nữ</option>
              <option value="male">Nam</option>
              <option value="other">Khác</option>
            </select>
          </Field>
          <Field label="Chiều cao (cm)">
            <input type="text" inputMode="decimal" {...bind('height')} />
          </Field>
        </div>
        <Field label="Bệnh nền, dị ứng, lưu ý">
          <textarea rows={3} maxLength={1000} {...bind('conditions')} />
        </Field>
        <div className="grid gap-4 sm:grid-cols-2">
          <Field label="Người liên hệ khẩn cấp">
            <input type="text" maxLength={100} {...bind('emergency_name')} />
          </Field>
          <Field label="Số điện thoại khẩn cấp">
            <input type="tel" maxLength={30} {...bind('emergency_phone')} />
          </Field>
        </div>
        <FormFooter error={error} saving={saving} submitLabel={profile ? 'Lưu hồ sơ' : 'Tạo hồ sơ'} onClose={onClose} />
      </form>
    </Dialog>
  );
}
