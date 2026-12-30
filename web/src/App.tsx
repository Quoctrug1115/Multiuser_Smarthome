import { useCallback, useEffect, useLayoutEffect, useState } from 'react';
import { Pill, TriangleAlert } from 'lucide-react';
import { AuthScreen } from './components/AuthScreen';
import { SosOverlay } from './components/SosOverlay';
import { EnergyAnalyticsPanel, type EnergyPeriod } from './components/EnergyAnalyticsPanel';
import { Sidebar } from './components/layout/Sidebar';
import { TopHeader } from './components/layout/TopHeader';
import { ActivityTab } from './components/tabs/ActivityTab';
import { AccountsTab } from './components/tabs/AccountsTab';
import { AiAlertsTab } from './components/tabs/AiAlertsTab';
import { AutomationsTab } from './components/tabs/AutomationsTab';
import { DevicesTab } from './components/tabs/DevicesTab';
import { HealthTab } from './components/tabs/HealthTab';
import { OverviewTab } from './components/tabs/OverviewTab';
import { Button, Panel } from './components/ui';
import { AuthProvider, useAuth } from './context/AuthContext';
import { useHealthData } from './hooks/useHealthData';
import { useSmartHomeSocket } from './hooks/useSmartHomeSocket';
import { useSos } from './hooks/useSos';
import type {
  ActiveTab,
  AiAlert,
  AutomationRule,
  Device,
  EnergyPoint,
  EnergyState,
  House,
  Room,
  SensorData,
  UserProfile,
} from './types/smarthome';
import { API_BASE, getAuthHeaders } from './utils/api';

