import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/api_service.dart';
import '../services/websocket_service.dart';
import '../theme/app_colors.dart';
import '../theme/theme_provider.dart';
import '../widgets/home/device_dialogs.dart';
import '../widgets/home/device_excel_sheet.dart';
import '../widgets/spaces/devices_section.dart';
import '../widgets/spaces/houses_section.dart';
import '../widgets/spaces/room_detail_sheet.dart';
import '../widgets/spaces/rooms_section.dart';
import '../widgets/spaces/space_dialogs.dart';
import '../widgets/spaces/space_excel_sheet.dart';
import '../widgets/spaces/space_widgets.dart';
import '../widgets/glass.dart';

class SpaceDeviceManagementScreen extends StatefulWidget {
  const SpaceDeviceManagementScreen({super.key});

  @override
  State<SpaceDeviceManagementScreen> createState() =>
      _SpaceDeviceManagementScreenState();
}

class _SpaceDeviceManagementScreenState
    extends State<SpaceDeviceManagementScreen> {
  final ApiService _api = ApiService();
  final TextEditingController _searchCtrl = TextEditingController();
  StreamSubscription<dynamic>? _wsSub;
  Timer? _syncTimer;
  bool _wsBound = false;

  int _subTabIndex = 0; // 0: Ngôi nhà | 1: Phòng | 2: Thiết bị
  String _filterHouseId = 'ALL';
  String _filterRoomId = 'ALL';
  String _filterDeviceType = 'TẤT CẢ';

  bool _isLoading = true;
  JsonList _houses = [];
  JsonList _rooms = [];
  JsonList _devices = [];

  @override
  void initState() {
    super.initState();
    _loadAll();
    _syncTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      _syncDevicesSilently();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_wsBound) {
      _wsBound = true;
      WebSocketService ws;
      try {
        ws = Provider.of<WebSocketService>(context, listen: false);
      } catch (_) {
        ws = WebSocketService();
      }
      if (_api.isAuthenticated && !ws.isConnected) {
        ws.connect(_api.wsUrl);
      }
      _wsSub = ws.deviceStream.listen(_handleWsMessage);
    }
  }

  void _handleWsMessage(dynamic rawMsg) {
    if (!mounted || rawMsg == null) return;

    String devId = '';
    String topic = '';
    bool isOn = false;

    if (rawMsg is Map) {
      final data = rawMsg['data'] is Map ? rawMsg['data'] as Map : rawMsg;
      devId = (data['device_id'] ?? data['id'] ?? '')
          .toString()
          .trim()
          .toLowerCase();
      topic = (data['mqtt_topic'] ?? '').toString().trim().toLowerCase();
      final rawState = data['is_on'] ?? data['status'] ?? data['state'];
      if (rawState is bool) {
        isOn = rawState;
      } else {
        final s = (rawState ?? '').toString().trim().toLowerCase();
        isOn = s == 'on' || s == 'true' || s == '1' || s == 'active';
      }
    } else {
      try {
        devId = (rawMsg.id ?? '').toString().trim().toLowerCase();
        topic = (rawMsg.mqttTopic ?? '').toString().trim().toLowerCase();
        isOn = rawMsg.isOn == true;
      } catch (_) {
        return;
      }
    }

    bool matched = false;
    setState(() {
      for (final d in _devices) {
        final localId = (d['id'] ?? '').toString().trim().toLowerCase();
        final localTopic = (d['mqtt_topic'] ?? '')
            .toString()
            .trim()
            .toLowerCase();
        final matchId = devId.isNotEmpty && localId == devId;
        final matchTopic = topic.isNotEmpty && localTopic == topic;
        if (matchId || matchTopic) {
          d['is_on'] = isOn;
          d['status'] = isOn ? 'ON' : 'OFF';
          matched = true;
        }
      }
    });

    if (!matched) {
      _syncDevicesSilently();
    }
  }

  Future<void> _syncDevicesSilently() async {
    try {
      final list = await _api.getDevices();
      if (!mounted) return;
      setState(() {
        _devices = list;
      });
    } catch (_) {}
  }

  Future<void> _loadAll() async {
    setState(() => _isLoading = true);
    try {
      final results = await Future.wait([
        _api.getHouses().catchError((_) => <JsonMap>[]),
        _api.getRooms().catchError((_) => <JsonMap>[]),
        _api.getDevices().catchError((_) => <JsonMap>[]),
      ]);
      if (!mounted) return;
      setState(() {
        _houses = results[0];
        _rooms = results[1];
        _devices = results[2];
        if (_filterHouseId != 'ALL' &&
            !_houses.any((h) => h['id'].toString() == _filterHouseId)) {
          _filterHouseId = 'ALL';
        }
        if (_filterRoomId != 'ALL' &&
            _filterRoomId != 'UNASSIGNED' &&
            !_rooms.any((r) => r['id'].toString() == _filterRoomId)) {
          _filterRoomId = 'ALL';
        }
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showSnack(e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(fontWeight: FontWeight.w600)),
        backgroundColor: isError ? AppColors.accent : AppColors.secondary,
      ),
    );
  }

  String _resolveHouseName(String houseId) {
    for (final h in _houses) {
      if (h['id'].toString() == houseId) {
        return (h['name'] ?? '').toString();
      }
    }
    return '';
  }

  String _resolveRoomName(JsonMap device) {
    final direct = (device['room_name'] ?? '').toString().trim();
    if (direct.isNotEmpty) return direct;
    final roomId = (device['room_id'] ?? '').toString();
    for (final r in _rooms) {
      if (r['id'].toString() == roomId) {
        return (r['name'] ?? '').toString();
      }
    }
    return '';
  }

  int _countRoomsInHouse(String houseId) =>
      _rooms.where((r) => (r['house_id'] ?? '').toString() == houseId).length;

  int _countDevicesInHouse(String houseId) {
    final roomIds = _rooms
        .where((r) => (r['house_id'] ?? '').toString() == houseId)
        .map((r) => r['id'].toString())
        .toSet();
    return _devices
        .where((d) => roomIds.contains((d['room_id'] ?? '').toString()))
        .length;
  }

  int _countDevicesInRoom(String roomId) =>
      _devices.where((d) => (d['room_id'] ?? '').toString() == roomId).length;

  void _openHouseDialog(bool isDark, {JsonMap? house}) => showHouseDialog(
    context: context,
    isDark: isDark,
    api: _api,
    house: house,
    onSnack: _showSnack,
    onRefresh: _loadAll,
  );

  void _openRoomDialog(bool isDark, {JsonMap? room}) => showRoomDialog(
    context: context,
    isDark: isDark,
    api: _api,
    houses: _houses,
    room: room,
    onSnack: _showSnack,
    onRefresh: _loadAll,
  );

  void _openRoomDetail(bool isDark, JsonMap room) => showRoomDetailSheet(
    context: context,
    isDark: isDark,
    isAdmin: _isOwnerOrAdmin(),
    api: _api,
    room: room,
    devices: () => _devices,
    resolveHouseName: _resolveHouseName,
    onToggle: _toggleDevice,
    onEdit: () => _openRoomDialog(isDark, room: room),
    onManageDevices: () => _showDevicesOfRoom((room['id'] ?? '').toString()),
  );

  void _showDevicesOfRoom(String roomId) => setState(() {
    _filterRoomId = roomId;
    _subTabIndex = 2;
  });

  Future<void> _deleteHouse(bool isDark, JsonMap house) {
    final id = (house['id'] ?? '').toString();
    final name = (house['name'] ?? 'Ngôi nhà').toString();
    return confirmDelete(
      context: context,
      isDark: isDark,
      title: 'Xóa ngôi nhà?',
      message:
          'Bạn có chắc muốn xóa "$name"? Các phòng bên trong có thể bị ảnh hưởng.',
      onConfirm: () async {
        try {
          await _api.deleteHouse(id);
          _showSnack('Đã xóa ngôi nhà');
          await _loadAll();
        } catch (e) {
          _showSnack(
            e.toString().replaceFirst('Exception: ', ''),
            isError: true,
          );
        }
      },
    );
  }

  Future<void> _deleteRoom(bool isDark, JsonMap room) {
    final id = (room['id'] ?? '').toString();
    final name = (room['name'] ?? 'Phòng').toString();
    return confirmDelete(
      context: context,
      isDark: isDark,
      title: 'Xóa phòng?',
      message: 'Xác nhận xóa "$name"?',
      onConfirm: () async {
        try {
          await _api.deleteRoom(id);
          _showSnack('Đã xóa phòng');
          await _loadAll();
        } catch (e) {
          _showSnack(
            e.toString().replaceFirst('Exception: ', ''),
            isError: true,
          );
        }
      },
    );
  }

  Future<void> _deleteDevice(bool isDark, JsonMap device) {
    final id = (device['id'] ?? '').toString();
    final name = (device['name'] ?? 'Thiết bị').toString();
    return confirmDelete(
      context: context,
      isDark: isDark,
      title: 'Xóa thiết bị?',
      message: 'Xác nhận xóa thiết bị "$name"?',
      onConfirm: () async {
        try {
          await _api.deleteDevice(id);
          _showSnack('Đã xóa $name');
          await _loadAll();
        } catch (e) {
          _showSnack(
            e.toString().replaceFirst('Exception: ', ''),
            isError: true,
          );
        }
      },
    );
  }

  Future<void> _controlDevice(JsonMap device, bool newVal) async {
    final id = (device['id'] ?? '').toString();
    final topic = (device['mqtt_topic'] ?? '').toString();
    final cmd = newVal ? 'ON' : 'OFF';
    setState(() {
      device['is_on'] = newVal;
      device['status'] = cmd;
    });
    try {
      await _api.controlDevice(id, cmd, mqttTopic: topic);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        device['is_on'] = !newVal;
        device['status'] = !newVal ? 'ON' : 'OFF';
      });
      _showSnack(e.toString().replaceFirst('Exception: ', ''), isError: true);
    }
  }

  @override
  void dispose() {
    _wsSub?.cancel();
    _syncTimer?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  bool _isOwnerOrAdmin() {
    try {
      final api = Provider.of<ApiService>(context, listen: false);
      if (api.isAdmin) return true;
      final role = api.currentUserRole.trim().toLowerCase();
      return role == 'owner' || role == 'admin';
    } catch (_) {
      return _api.isAdmin;
    }
  }

  Future<void> _toggleDevice(JsonMap d) async {
    final id = (d['id'] ?? '').toString();
    if (id.isEmpty) return;
    final topic = (d['mqtt_topic'] ?? '').toString();
    final nextState = !isDeviceOn(d);
    final cmd = nextState ? 'ON' : 'OFF';

    setState(() {
      for (final item in _devices) {
        if ((item['id'] ?? '').toString() == id) {
          item['is_on'] = nextState;
          item['status'] = cmd;
        }
      }
    });
    try {
      await _api.controlDevice(id, cmd, mqttTopic: topic);
      await _loadAll();
    } catch (_) {
      await _loadAll();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Provider.of<ThemeProvider>(context).isDarkMode;
    final apiService = Provider.of<ApiService>(context);
    final isAdmin = apiService.isAdmin;
    final canControl = apiService.currentUserRole.toLowerCase() != 'guest';

    final cyan = AppColors.getPrimary(isDark);
    final green = AppColors.getPrimary(isDark);
    final amber = AppColors.getTextSecondary(isDark);

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: isAdmin ? _buildFloatingAction(isDark, cyan) : null,
      body: RefreshIndicator(
        color: cyan,
        onRefresh: _loadAll,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 95),
          children: [
            Row(
              children: [
                Expanded(
                  child: SpaceStatCard(
                    label: 'Ngôi nhà',
                    value: '${_houses.length}',
                    icon: Icons.home_work_outlined,
                    color: AppColors.getPrimary(isDark),
                    isDark: isDark,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SpaceStatCard(
                    label: 'Phòng',
                    value: '${_rooms.length}',
                    icon: Icons.meeting_room_outlined,
                    color: green,
                    isDark: isDark,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SpaceStatCard(
                    label: 'Thiết bị',
                    value: '${_devices.length}',
                    icon: Icons.devices_other,
                    color: cyan,
                    isDark: isDark,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            GlassCard(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                gradient: AppColors.getGlass(isDark),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: AppColors.getBorder(isDark)),
              ),
              child: Row(
                children: [
                  _buildSubTabBtn('Nhà (${_houses.length})', 0, cyan, isDark),
                  _buildSubTabBtn('Phòng (${_rooms.length})', 1, cyan, isDark),
                  _buildSubTabBtn(
                    'Thiết bị (${_devices.length})',
                    2,
                    cyan,
                    isDark,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (_isLoading)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: Center(child: CircularProgressIndicator(color: cyan)),
              )
            else ...[
              if (isAdmin && (_subTabIndex == 0 || _subTabIndex == 1)) ...[
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: green,
                      side: BorderSide(color: green.withOpacity(0.6)),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    onPressed: () => showSpaceExcelSheet(
                      context: context,
                      isDark: isDark,
                      api: _api,
                      existingHouses: _houses,
                      existingRooms: _rooms,
                      onSnack: _showSnack,
                      onRefresh: _loadAll,
                    ),
                    icon: const Icon(Icons.table_view, size: 18),
                    label: const Text(
                      'Nhập / xuất Excel nhà & phòng (.xlsx)',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (_subTabIndex == 0)
                HousesSection(
                  isDark: isDark,
                  isAdmin: isAdmin,
                  cyan: cyan,
                  green: green,
                  houses: _houses,
                  countRooms: _countRoomsInHouse,
                  countDevices: _countDevicesInHouse,
                  onEdit: (house) => _openHouseDialog(isDark, house: house),
                  onDelete: (house) => _deleteHouse(isDark, house),
                  onShowRooms: (houseId) => setState(() {
                    _filterHouseId = houseId;
                    _subTabIndex = 1;
                  }),
                )
              else if (_subTabIndex == 1)
                RoomsSection(
                  isDark: isDark,
                  isAdmin: isAdmin,
                  cyan: cyan,
                  green: green,
                  houses: _houses,
                  rooms: _rooms,
                  filterHouseId: _filterHouseId,
                  onFilterHouse: (houseId) =>
                      setState(() => _filterHouseId = houseId),
                  resolveHouseName: _resolveHouseName,
                  countDevices: _countDevicesInRoom,
                  onShowDetail: (room) => _openRoomDetail(isDark, room),
                  onShowDevices: _showDevicesOfRoom,
                  onEdit: (room) => _openRoomDialog(isDark, room: room),
                  onDelete: (room) => _deleteRoom(isDark, room),
                )
              else
                DevicesSection(
                  isDark: isDark,
                  isAdmin: isAdmin,
                  canControl: canControl,
                  cyan: cyan,
                  green: green,
                  amber: amber,
                  devices: _devices,
                  rooms: _rooms,
                  searchCtrl: _searchCtrl,
                  filterRoomId: _filterRoomId,
                  filterDeviceType: _filterDeviceType,
                  onSearchChanged: () => setState(() {}),
                  onFilterRoom: (roomId) =>
                      setState(() => _filterRoomId = roomId),
                  onFilterType: (type) =>
                      setState(() => _filterDeviceType = type),
                  resolveRoomName: _resolveRoomName,
                  onOpenExcel: () => showDeviceExcelSheet(
                    context: context,
                    isDark: isDark,
                    api: _api,
                    devices: _devices,
                    rooms: _rooms,
                    onLog: (_, __) {},
                    onSnack: _showSnack,
                    onRefresh: _loadAll,
                  ),
                  onToggle: _controlDevice,
                  onEdit: (device) => showDeviceFormDialog(
                    context: context,
                    isDark: isDark,
                    api: _api,
                    rooms: _rooms,
                    existingDevice: device,
                    onLog: (_, __) {},
                    onSnack: _showSnack,
                    onRefresh: _loadAll,
                  ),
                  onDelete: (device) => _deleteDevice(isDark, device),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget? _buildFloatingAction(bool isDark, Color cyan) {
    if (_subTabIndex == 0) {
      return FloatingActionButton.extended(
        heroTag: 'fab_mgmt_house',
        backgroundColor: cyan,
        foregroundColor: AppColors.getOnPrimary(isDark),
        onPressed: () => _openHouseDialog(isDark),
        icon: const Icon(Icons.add_home),
        label: const Text(
          'Thêm nhà',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
        ),
      );
    }
    if (_subTabIndex == 1) {
      return FloatingActionButton.extended(
        heroTag: 'fab_mgmt_room',
        backgroundColor: cyan,
        foregroundColor: AppColors.getOnPrimary(isDark),
        onPressed: () => _openRoomDialog(isDark),
        icon: const Icon(Icons.meeting_room),
        label: const Text(
          'Thêm phòng',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
        ),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        FloatingActionButton.extended(
          heroTag: 'fab_mgmt_wokwi',
          backgroundColor: AppColors.getSurface(isDark),
          foregroundColor: cyan,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(color: cyan, width: 1.3),
          ),
          onPressed: () => showWokwiDiscoveryDialog(
            context: context,
            isDark: isDark,
            api: _api,
            rooms: _rooms,
            existingDevices: _devices,
            onLog: (_, __) {},
            onSnack: _showSnack,
            onRefresh: _loadAll,
          ),
          icon: const Icon(Icons.radar, size: 18),
          label: const Text(
            'Quét Wokwi',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
          ),
        ),
        const SizedBox(width: 8),
        FloatingActionButton.extended(
          heroTag: 'fab_mgmt_device',
          backgroundColor: cyan,
          foregroundColor: AppColors.getOnPrimary(isDark),
          onPressed: () => showDeviceFormDialog(
            context: context,
            isDark: isDark,
            api: _api,
            rooms: _rooms,
            onLog: (_, __) {},
            onSnack: _showSnack,
            onRefresh: _loadAll,
          ),
          icon: const Icon(Icons.add, size: 18),
          label: const Text(
            'Thêm thiết bị',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
          ),
        ),
      ],
    );
  }

  Widget _buildSubTabBtn(String label, int index, Color cyan, bool isDark) {
    final active = _subTabIndex == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _subTabIndex = index),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: active ? cyan : Colors.transparent,
            borderRadius: BorderRadius.circular(16),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              color: active
                  ? AppColors.getOnPrimary(isDark)
                  : AppColors.getTextSecondary(isDark),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}
