import { useState } from 'react';
import type { FormEvent } from 'react';
import type { Device } from '../../../types/smarthome';
import { api, errorText } from '../../../utils/api';
import { switchable } from '../../../utils/scenes';
import type { SceneDraft } from '../../../utils/scenes';
import { Button, Dialog, Field, Segmented } from '../../ui';

const CHOICES = [
  { key: 'keep', label: 'Giữ nguyên' },
  { key: 'on', label: 'Bật' },
  { key: 'off', label: 'Tắt' },
] as const;

interface SceneDialogProps {
  draft: SceneDraft;
  devices: Device[];
  onClose: () => void;
  onSaved: () => Promise<void>;
}

export function SceneDialog({ draft, devices, onClose, onSaved }: SceneDialogProps) {
  const [name, setName] = useState(draft.name);
  const [wanted, setWanted] = useState(draft.wanted);
  const [error, setError] = useState('');
  const [isSaving, setIsSaving] = useState(false);
  const targets = switchable(devices);

  const choose = (id: string, choice: (typeof CHOICES)[number]['key']) => {
    const next = { ...wanted };
    if (choice === 'keep') delete next[id];
    else next[id] = choice === 'on';
    setWanted(next);
  };

  const save = async (e: FormEvent) => {
    e.preventDefault();
    const actions = targets
      .filter((d) => d.id in wanted)
      .map((d) => ({ device_id: d.id, is_on: wanted[d.id] }));
    if (actions.length === 0) {
      setError('Hãy chọn Bật hoặc Tắt cho ít nhất một thiết bị.');
      return;
    }
    setIsSaving(true);
    setError('');
    try {
      await api(draft.id ? `/scenes/${draft.id}` : '/scenes', draft.id ? 'PUT' : 'POST', { name, actions });
      await onSaved();
    } catch (err) {
      setError(errorText(err));
      setIsSaving(false);
    }
  };

  return (
    <Dialog title={draft.id ? 'Sửa kịch bản một chạm' : 'Tạo kịch bản một chạm'} onClose={onClose}>
      <form onSubmit={save} className="mt-4 space-y-4">
        <Field label="Tên kịch bản">
          <input
            type="text"
            required
            maxLength={60}
            value={name}
            onChange={(e) => setName(e.target.value)}
            placeholder="VD: Đi ngủ"
            className="field"
          />
        </Field>
        {targets.length === 0 ? (
          <p className="text-sm text-muted">Nhà chưa có thiết bị nào bật/tắt được.</p>
        ) : (
          <ul className="space-y-3">
            {targets.map((d) => (
              <li key={d.id} className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1.5">
                <span className="min-w-0 flex-1 basis-32 font-medium">{d.name}</span>
                <Segmented
                  label={d.name}
                  options={CHOICES}
                  value={d.id in wanted ? (wanted[d.id] ? 'on' : 'off') : 'keep'}
                  onChange={(choice) => choose(d.id, choice)}
                />
              </li>
            ))}
          </ul>
        )}
        {error && (
          <div role="alert" className="rounded-2xl bg-danger-soft p-3 text-sm font-medium text-danger">
            {error}
          </div>
        )}
        <div className="flex items-center justify-end gap-2 pt-2">
          <Button variant="ghost" onClick={onClose}>
            Hủy
          </Button>
          <Button type="submit" variant="primary" disabled={isSaving || targets.length === 0}>
            {isSaving ? 'Đang lưu...' : 'Lưu kịch bản'}
          </Button>
        </div>
      </form>
    </Dialog>
  );
}
