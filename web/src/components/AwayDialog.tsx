import { useState } from 'react';
import type { FormEvent } from 'react';
import { useScenes } from '../hooks/useScenes';
import type { AwayState, Device, Room } from '../types/smarthome';
import { api, errorText } from '../utils/api';
import { lightsOf } from '../utils/away';
import { FormFooter } from './tabs/health/FormFooter';
import { Dialog, Field } from './ui';

interface AwayDialogProps {
  away: AwayState;
  devices: Device[];
  rooms: Room[];
  onClose: () => void;
  onSaved: (away: AwayState) => void;
}

export function AwayDialog({ away, devices, rooms, onClose, onSaved }: AwayDialogProps) {
  const lights = lightsOf(devices);
  const { scenes } = useScenes(true);
  const [picked, setPicked] = useState(away.settings.lights);
  // Đèn đã bị xóa khỏi nhà thì bỏ qua. Lọc lúc dùng, vì danh sách thiết bị có thể về sau khi mở hộp này
  const chosen = devices.length ? picked.filter((id) => lights.some((d) => d.id === id)) : picked;
  const [from, setFrom] = useState(away.settings.lights_from);
  const [to, setTo] = useState(away.settings.lights_to);
  const [sceneId, setSceneId] = useState(away.settings.scene_id ?? '');
  const [error, setError] = useState('');
  const [saving, setSaving] = useState(false);

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    setSaving(true);
    setError('');
    try {
      onSaved(
        await api<AwayState>('/away/settings', 'PUT', {
          lights: chosen,
          lights_from: from,
          lights_to: to,
          scene_id: sceneId || null,
        })
      );
    } catch (err) {
      setError(errorText(err));
      setSaving(false);
    }
  };

  return (
    <Dialog title="Cài đặt vắng nhà" onClose={onClose}>
      <form onSubmit={submit} className="mt-4 space-y-4">
        <Field label="Khi bật thì chạy kịch bản">
          <select value={sceneId} onChange={(e) => setSceneId(e.target.value)} className="field">
            <option value="">Không chạy kịch bản nào</option>
            {scenes.map((s) => (
              <option key={s.id} value={s.id}>
                {s.name}
              </option>
            ))}
          </select>
        </Field>

        <fieldset>
          <legend className="text-[0.8125rem] font-medium text-muted">Đèn bật tắt như có người ở</legend>
          {lights.length === 0 ? (
            <p className="mt-1 text-sm">Nhà chưa có đèn nào.</p>
          ) : (
            lights.map((d) => (
              <label key={d.id} className="flex min-h-10 items-center gap-3 text-sm font-medium">
                <input
                  type="checkbox"
                  checked={chosen.includes(d.id)}
                  onChange={(e) => {
                    const { checked } = e.target;
                    setPicked((prev) => (checked ? [...prev, d.id] : prev.filter((id) => id !== d.id)));
                  }}
                  className="size-5 shrink-0 accent-(--accent)"
                />
                {[d.name, rooms.find((r) => r.id === d.room_id)?.name].filter(Boolean).join(', ')}
              </label>
            ))
          )}
        </fieldset>

        {chosen.length > 0 && (
          <div className="grid gap-3 min-[400px]:grid-cols-2">
            <Field label="Bật từ">
              <input type="time" required value={from} onChange={(e) => setFrom(e.target.value)} className="field" />
            </Field>
            <Field label="Tắt lúc">
              <input type="time" required value={to} onChange={(e) => setTo(e.target.value)} className="field" />
            </Field>
          </div>
        )}

        <div className="space-y-2 text-[0.8125rem] text-muted">
          <p>
            Giờ bật tắt đèn mỗi ngày lệch đi một chút. App bắt đầu canh sau {away.grace_minutes} phút để kịp ra khỏi
            nhà, và báo mỗi cảm biến tối đa 15 phút một lần.
          </p>
          <p>
            Theo dõi người thân bằng cảm biến vẫn chạy khi vắng nhà. Đây là lớp báo thêm, không thay cho hệ thống chống
            trộm.
          </p>
        </div>
        <FormFooter error={error} saving={saving} submitLabel="Lưu cài đặt" onClose={onClose} />
      </form>
    </Dialog>
  );
}
