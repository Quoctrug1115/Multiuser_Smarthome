import React, { useEffect, useMemo, useState } from 'react';
import { Plus, Trash2 } from 'lucide-react';
import type { AutomationRule, Device } from '../../types/smarthome';
import { API_BASE, getAuthHeaders } from '../../utils/api';
import { Button, Dialog, EmptyState, Field, PageHeader, Panel, Switch } from '../ui';

interface AutomationsTabProps {
  automations: AutomationRule[];
  setAutomations: React.Dispatch<React.SetStateAction<AutomationRule[]>>;
  devices?: Device[];
  isOwnerOrAdmin: boolean;
  appendLog: (msg: string) => void;
  onRefresh: () => Promise<void>;
}

const SENSOR_OPTIONS = [
  { label: 'Nhiệt độ', key: 'temperature', defaultOp: '>', defaultVal: '30' },
  { label: 'Độ ẩm', key: 'humidity', defaultOp: '>', defaultVal: '80' },
  { label: 'Ánh sáng', key: 'lux', defaultOp: '<', defaultVal: '300' },
  { label: 'Chuyển động', key: 'motion', defaultOp: '==', defaultVal: '1' },
];
const TIME_LABEL = 'Giờ trong ngày';

const OPERATOR_OPTIONS = ['>', '<', '>=', '<=', '=='];

