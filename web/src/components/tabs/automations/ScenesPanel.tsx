import { useState } from 'react';
import { Pencil, Play, Plus, Trash2 } from 'lucide-react';
import type { Device, Scene } from '../../../types/smarthome';
import { useScenes } from '../../../hooks/useScenes';
import { api, errorText } from '../../../utils/api';
import { SCENE_TEMPLATES, describeScene, draftFrom, draftOf } from '../../../utils/scenes';
import type { SceneDraft } from '../../../utils/scenes';
import { Button, Panel, SectionHeader } from '../../ui';
import { SceneDialog } from './SceneDialog';

interface ScenesPanelProps {
  devices: Device[];
  canEdit: boolean;
}

export function ScenesPanel({ devices, canEdit }: ScenesPanelProps) {
  const { scenes, reload, run, runningId, message } = useScenes(true);
  const [draft, setDraft] = useState<SceneDraft | null>(null);
  const [error, setError] = useState('');

  const remove = async (scene: Scene) => {
    if (!confirm(`Xóa kịch bản "${scene.name}"?`)) return;
    setError('');
    try {
      await api(`/scenes/${scene.id}`, 'DELETE');
      await reload();
    } catch (e) {
      setError(errorText(e));
    }
  };

  return (
    <section>
      <SectionHeader
        className="mb-3"
        title="Kịch bản một chạm"
        hint="Một nút bật hoặc tắt nhiều thiết bị cùng lúc."
      >
        {canEdit && scenes.length > 0 && (
          <Button size="sm" onClick={() => setDraft({ name: '', wanted: {} })}>
            <Plus size={16} /> Thêm kịch bản
          </Button>
        )}
      </SectionHeader>

      <Panel className="divide-y divide-line">
        {scenes.map((s) => (
          <div key={s.id} className="flex flex-wrap items-center gap-x-6 gap-y-2 p-4 sm:px-5">
            <div className="min-w-0 flex-1 basis-60">
              <h3 className="font-semibold">{s.name}</h3>
              <p className="mt-0.5 text-muted">{describeScene(s)}</p>
            </div>
            <div className="ml-auto flex items-center gap-2">
              {canEdit && (
                <>
                  <Button variant="danger" size="icon" aria-label={`Xóa ${s.name}`} title="Xóa" onClick={() => remove(s)}>
                    <Trash2 size={16} />
                  </Button>
                  <Button variant="ghost" size="icon" aria-label={`Sửa ${s.name}`} title="Sửa" onClick={() => setDraft(draftOf(s))}>
                    <Pencil size={16} />
                  </Button>
                </>
              )}
              <Button variant="primary" aria-label={`Chạy ${s.name}`} disabled={runningId !== null} onClick={() => run(s)}>
                <Play size={16} aria-hidden="true" /> {runningId === s.id ? 'Đang gửi...' : 'Chạy'}
              </Button>
            </div>
          </div>
        ))}
        {scenes.length === 0 && (
          <div className="p-4 sm:px-5">
            <p className="text-sm text-muted">
              {canEdit ? 'Chưa có kịch bản nào. Chọn một mẫu rồi sửa theo nhà bạn:' : 'Chủ nhà chưa tạo kịch bản nào.'}
            </p>
            {canEdit && (
              <div className="mt-3 flex flex-wrap gap-2">
                {SCENE_TEMPLATES.map((name) => (
                  <Button key={name} size="sm" onClick={() => setDraft(draftFrom(name, devices))}>
                    <Plus size={16} /> {name}
                  </Button>
                ))}
              </div>
            )}
          </div>
        )}
      </Panel>
      <p role="status" className={error || message ? `mt-2 text-sm ${error ? 'text-danger' : 'text-muted'}` : 'sr-only'}>
        {error || message}
      </p>

      {draft && (
        <SceneDialog
          draft={draft}
          devices={devices}
          onClose={() => setDraft(null)}
          onSaved={async () => {
            setDraft(null);
            await reload();
          }}
        />
      )}
    </section>
  );
}
