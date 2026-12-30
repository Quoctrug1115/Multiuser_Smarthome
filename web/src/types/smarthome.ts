export interface UserProfile {
  id: string;
  name: string;
  full_name?: string;
  email: string;
  role: string;
  owner_id?: string | null;
  /** Khách được điều khiển thiết bị đến lúc này. */
  expires_at?: string | null;
}

export interface ExcelUserPreviewItem {
  rowNumber: number;
  name: string;
  email: string;
  password: string;
  isDefaultPassword: boolean;
  role: 'Admin' | 'Member' | 'Guest';
  isValid: boolean;
  errorReason?: string;
}

export interface ExcelSpacePreviewItem {
  id: string;
  sheetName: string;
  rowNumber: number;
  kind: 'house' | 'room' | 'device';
  name: string;
  address?: string;
  houseName?: string;
  roomName?: string;
  floor?: number;
  deviceType?: string;
  mqttTopic?: string;
  isValid: boolean;
  errorReason?: string;
}

export interface House {
  id: string;
  name: string;
  address: string;
  owner_id?: string | null;
}

export interface Room {
  id: string;
  house_id: string;
  house_name?: string;
  name: string;
  floor: number;
}

export interface Device {
  id: string;
  name: string;
  device_type: string;
  mqtt_topic: string;
  room_id?: string | null;
  room_name?: string | null;
  is_on: boolean;
  is_online?: boolean;
  /** Công suất người dùng đã nhập (W), null là chưa nhập. */
  rated_watt?: number | null;
  /** Công suất đang dùng để tính điện (W). */
  power_watt?: number;
  /** false khi tài khoản Khách chưa được cấp quyền hoặc đã hết hạn. */
  can_control?: boolean;
}

export interface AutomationRule {
  id: string;
  name: string;
  condition_text: string;
  action_text: string;
  condition_type?: string;
  operator?: string;
  threshold?: number;
  action?: string;
  is_active: boolean;
}

/** Kịch bản một chạm: một nút bật/tắt nhiều thiết bị. */
export interface Scene {
  id: string;
  name: string;
  actions: { device_id: string; device: string; is_on: boolean }[];
}

/** Chế độ vắng nhà của cả hộ. */
export interface AwayState {
  is_on: boolean;
  started_at: string | null;
  started_by: string | null;
  grace_minutes: number;
  sensors: { rooms: string; status: 'ok' | 'offline' | 'no_motion' }[];
  settings: { lights: string[]; lights_from: string; lights_to: string; scene_id: string | null };
  /** Kịch bản vừa chạy khi bật. */
  scene_run: { name: string; sent: number; missed: string[] } | null;
}

export interface AiAlert {
  id: string;
  alert_type: string;
  title?: string;
  message: string;
  severity?: string;
  created_at: string;
}

export interface EnergyPoint {
  label: string;
  kwh: number;
  power_watt?: number;
}

export interface EnergyState {
  total_kwh: number;
  estimated_cost: number;
  /** Đơn giá của nhà (đ/kWh). */
  unit_price: number;
  peak_watt?: number;
  daily: EnergyPoint[];
}

/** Tiền điện tháng này so với hạn mức của nhà. */
export interface EnergyBudget {
  month: string;
  unit_price: number;
  default_unit_price: number;
  monthly_limit: number | null;
  used_kwh: number;
  used_cost: number;
  /** null khi chưa đủ dữ liệu. */
  forecast_cost: number | null;
  percent: number | null;
  status: 'none' | 'ok' | 'near' | 'over';
}

export interface SensorData {
  /** null khi cảm biến lỗi hoặc không có. */
  temperature: number | null;
  humidity: number | null;
  lux: number | null;
  motion: boolean;
}

export type ActiveTab = 'overview' | 'devices' | 'automations' | 'energy' | 'health' | 'ai' | 'activity' | 'accounts';

/** Một lần bật/tắt thiết bị đã được máy chủ ghi lại. */
export interface ActivityItem {
  id: string;
  device_id: string;
  device: string;
  room: string | null;
  is_on: boolean;
  source: 'app' | 'button' | 'automation' | 'scene' | 'ai' | 'away';
  person: string | null;
  rule: string | null;
  reason: string | null;
  created_at: string;
}