export function AutomationsTab({
  automations,
  setAutomations,
  devices: propDevices,
  isOwnerOrAdmin,
  appendLog,
  onRefresh,
}: AutomationsTabProps) {
  const [fetchedDevices, setFetchedDevices] = useState<Device[]>([]);
  const [isModalOpen, setIsModalOpen] = useState(false);
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [formError, setFormError] = useState('');

  // State form giống hệt dialog TẠO KỊCH BẢN TỰ ĐỘNG trên Mobile
  const [newAutoName, setNewAutoName] = useState('');
  const [sensorLabel, setSensorLabel] = useState('Nhiệt độ');
  const [operator, setOperator] = useState('>');
  const [threshold, setThreshold] = useState('30');
  const [selectedDeviceId, setSelectedDeviceId] = useState('');
  const [actionCmd, setActionCmd] = useState<'ON' | 'OFF'>('ON');

  const [timeOfDay, setTimeOfDay] = useState('23:00');
  const isTimeRule = sensorLabel === TIME_LABEL;

  const [newAutoCondition, setNewAutoCondition] = useState('Nhiệt độ > 30');
  const [newAutoAction, setNewAutoAction] = useState('');

  // Tự tải danh sách thiết bị nếu component cha chưa truyền prop devices
  useEffect(() => {
    if (propDevices && propDevices.length > 0) return;
    let active = true;
    fetch(`${API_BASE}/devices`, { headers: getAuthHeaders() })
      .then((res) => (res.ok ? res.json() : []))
      .then((data) => {
        if (!active) return;
        const list = Array.isArray(data) ? data : data?.data || [];
        setFetchedDevices(list);
      })
      .catch(() => {});
    return () => {
      active = false;
    };
  }, [propDevices]);

  const allDevices = propDevices && propDevices.length > 0 ? propDevices : fetchedDevices;

  // Lọc thiết bị chấp hành (loại bỏ cảm biến thuần túy)
  const actuatorDevices = useMemo(() => {
    const filtered = allDevices.filter((d) => {
      const type = String(d.device_type || '').toLowerCase();
      const name = String(d.name || '').toLowerCase();
      return (
        type !== 'sensor' &&
        !name.includes('cảm biến') &&
        !name.includes('dht22')
      );
    });
    return filtered.length > 0 ? filtered : allDevices;
  }, [allDevices]);

  const selectedDevice = useMemo(
    () =>
      actuatorDevices.find((d) => String(d.id) === String(selectedDeviceId)) ||
      actuatorDevices[0],
    [actuatorDevices, selectedDeviceId]
  );

  // Chọn thiết bị mặc định khi có danh sách thiết bị
  useEffect(() => {
    if (!selectedDeviceId && actuatorDevices.length > 0) {
      setSelectedDeviceId(String(actuatorDevices[0].id));
    }
  }, [actuatorDevices, selectedDeviceId]);

  // Tự động cập nhật chuỗi Điều kiện kích hoạt (IF)
  useEffect(() => {
    setNewAutoCondition(
      isTimeRule ? `Thời gian đạt ${timeOfDay}` : `${sensorLabel} ${operator} ${threshold}`.trim()
    );
  }, [isTimeRule, timeOfDay, sensorLabel, operator, threshold]);

  // Tự động cập nhật chuỗi Hành động thực thi (THEN)
  useEffect(() => {
    const targetName = selectedDevice?.name || 'Thiết bị';
    const verb = actionCmd === 'ON' ? 'Bật' : 'Tắt';
    setNewAutoAction(`${verb} ${targetName} (${actionCmd})`);
  }, [selectedDevice, actionCmd]);

  const findDeviceByKeyword = (keywords: string[]) => {
    return (
      actuatorDevices.find((d) => {
        const name = String(d.name || '').toLowerCase();
        const type = String(d.device_type || '').toLowerCase();
        return keywords.some((kw) => name.includes(kw) || type.includes(kw));
      }) || actuatorDevices[0]
    );
  };

  // 3 mẫu kích hoạt nhanh Wokwi giống Mobile
  const applyWokwiPreset = (preset: 'HOT_FAN' | 'DARK_LIGHT' | 'PIR_LIGHT') => {
    if (preset === 'HOT_FAN') {
      const fan = findDeviceByKeyword(['quạt', 'fan']);
      setNewAutoName('Tự động làm mát khi nóng');
      setSensorLabel('Nhiệt độ');
      setOperator('>');
      setThreshold('30');
      if (fan) setSelectedDeviceId(String(fan.id));
      setActionCmd('ON');
    } else if (preset === 'DARK_LIGHT') {
      const light = findDeviceByKeyword(['đèn', 'light', 'led']);
      setNewAutoName('Bật đèn khi trời tối');
      setSensorLabel('Ánh sáng');
      setOperator('<');
      setThreshold('300');
      if (light) setSelectedDeviceId(String(light.id));
      setActionCmd('ON');
    } else if (preset === 'PIR_LIGHT') {
      const light = findDeviceByKeyword(['đèn', 'light', 'led']);
      setNewAutoName('Cảnh báo chuyển động PIR');
      setSensorLabel('Chuyển động');
      setOperator('==');
      setThreshold('1');
      if (light) setSelectedDeviceId(String(light.id));
      setActionCmd('ON');
    }
  };

  const openCreateModal = () => {
    setNewAutoName('');
    setSensorLabel('Nhiệt độ');
    setOperator('>');
    setThreshold('30');
    setActionCmd('ON');
    setFormError('');
    if (actuatorDevices.length > 0) {
      setSelectedDeviceId(String(actuatorDevices[0].id));
    }
    setIsModalOpen(true);
  };

  const handleCreateAutomation = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!newAutoName.trim() || !newAutoCondition.trim() || !newAutoAction.trim()) {
      return;
    }

    setIsSubmitting(true);
    setFormError('');
    try {
      const res = await fetch(`${API_BASE}/automations`, {
        method: 'POST',
        headers: getAuthHeaders(),
        body: JSON.stringify({
          name: newAutoName.trim(),
          condition_text: newAutoCondition.trim(),
          action_text: newAutoAction.trim(),
        }),
      });

      if (res.ok) {
        appendLog(`Đã tạo kịch bản "${newAutoName.trim()}".`);
        setNewAutoName('');
        setIsModalOpen(false);
        await onRefresh();
      } else {
        const data = await res.json().catch(() => ({}));
        setFormError(data.error || 'Không thể lưu kịch bản');
      }
    } catch {
      setFormError('Không thể kết nối tới máy chủ Backend.');
    } finally {
      setIsSubmitting(false);
    }
  };

  const handleToggleAutomation = async (rule: AutomationRule) => {
    const next = !rule.is_active;
    setAutomations((prev) =>
      prev.map((a) => (a.id === rule.id ? { ...a, is_active: next } : a))
    );
    await fetch(`${API_BASE}/automations/${rule.id}/toggle`, {
      method: 'POST',
      headers: getAuthHeaders(),
      body: JSON.stringify({ is_active: next }),
    });
  };

  const handleDeleteAutomation = async (rule: AutomationRule) => {
    if (!confirm(`Xóa kịch bản "${rule.name}"?`)) return;
    const res = await fetch(`${API_BASE}/automations/${rule.id}`, {
      method: 'DELETE',
      headers: getAuthHeaders(),
    });
    if (res.ok) {
      appendLog(`Đã xóa kịch bản "${rule.name}".`);
      await onRefresh();
    }
  };

  return (
    <>
      <PageHeader
        title="Kịch bản tự động hóa (IF - THEN)"
        hint="Tự động điều khiển thiết bị theo giờ hoặc theo ngưỡng cảm biến nhiệt độ, độ ẩm, ánh sáng và chuyển động."
      >
        {isOwnerOrAdmin && (
          <Button variant="primary" onClick={openCreateModal}>
            <Plus size={16} /> Thêm luật
          </Button>
        )}
      </PageHeader>

      {automations.length === 0 ? (
        <EmptyState>Chưa có kịch bản tự động hóa nào trong ngôi nhà của bạn.</EmptyState>
      ) : (
        <Panel className="divide-y divide-line">
          {automations.map((rule) => (
            <div
              key={rule.id}
              className="flex flex-wrap items-center justify-between gap-x-6 gap-y-2 p-4 sm:px-5"
            >
              <div className="min-w-0 flex-1 basis-60">
                <h2 className="font-semibold">{rule.name}</h2>
                <p className="mt-0.5 text-muted">
                  IF <span className="font-medium text-ink">{rule.condition_text}</span> → THEN{' '}
                  <span className="font-medium text-ink">{rule.action_text}</span>
                </p>
              </div>
              <div className="ml-auto flex items-center gap-2">
                {isOwnerOrAdmin && (
                  <Button
                    variant="danger"
                    size="icon"
                    onClick={() => handleDeleteAutomation(rule)}
                    title="Xóa"
                    aria-label={`Xóa ${rule.name}`}
                  >
                    <Trash2 size={16} />
                  </Button>
                )}
                <Switch
                  checked={rule.is_active}
                  onChange={() => handleToggleAutomation(rule)}
                  label={rule.name}
                />
              </div>
            </div>
          ))}
        </Panel>
      )}

      {/* Hộp thoại tạo kịch bản (đồng bộ với mobile) */}
      {isModalOpen && (
        <Dialog title="Tạo kịch bản tự động" onClose={() => setIsModalOpen(false)}>
          <div className="mt-4">
            <div className="mb-2 text-[0.8125rem] text-muted">Mẫu kích hoạt nhanh Wokwi:</div>
            <div className="flex flex-wrap gap-2">
              <Button size="sm" onClick={() => applyWokwiPreset('HOT_FAN')}>
                Nóng &gt; 30°C → Bật Quạt
              </Button>
              <Button size="sm" onClick={() => applyWokwiPreset('DARK_LIGHT')}>
                Tối &lt; 300 lx → Bật Đèn
              </Button>
              <Button size="sm" onClick={() => applyWokwiPreset('PIR_LIGHT')}>
                Có chuyển động → Bật Đèn
              </Button>
            </div>
          </div>

          <form onSubmit={handleCreateAutomation} className="mt-5 space-y-4">
            <Field label="Tên kịch bản">
              <input
                type="text"
                required
                value={newAutoName}
                onChange={(e) => setNewAutoName(e.target.value)}
                placeholder="VD: Tự động làm mát khi nóng"
                className="field"
              />
            </Field>

            <div className="grid grid-cols-12 gap-3">
              <Field label="Theo" className="col-span-5">
                <select
                  value={sensorLabel}
                  onChange={(e) => {
                    const next = e.target.value;
                    setSensorLabel(next);
                    const found = SENSOR_OPTIONS.find((s) => s.label === next);
                    if (found) {
                      setOperator(found.defaultOp);
                      setThreshold(found.defaultVal);
                    }
                  }}
                  className="field"
                >
                  {SENSOR_OPTIONS.map((s) => (
                    <option key={s.key} value={s.label}>
                      {s.label}
                    </option>
                  ))}
                  <option value={TIME_LABEL}>{TIME_LABEL}</option>
                </select>
              </Field>
              {isTimeRule && (
                <Field label="Lúc (hằng ngày)" className="col-span-7">
                  <input
                    type="time"
                    required
                    value={timeOfDay}
                    onChange={(e) => setTimeOfDay(e.target.value)}
                    className="field"
                  />
                </Field>
              )}
              {!isTimeRule && (
                <>
                  <Field label="So sánh" className="col-span-3">
                    <select
                      value={operator}
                      onChange={(e) => setOperator(e.target.value)}
                      className="field"
                    >
                      {OPERATOR_OPTIONS.map((op) => (
                        <option key={op} value={op}>
                          {op}
                        </option>
                      ))}
                    </select>
                  </Field>
                  <Field label="Ngưỡng" className="col-span-4">
                    <input
                      type="number"
                      step="any"
                      required
                      value={threshold}
                      onChange={(e) => setThreshold(e.target.value)}
                      className="field"
                    />
                  </Field>
                </>
              )}
            </div>

            <div className="grid grid-cols-12 gap-3">
              <Field label="Thiết bị thực thi" className="col-span-8">
                <select
                  value={selectedDevice ? String(selectedDevice.id) : ''}
                  onChange={(e) => setSelectedDeviceId(e.target.value)}
                  className="field"
                >
                  {actuatorDevices.length === 0 ? (
                    <option value="">Chưa có thiết bị</option>
                  ) : (
                    actuatorDevices.map((dev) => (
                      <option key={dev.id} value={String(dev.id)}>
                        {dev.name}
                      </option>
                    ))
                  )}
                </select>
              </Field>
              <Field label="Lệnh" className="col-span-4">
                <select
                  value={actionCmd}
                  onChange={(e) => setActionCmd(e.target.value as 'ON' | 'OFF')}
                  className="field"
                >
                  <option value="ON">Bật</option>
                  <option value="OFF">Tắt</option>
                </select>
              </Field>
            </div>

            <Field label="Điều kiện kích hoạt (IF)">
              <input
                type="text"
                required
                value={newAutoCondition}
                onChange={(e) => setNewAutoCondition(e.target.value)}
                className="field"
              />
            </Field>
            <Field label="Hành động thực thi (THEN)">
              <input
                type="text"
                required
                value={newAutoAction}
                onChange={(e) => setNewAutoAction(e.target.value)}
                className="field"
              />
            </Field>

            {formError && (
              <div role="alert" className="rounded-2xl bg-danger-soft p-3 text-sm font-medium text-danger">
                {formError}
              </div>
            )}

            <div className="flex items-center justify-end gap-2 pt-2">
              <Button variant="ghost" onClick={() => setIsModalOpen(false)}>
                Hủy
              </Button>
              <Button type="submit" variant="primary" disabled={isSubmitting}>
                {isSubmitting ? 'Đang lưu...' : 'Lưu kịch bản'}
              </Button>
            </div>
          </form>
        </Dialog>
      )}
    </>
  );
}
