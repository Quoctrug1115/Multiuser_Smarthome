import type { HealthLevel } from '../../../types/health';
import { Badge } from '../../ui';

export function LevelBadge({ level }: { level: HealthLevel | null }) {
  if (level === 'urgent') return <Badge tone="danger">Mức khẩn</Badge>;
  if (level === 'notice') return <Badge tone="live">Cần chú ý</Badge>;
  if (level === 'normal') return <Badge tone="accent">Trong ngưỡng</Badge>;
  return <Badge>Chưa đặt ngưỡng</Badge>;
}
