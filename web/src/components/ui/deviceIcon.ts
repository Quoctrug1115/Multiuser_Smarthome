import { AirVent, Fan, Lightbulb, Plug, Thermometer } from 'lucide-react';
import type { LucideIcon } from 'lucide-react';

const ICONS: Record<string, LucideIcon> = {
  light: Lightbulb,
  fan: Fan,
  ac: AirVent,
  sensor: Thermometer,
};

/** Biểu tượng theo loại thiết bị; loại lạ dùng hình ổ cắm. */
export function deviceIcon(type: string): LucideIcon {
  return ICONS[type.toLowerCase()] ?? Plug;
}
