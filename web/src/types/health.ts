export type HealthKind =
  | 'blood_pressure'
  | 'heart_rate'
  | 'spo2'
  | 'temperature'
  | 'skin_temperature'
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
  source: 'manual' | 'esp32' | 'simulated' | 'document';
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
  /** Số lần uống thuốc đã đến giờ mà chưa xác nhận. */
  waiting_doses: number;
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

export interface Medication {
  id: string;
  name: string;
  dose: string | null;
  note: string | null;
  /** Giờ uống "HH:MM" theo giờ Việt Nam. */
  times: string[];
  /** Bit 0 là thứ Hai, bit 6 là Chủ nhật. */
  days: number;
  light_device_id: string | null;
  is_active: boolean;
  /** Số viên còn lại, null là không theo dõi. */
  stock: number | null;
  per_dose: number;
  /** Ngày cuối cùng còn đủ thuốc; null khi không đủ một lần uống hoặc đủ hơn một năm. */
  covered_until: string | null;
  is_low: boolean;
}

/** Một lần uống trong ngày. */
export interface Dose {
  medication_id: string;
  name: string;
  dose: string | null;
  note: string | null;
  due_at: string;
  /** upcoming: chưa tới giờ, due: đến giờ, late: quá giờ chưa xác nhận. */
  status: 'upcoming' | 'due' | 'late' | 'taken' | 'skipped';
  marked_at: string | null;
  marked_by: string | null;
}

export interface CareSettings {
  chip_id: string;
  motion_enabled: boolean;
  motion_hours: number;
  /** "HH:MM" giờ Việt Nam; "24:00" là hết ngày. */
  active_from: string;
  active_to: string;
  climate_enabled: boolean;
  max_temperature: number;
  max_humidity: number;
}

interface ReportStats {
  min: number;
  max: number;
  avg: number;
}

export interface ReportKind {
  kind: HealthKind;
  limits: HealthLimits | null;
  stats: ReportStats;
  /** Số dưới của huyết áp. */
  stats2: ReportStats | null;
  notice: number;
  urgent: number;
  /** Mới nhất trước. */
  readings: Pick<HealthReading, 'measured_at' | 'value' | 'value2' | 'source' | 'level'>[];
}

/** Một tờ giấy khám đã quét bằng app; ảnh tải riêng. */
export interface HealthDocument {
  id: string;
  /** "YYYY-MM-DD" */
  examined_on: string;
  place: string | null;
  conclusion: string | null;
  readings: { kind: HealthKind; value: number; value2?: number }[];
}

/** Lịch tái khám. */
export interface Appointment {
  id: string;
  /** "YYYY-MM-DD" */
  due_on: string;
  /** "HH:MM", null khi giấy hẹn chỉ ghi ngày. */
  due_time: string | null;
  place: string | null;
  note: string | null;
  done: boolean;
}

/** Báo cáo để in ra mang đi khám. Không có số giả lập. */
export interface HealthReport {
  from: string;
  to: string;
  profile: Pick<HealthProfile, 'full_name' | 'birth_date' | 'age' | 'sex' | 'height_cm' | 'conditions'>;
  kinds: ReportKind[];
  medications: {
    id: string;
    name: string;
    dose: string | null;
    note: string | null;
    times: string[] | null;
    days: number;
    is_active: boolean;
    due: number;
    taken: number;
    skipped: number;
    missed: number;
  }[];
  documents: HealthDocument[];
}

/** Một lần đo bằng cảm biến trên ESP32. Kết quả chỉ được lưu khi người dùng bấm lưu. */
export interface Measurement {
  phase: 'connecting' | 'waiting_finger' | 'measuring' | 'done' | 'failed';
  progress: number;
  simulated: boolean;
  error: string | null;
  values: { kind: HealthKind; value: number }[];
}

/** Theo dõi bằng cảm biến trong nhà của một hồ sơ. */
export interface CareInfo {
  settings: CareSettings | null;
  /** null khi máy chủ chưa nhận được số liệu nào từ cảm biến đã chọn. */
  latest: {
    last_seen: string;
    last_motion: string | null;
    has_motion: boolean;
    temperature: number | null;
    humidity: number | null;
  } | null;
  chips: { chip_id: string; rooms: string }[];
}

type HealthAverage = Pick<HealthReading, 'value' | 'value2'> & { days: number };

/** Tuần này so với mức thường ngày (4 tuần trước đó) của chính người đó. */
export interface HealthTrend {
  kind: HealthKind;
  direction: 'higher' | 'lower' | 'steady' | 'not_enough';
  recent: HealthAverage | null;
  usual: HealthAverage | null;
}
