export type HealthKind =
  | 'blood_pressure'
  | 'heart_rate'
  | 'spo2'
  | 'temperature'
  | 'weight'
  | 'glucose';

export type HealthLevel = 'normal' | 'notice' | 'urgent';

export interface HealthReading {
  id: string;
  kind: HealthKind;
  value: number;
  /** Số dưới của huyết áp. */
  value2: number | null;
  note: string | null;
  source: string;
  measured_at: string;
  /** null khi chỉ số này chưa đặt ngưỡng. */
  level: HealthLevel | null;
}

export interface HealthProfile {
  id: string;
  full_name: string;
  birth_date: string;
  age: number;
  sex: 'male' | 'female' | 'other' | null;
  height_cm: number | null;
  conditions: string | null;
  emergency_name: string | null;
  emergency_phone: string | null;
  is_mine: boolean;
  has_account: boolean;
  /** view: chỉ xem, edit: nhập giúp, manage: toàn quyền. */
  access: 'view' | 'edit' | 'manage';
  open_alerts: number;
  latest: Partial<Record<HealthKind, HealthReading>>;
}

export interface HealthAlert {
  id: string;
  profile_id: string;
  profile_name: string;
  kind: string;
  severity: 'notice' | 'urgent';
  message: string;
  created_at: string;
  acked_at: string | null;
  acked_by: string | null;
}

/** Dưới `*_low` hoặc từ `*_high` trở lên là vượt ngưỡng. */
export interface HealthLimits {
  urgent_low: number | null;
  notice_low: number | null;
  notice_high: number | null;
  urgent_high: number | null;
  notice_high2: number | null;
  urgent_high2: number | null;
}

export interface HealthThreshold {
  kind: HealthKind;
  is_custom: boolean;
  limits: HealthLimits | null;
}