function SmartHomeWorkspace() {
  const { currentUser, isOwnerOrAdmin, syncUserProfile, logout } = useAuth();

  // ==================== UI & NAVIGATION STATE ====================
  const [activeTab, setActiveTab] = useState<ActiveTab>('overview');
  const [isDark, setIsDark] = useState(true);
  const [isMenuOpen, setIsMenuOpen] = useState(false);
  const closeMenu = useCallback(() => setIsMenuOpen(false), []);

  // Chạy trước khi biểu đồ vẽ lại, để biểu đồ đọc đúng màu của giao diện mới
  useLayoutEffect(() => {
    document.documentElement.dataset.theme = isDark ? 'dark' : 'light';
  }, [isDark]);

  // Chế độ tivi: phóng to chữ và nút để đọc được từ xa, nhớ lại cho lần mở sau
  const [isTvMode, setIsTvMode] = useState(() => localStorage.getItem('smarthome_tv') === '1');
  useLayoutEffect(() => {
    document.documentElement.toggleAttribute('data-tv', isTvMode);
    localStorage.setItem('smarthome_tv', isTvMode ? '1' : '0');
  }, [isTvMode]);

  const [systemLogs, setSystemLogs] = useState<string[]>([
    'SYSTEM: Khởi động giao diện quản trị SmartHome IoT.',
  ]);

  // ==================== DOMAIN DATA STATE ====================
  const [houses, setHouses] = useState<House[]>([]);
  const [rooms, setRooms] = useState<Room[]>([]);
  const [devices, setDevices] = useState<Device[]>([]);
  const [automations, setAutomations] = useState<AutomationRule[]>([]);
  const [aiAlerts, setAiAlerts] = useState<AiAlert[]>([]);
  const [usersList, setUsersList] = useState<UserProfile[]>([]);
  const [sensorData, setSensorData] = useState<SensorData | null>(null);

  const [energyPeriod, setEnergyPeriod] = useState<EnergyPeriod>('week');
  const [energyData, setEnergyData] = useState<EnergyState>({
    total_kwh: 0,
    estimated_cost: 0,
    unit_price: 0,
    peak_watt: 0,
    daily: [],
  });

  // Sổ sức khỏe: Khách không được dùng
  const canUseHealth = !!currentUser && currentUser.role.trim().toLowerCase() !== 'guest';
  const [healthVersion, setHealthVersion] = useState(0);
  const refreshHealth = useCallback(() => setHealthVersion((v) => v + 1), []);
  const health = useHealthData(canUseHealth ? currentUser.id : null, healthVersion);
  const [awayVersion, setAwayVersion] = useState(0);
  const refreshAway = useCallback(() => setAwayVersion((v) => v + 1), []);
  const sos = useSos(canUseHealth ? currentUser.id : null);
  const openHealthAlerts = health.alerts.filter((a) => !a.acked_at);

  // Chỉ nhắc thuốc của mình và của người không có tài khoản; người khác đã tự được nhắc
  const isDoseWaiting = !!health.profiles?.some(
    (p) => p.waiting_doses > 0 && (p.is_mine || (!p.has_account && p.access !== 'view'))
  );

  const appendLog = (msg: string) => {
    const time = new Date().toLocaleTimeString('vi-VN', { hour12: false });
    setSystemLogs((prev) => [`[${time}] ${msg}`, ...prev].slice(0, 40));
  };

  // ==================== LOGOUT HANDLER ====================
  const handleLogout = () => {
    logout();
    setUsersList([]);
    setHouses([]);
    setRooms([]);
    setDevices([]);
    setAutomations([]);
    setAiAlerts([]);
    setSensorData(null);
    setEnergyData({ total_kwh: 0, estimated_cost: 0, unit_price: 0, peak_watt: 0, daily: [] });
    setActiveTab('overview');
    setSystemLogs(['SYSTEM: Đã đăng xuất khỏi phiên làm việc.']);
  };

  // ==================== FETCH ALL DATABASE DATA ====================
  const fetchAllDatabaseData = async (periodOverride?: EnergyPeriod) => {
    const token = localStorage.getItem('token');
    if (!token) return;

    const headers = getAuthHeaders();
    const activePeriod = periodOverride || energyPeriod;

    try {
      const [meRes, housesRes, roomsRes, devicesRes, autoRes, energyRes, aiRes] =
        await Promise.all([
          fetch(`${API_BASE}/auth/me`, { headers }).catch(() => null),
          fetch(`${API_BASE}/houses`, { headers }).catch(() => null),
          fetch(`${API_BASE}/rooms`, { headers }).catch(() => null),
          fetch(`${API_BASE}/devices`, { headers }).catch(() => null),
          fetch(`${API_BASE}/automations`, { headers }).catch(() => null),
          fetch(`${API_BASE}/energy/analytics?period=${activePeriod}`, { headers }).catch(
            () => null
          ),
          fetch(`${API_BASE}/ai/alerts`, { headers }).catch(() => null),
        ]);

      if (meRes && meRes.status === 401) {
        handleLogout();
        return;
      }

      let effectiveRole = currentUser?.role || 'Member';
      if (meRes && meRes.ok) {
        const meData = await meRes.json();
        if (meData?.role) {
          effectiveRole = meData.role;
          syncUserProfile(meData);
        }
      }

      if (housesRes && housesRes.ok) {
        const data = await housesRes.json();
        setHouses(Array.isArray(data) ? data : []);
      }

      if (roomsRes && roomsRes.ok) {
        const data = await roomsRes.json();
        setRooms(Array.isArray(data) ? data : []);
      }

      if (devicesRes && devicesRes.ok) {
        const data = await devicesRes.json();
        setDevices(Array.isArray(data) ? data : []);
      }

      if (autoRes && autoRes.ok) {
        const data = await autoRes.json();
        setAutomations(Array.isArray(data) ? data : []);
      }

      if (energyRes && energyRes.ok) {
        const data = await energyRes.json();
        const totalKwh = Number(data?.total_kwh ?? 0);
        const dailyRaw = Array.isArray(data?.daily)
          ? data.daily
          : Array.isArray(data?.chart_data)
          ? data.chart_data
          : [];
        const normalizedDaily: EnergyPoint[] = dailyRaw.map(
          (item: Record<string, unknown>, idx: number) => ({
            label: String(item.label ?? item.day ?? `N${idx + 1}`),
            kwh: Number(item.kwh ?? item.value ?? 0),
            power_watt: Number(item.power_watt ?? 0),
          })
        );

        setEnergyData({
          total_kwh: totalKwh,
          estimated_cost: Number(data?.estimated_cost ?? 0),
          unit_price: Number(data?.unit_price ?? 0),
          peak_watt: Number(data?.peak_watt ?? 0),
          daily: normalizedDaily,
        });
      }

      if (aiRes && aiRes.ok) {
        const data = await aiRes.json();
        setAiAlerts(Array.isArray(data) ? data : []);
      }

      const roleLower = effectiveRole.trim().toLowerCase();
      if (roleLower === 'owner' || roleLower === 'admin') {
        const usersRes = await fetch(`${API_BASE}/users`, { headers }).catch(() => null);
        if (usersRes && usersRes.ok) {
          const uData = await usersRes.json();
          setUsersList(Array.isArray(uData) ? uData : []);
        }
      } else {
        setUsersList([]);
      }
    } catch (err) {
      console.error('Fetch error:', err);
    }
  };

  useEffect(() => {
    if (!currentUser) return;
    fetchAllDatabaseData();
    const interval = setInterval(() => fetchAllDatabaseData(), 15000);
    return () => clearInterval(interval);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [currentUser?.id, energyPeriod]);

  // ==================== WEBSOCKET REALTIME ====================
  useSmartHomeSocket({
    currentUser,
    setSensorData,
    setDevices,
    setAiAlerts,
    onHealthChange: refreshHealth,
    onSosChange: sos.refresh,
    onAwayChange: refreshAway,
    appendLog,
  });

  // ==================== SHARED DEVICE TOGGLE ====================
  const handleToggleDevice = async (device: Device) => {
    const nextState = !device.is_on;
    setDevices((prev) =>
      prev.map((d) => (d.id === device.id ? { ...d, is_on: nextState } : d))
    );

    const res = await fetch(`${API_BASE}/devices/${device.id}/control`, {
      method: 'POST',
      headers: getAuthHeaders(),
      body: JSON.stringify({ is_on: nextState, action: nextState ? 'ON' : 'OFF' }),
    });

    if (res.ok) {
      appendLog(`MQTT [${device.mqtt_topic}] -> ${device.name}: ${nextState ? 'BẬT' : 'TẮT'}`);
    } else {
      setDevices((prev) =>
        prev.map((d) => (d.id === device.id ? { ...d, is_on: !nextState } : d))
      );
    }
  };

  // ==================== AUTH GUARD ====================
  if (!currentUser) {
    return (
      <AuthScreen
        onSuccessLog={(msg) => {
          setActiveTab('overview');
          appendLog(msg);
        }}
      />
    );
  }

  return (
    <div className="flex min-h-dvh">
      {sos.visible[0] && (
        <SosOverlay
          key={sos.visible[0].id}
          event={sos.visible[0]}
          onHandle={sos.handle}
          onClose={sos.close}
        />
      )}

      <Sidebar
        currentUser={currentUser}
        isOwnerOrAdmin={isOwnerOrAdmin}
        activeTab={activeTab}
        onSelectTab={setActiveTab}
        onLogout={handleLogout}
        roomsCount={rooms.length}
        devicesCount={devices.length}
        automationsCount={automations.length}
        aiAlertsCount={aiAlerts.length}
        healthAlertsCount={canUseHealth ? openHealthAlerts.length : null}
        usersCount={usersList.length}
        isOpen={isMenuOpen}
        onClose={closeMenu}
      />

      <div className="flex min-w-0 flex-1 flex-col">
        <TopHeader
          housesCount={houses.length}
          roomsCount={rooms.length}
          devicesCount={devices.length}
          userRole={currentUser.role}
          isDark={isDark}
          onToggleTheme={() => setIsDark(!isDark)}
          isTvMode={isTvMode}
          onToggleTvMode={() => setIsTvMode(!isTvMode)}
          onOpenMenu={() => setIsMenuOpen(true)}
        />

        <main className="mx-auto w-full max-w-[90rem] flex-1 space-y-6 p-4">
          {activeTab !== 'health' && openHealthAlerts.some((a) => a.severity === 'urgent') && (
            <Panel role="alert" className="flex flex-wrap items-center gap-3 border-danger! p-4 sm:px-5">
              <TriangleAlert size={20} className="shrink-0 text-danger" aria-hidden="true" />
              <span className="min-w-0 flex-1 font-semibold text-danger">
                Có cảnh báo sức khỏe khẩn chưa ai xem
              </span>
              <Button onClick={() => setActiveTab('health')}>Xem ngay</Button>
            </Panel>
          )}

          {activeTab !== 'health' && isDoseWaiting && (
            <Panel role="status" className="flex flex-wrap items-center gap-3 border-accent! p-4 sm:px-5">
              <Pill size={20} className="shrink-0 text-accent" aria-hidden="true" />
              <span className="min-w-0 flex-1 font-semibold">Đến giờ uống thuốc</span>
              <Button variant="primary" onClick={() => setActiveTab('health')}>
                Mở lịch thuốc
              </Button>
            </Panel>
          )}

          {activeTab === 'overview' && (
            <OverviewTab
              houses={houses}
              rooms={rooms}
              devices={devices}
              automations={automations}
              aiAlerts={aiAlerts}
              energyData={energyData}
              energyPeriod={energyPeriod}
              sensorData={sensorData}
              systemLogs={systemLogs}
              onClearLogs={() => setSystemLogs([])}
              isGuest={!canUseHealth}
              canEditAway={isOwnerOrAdmin}
              awayVersion={awayVersion}
              onNavigateTab={setActiveTab}
              onToggleDevice={handleToggleDevice}
            />
          )}

          {activeTab === 'devices' && (
            <DevicesTab
              houses={houses}
              rooms={rooms}
              devices={devices}
              sensorData={sensorData}
              isOwnerOrAdmin={isOwnerOrAdmin}
              appendLog={appendLog}
              onRefresh={() => fetchAllDatabaseData()}
              onToggleDevice={handleToggleDevice}
            />
          )}

          {activeTab === 'automations' && (
            <AutomationsTab
              automations={automations}
              setAutomations={setAutomations}
              devices={devices}
              isOwnerOrAdmin={isOwnerOrAdmin}
              canUseScenes={canUseHealth}
              appendLog={appendLog}
              onRefresh={() => fetchAllDatabaseData()}
            />
          )}

          {activeTab === 'energy' && (
            <EnergyAnalyticsPanel
              energyData={energyData}
              devices={devices}
              rooms={rooms}
              period={energyPeriod}
              onPeriodChange={(p: EnergyPeriod) => {
                setEnergyPeriod(p);
                fetchAllDatabaseData(p);
              }}
              isGuest={!canUseHealth}
              canEditBudget={isOwnerOrAdmin}
              onRefresh={() => fetchAllDatabaseData()}
            />
          )}

          {activeTab === 'health' && canUseHealth && (
            <HealthTab
              currentUser={currentUser}
              isOwnerOrAdmin={isOwnerOrAdmin}
              devices={devices}
              profiles={health.profiles}
              alerts={health.alerts}
              error={health.error}
              version={healthVersion}
              themeKey={`${isDark}-${isTvMode}`}
              onRefresh={refreshHealth}
            />
          )}

          {activeTab === 'ai' && (
            <AiAlertsTab
              aiAlerts={aiAlerts}
              isOwnerOrAdmin={isOwnerOrAdmin}
              appendLog={appendLog}
              onRefresh={() => fetchAllDatabaseData()}
            />
          )}

          {activeTab === 'activity' && canUseHealth && <ActivityTab devices={devices} />}

          {activeTab === 'accounts' && isOwnerOrAdmin && (
            <AccountsTab
              currentUser={currentUser}
              usersList={usersList}
              appendLog={appendLog}
              onRefresh={() => fetchAllDatabaseData()}
            />
          )}
        </main>
      </div>
    </div>
  );
}

export function App() {
  return (
    <AuthProvider>
      <SmartHomeWorkspace />
    </AuthProvider>
  );
}

export default App;