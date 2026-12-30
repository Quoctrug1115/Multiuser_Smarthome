import { Play } from 'lucide-react';
import { useScenes } from '../hooks/useScenes';
import { describeScene } from '../utils/scenes';
import { Button, SectionHeader } from './ui';

/** Các nút kịch bản một chạm trên trang Tổng quan. Chưa có kịch bản thì không hiện. */
export function SceneBar({ enabled }: { enabled: boolean }) {
  const { scenes, run, runningId, message } = useScenes(enabled);
  if (scenes.length === 0) return null;
  return (
    <section>
      <SectionHeader className="mb-3" title="Kịch bản một chạm" />
      <div className="flex flex-wrap gap-2">
        {scenes.map((s) => (
          <Button key={s.id} title={describeScene(s)} disabled={runningId !== null} onClick={() => run(s)}>
            <Play size={16} aria-hidden="true" /> {s.name}
          </Button>
        ))}
      </div>
      <p role="status" className={message ? 'mt-2 text-sm text-muted' : 'sr-only'}>
        {message}
      </p>
    </section>
  );
}
