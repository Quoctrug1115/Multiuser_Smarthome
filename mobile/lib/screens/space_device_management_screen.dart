import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/smarthome_models.dart';
import '../services/api_service.dart';
import '../services/websocket_service.dart';
import '../theme/app_colors.dart';
import '../theme/theme_provider.dart';
import '../widgets/home/device_card.dart';
import '../widgets/home/device_dialogs.dart';
import '../widgets/home/device_excel_sheet.dart';
import '../widgets/spaces/space_excel_sheet.dart';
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

  void _openHouseDialog(bool isDark, {JsonMap? house}) {
    final isEdit = house != null;
    final nameCtrl = TextEditingController(
      text: house?['name']?.toString() ?? '',
    );
    final addrCtrl = TextEditingController(
      text: house?['address']?.toString() ?? '',
    );
    final cyan = AppColors.getPrimary(isDark);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.getSurface(isDark),
        title: Text(
          isEdit ? 'Cập nhật ngôi nhà' : 'Thêm ngôi nhà mới',
          style: TextStyle(
            color: AppColors.getTextPrimary(isDark),
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              style: TextStyle(color: AppColors.getTextPrimary(isDark)),
              decoration: const InputDecoration(labelText: 'Tên ngôi nhà'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: addrCtrl,
              style: TextStyle(color: AppColors.getTextPrimary(isDark)),
              decoration: const InputDecoration(labelText: 'Địa chỉ'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: cyan,
              foregroundColor: AppColors.getOnPrimary(isDark),
            ),
            onPressed: () async {
              if (nameCtrl.text.trim().isEmpty) return;
              Navigator.pop(ctx);
              try {
                if (isEdit) {
                  await _api.updateHouse(
                    house['id'].toString(),
                    name: nameCtrl.text.trim(),
                    address: addrCtrl.text.trim(),
                  );
                  _showSnack('Đã cập nhật ngôi nhà');
                } else {
                  await _api.createHouse(
                    name: nameCtrl.text.trim(),
                    address: addrCtrl.text.trim(),
                  );
                  _showSnack('Đã thêm ngôi nhà mới');
                }
                await _loadAll();
              } catch (e) {
                _showSnack(
                  e.toString().replaceFirst('Exception: ', ''),
                  isError: true,
                );
              }
            },
            child: Text(isEdit ? 'Lưu' : 'Tạo mới'),
          ),
        ],
      ),
    );
  }

  void _openRoomDialog(bool isDark, {JsonMap? room}) {
    if (_houses.isEmpty) {
      _showSnack('Vui lòng tạo ít nhất 1 Ngôi nhà trước!', isError: true);
      return;
    }
    final isEdit = room != null;
    final nameCtrl = TextEditingController(
      text: room?['name']?.toString() ?? '',
    );
    final floorCtrl = TextEditingController(
      text: (room?['floor'] ?? 1).toString(),
    );
    String selectedHouseId = (room?['house_id'] ?? _houses.first['id'])
        .toString();
    if (!_houses.any((h) => h['id'].toString() == selectedHouseId)) {
      selectedHouseId = _houses.first['id'].toString();
    }
    final cyan = AppColors.getPrimary(isDark);

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            backgroundColor: AppColors.getSurface(isDark),
            title: Text(
              isEdit ? 'Cập nhật phòng' : 'Thêm phòng mới',
              style: TextStyle(
                color: AppColors.getTextPrimary(isDark),
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  value: selectedHouseId,
                  dropdownColor: AppColors.getSurface(isDark),
                  style: TextStyle(
                    color: AppColors.getTextPrimary(isDark),
                    fontSize: 14,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Thuộc ngôi nhà',
                  ),
                  items: _houses
                      .map(
                        (h) => DropdownMenuItem(
                          value: h['id'].toString(),
                          child: Text((h['name'] ?? '').toString()),
                        ),
                      )
                      .toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setDialogState(() => selectedHouseId = val);
                    }
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: nameCtrl,
                  style: TextStyle(color: AppColors.getTextPrimary(isDark)),
                  decoration: const InputDecoration(labelText: 'Tên phòng'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: floorCtrl,
                  keyboardType: TextInputType.number,
                  style: TextStyle(color: AppColors.getTextPrimary(isDark)),
                  decoration: const InputDecoration(labelText: 'Tầng'),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Hủy'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: cyan,
                  foregroundColor: AppColors.getOnPrimary(isDark),
                ),
                onPressed: () async {
                  if (nameCtrl.text.trim().isEmpty) return;
                  final floor = int.tryParse(floorCtrl.text.trim()) ?? 1;
                  Navigator.pop(ctx);
                  try {
                    if (isEdit) {
                      await _api.updateRoom(
                        room['id'].toString(),
                        houseId: selectedHouseId,
                        name: nameCtrl.text.trim(),
                        floor: floor,
                      );
                      _showSnack('Đã cập nhật phòng');
                    } else {
                      await _api.createRoom(
                        houseId: selectedHouseId,
                        name: nameCtrl.text.trim(),
                        floor: floor,
                      );
                      _showSnack('Đã thêm phòng mới');
                    }
                    await _loadAll();
                  } catch (e) {
                    _showSnack(
                      e.toString().replaceFirst('Exception: ', ''),
                      isError: true,
                    );
                  }
                },
                child: Text(isEdit ? 'Lưu' : 'Tạo mới'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _confirmDelete({
    required bool isDark,
    required String title,
    required String message,
    required Future<void> Function() onConfirm,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.getSurface(isDark),
        title: Text(
          title,
          style: TextStyle(
            color: AppColors.getTextPrimary(isDark),
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        content: Text(
          message,
          style: TextStyle(
            color: AppColors.getTextSecondary(isDark),
            fontSize: 14,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.getDanger(isDark),
              foregroundColor: AppColors.getOnDanger(isDark),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await onConfirm();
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

  bool _isDeviceOn(JsonMap d) {
    final v = d['is_on'] ?? d['isOn'] ?? d['power'] ?? d['state'];
    if (v is bool) return v;
    if (v is num) return v != 0;
    final s = (v ?? '').toString().trim().toLowerCase();
    return s == 'true' || s == '1' || s == 'on' || s == 'bật' || s == 'active';
  }

  Future<void> _toggleDevice(JsonMap d) async {
    final id = (d['id'] ?? '').toString();
    if (id.isEmpty) return;
    final topic = (d['mqtt_topic'] ?? '').toString();
    final nextState = !_isDeviceOn(d);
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

  Widget _buildStatChip(bool isDark, String label, String value, Color accent) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.getBackground(isDark),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.getBorder(isDark)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: AppColors.getTextSecondary(isDark),
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              color: accent,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  int _estimatedDeviceWatt(JsonMap d) {
    final t = (d['device_type'] ?? d['type'] ?? '').toString().toLowerCase();
    if (t.contains('ac') || t.contains('air') || t.contains('heater'))
      return 1200;
    if (t.contains('fan')) return 45;
    if (t.contains('light')) return 15;
    if (t.contains('sensor')) return 2;
    return 25;
  }

  void _showRoomDetailSheet(bool isDark, JsonMap room) {
    final roomId = (room['id'] ?? '').toString();
    final name = (room['name'] ?? 'Phòng').toString();
    final floor = room['floor'] ?? 1;
    final houseId = (room['house_id'] ?? '').toString();
    final houseName = (room['house_name'] ?? _resolveHouseName(houseId))
        .toString();
    final isAdmin = _isOwnerOrAdmin();
    final cyan = AppColors.getPrimary(isDark);
    final green = AppColors.getPrimary(isDark);
    final amber = AppColors.getTextSecondary(isDark);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.getSurface(isDark),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (context, setSheetState) {
          final liveRoomDevices = _devices
              .where((d) => (d['room_id'] ?? '').toString() == roomId)
              .toList();
          final activeCount = liveRoomDevices
              .where((d) => _isDeviceOn(d))
              .length;
          final liveWatt = liveRoomDevices
              .where((d) => _isDeviceOn(d))
              .fold<int>(0, (sum, d) => sum + _estimatedDeviceWatt(d));
          final estKwhPerDay = liveRoomDevices.fold<double>(0.0, (sum, d) {
            final base = _isDeviceOn(d)
                ? _estimatedDeviceWatt(d).toDouble()
                : _estimatedDeviceWatt(d) * 0.15;
            return sum + (base * 24.0) / 1000.0;
          });

          return FutureBuilder<JsonList>(
            future: _api.getAutomations().catchError((_) => <JsonMap>[]),
            builder: (context, snap) {
              final rules = snap.data ?? const <JsonMap>[];
              final roomLower = name.trim().toLowerCase();
              final relatedRules = rules.where((r) {
                final text = [
                  r['name'] ?? '',
                  r['condition_text'] ?? '',
                  r['action_text'] ?? '',
                  r['action'] ?? '',
                ].join(' ').toLowerCase();
                return (roomLower.isNotEmpty && text.contains(roomLower)) ||
                    liveRoomDevices.any((d) {
                      final dn = (d['name'] ?? '')
                          .toString()
                          .trim()
                          .toLowerCase();
                      return dn.isNotEmpty && text.contains(dn);
                    });
              }).toList();

              return Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            backgroundColor: AppColors.getPrimaryTint(
                              isDark,
                              0.16,
                            ),
                            child: Icon(Icons.meeting_room, color: green),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '$name • Tầng $floor',
                                  style: TextStyle(
                                    color: AppColors.getTextPrimary(isDark),
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  houseName.isNotEmpty
                                      ? 'Ngôi nhà: $houseName'
                                      : 'Ngôi nhà: Nhà chính',
                                  style: TextStyle(
                                    color: AppColors.getTextSecondary(isDark),
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(ctx),
                            icon: Icon(
                              Icons.close,
                              color: AppColors.getTextSecondary(isDark),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: _buildStatChip(
                              isDark,
                              'Thiết bị',
                              '${liveRoomDevices.length} ($activeCount bật)',
                              cyan,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _buildStatChip(
                              isDark,
                              'Điện năng ~',
                              '~${liveWatt}W • ${estKwhPerDay.toStringAsFixed(2)} kWh/ng',
                              amber,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'Thiết bị trong phòng (${liveRoomDevices.length})',
                        style: TextStyle(
                          color: AppColors.getTextSecondary(isDark),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (liveRoomDevices.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            'Chưa có thiết bị nào trong phòng này.',
                            style: TextStyle(
                              color: AppColors.getTextSecondary(isDark),
                              fontSize: 13,
                            ),
                          ),
                        )
                      else
                        ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: liveRoomDevices.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 8),
                          itemBuilder: (_, idx) {
                            final dev = liveRoomDevices[idx];
                            final isOn = _isDeviceOn(dev);
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.getBackground(isDark),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: AppColors.getBorder(isDark),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          (dev['name'] ?? 'Thiết bị')
                                              .toString(),
                                          style: TextStyle(
                                            color: AppColors.getTextPrimary(
                                              isDark,
                                            ),
                                            fontWeight: FontWeight.w600,
                                            fontSize: 14,
                                          ),
                                        ),
                                        Text(
                                          '~${_estimatedDeviceWatt(dev)}W • ${(dev['mqtt_topic'] ?? '').toString()}',
                                          style: TextStyle(
                                            color: AppColors.getTextSecondary(
                                              isDark,
                                            ),
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Switch(
                                    value: isOn,
                                    onChanged: (_) async {
                                      await _toggleDevice(dev);
                                      setSheetState(() {});
                                    },
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      const SizedBox(height: 14),
                      Text(
                        'Kịch bản tự động hóa liên quan (${relatedRules.length})',
                        style: TextStyle(
                          color: AppColors.getTextSecondary(isDark),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (relatedRules.isEmpty)
                        Text(
                          'Chưa có kịch bản tự động hóa nào gắn với phòng hoặc thiết bị này.',
                          style: TextStyle(
                            color: AppColors.getTextSecondary(isDark),
                            fontSize: 13,
                          ),
                        )
                      else
                        ...relatedRules.map((rule) {
                          final rName = (rule['name'] ?? 'Kịch bản').toString();
                          final cond = (rule['condition_text'] ?? '')
                              .toString();
                          final act =
                              (rule['action_text'] ?? rule['action'] ?? '')
                                  .toString();
                          return Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: AppColors.getBackground(isDark),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: AppColors.getBorder(isDark),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  rName,
                                  style: TextStyle(
                                    color: AppColors.getTextPrimary(isDark),
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                                if (cond.isNotEmpty || act.isNotEmpty)
                                  Text(
                                    'IF $cond → $act',
                                    style: TextStyle(
                                      color: AppColors.getTextSecondary(isDark),
                                      fontSize: 12,
                                    ),
                                  ),
                              ],
                            ),
                          );
                        }),
                      if (isAdmin) ...[
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  _openRoomDialog(isDark, room: room);
                                },
                                icon: const Icon(Icons.edit_outlined, size: 16),
                                label: const Text('Sửa phòng'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: cyan,
                                  foregroundColor: AppColors.getOnPrimary(
                                    isDark,
                                  ),
                                ),
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  setState(() {
                                    _filterRoomId = roomId;
                                    _subTabIndex = 2;
                                  });
                                },
                                icon: const Icon(Icons.devices, size: 16),
                                label: const Text('Quản lý TB'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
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
                  child: _buildStatCard(
                    'Ngôi nhà',
                    '${_houses.length}',
                    Icons.home_work_outlined,
                    AppColors.getPrimary(isDark),
                    isDark,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildStatCard(
                    'Phòng',
                    '${_rooms.length}',
                    Icons.meeting_room_outlined,
                    green,
                    isDark,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildStatCard(
                    'Thiết bị',
                    '${_devices.length}',
                    Icons.devices_other,
                    cyan,
                    isDark,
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
                _buildHousesSection(isDark, isAdmin, cyan, green)
              else if (_subTabIndex == 1)
                _buildRoomsSection(isDark, isAdmin, cyan, green)
              else
                _buildDevicesSection(
                  isDark,
                  isAdmin,
                  canControl,
                  cyan,
                  green,
                  amber,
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

  Widget _buildStatCard(
    String label,
    String value,
    IconData icon,
    Color color,
    bool isDark,
  ) {
    return GlassCard(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: AppColors.getGlass(isDark),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.getBorder(isDark)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 19),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              color: AppColors.getTextPrimary(isDark),
              fontSize: 17,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            label,
            style: TextStyle(
              color: AppColors.getTextSecondary(isDark),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHousesSection(
    bool isDark,
    bool isAdmin,
    Color cyan,
    Color green,
  ) {
    if (_houses.isEmpty) {
      return _buildEmptyBox(
        isDark,
        'Chưa có ngôi nhà nào được tạo.\nNhấn "THÊM NHÀ" để khởi tạo không gian đầu tiên.',
      );
    }

    return Column(
      children: _houses.map((h) {
        final id = h['id'].toString();
        final name = (h['name'] ?? 'Ngôi nhà').toString();
        final address = (h['address'] ?? 'Chưa cập nhật địa chỉ').toString();
        final roomCount = _countRoomsInHouse(id);
        final deviceCount = _countDevicesInHouse(id);

        return GlassCard(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: AppColors.getGlass(isDark),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppColors.getBorder(isDark)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    backgroundColor: AppColors.getPrimaryTint(isDark, 0.15),
                    child: Icon(Icons.home_work, color: cyan, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: TextStyle(
                            color: AppColors.getTextPrimary(isDark),
                            fontWeight: FontWeight.w600,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          address,
                          style: TextStyle(
                            color: AppColors.getTextSecondary(isDark),
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (isAdmin) ...[
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 19),
                      onPressed: () => _openHouseDialog(isDark, house: h),
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.delete_outline,
                        size: 19,
                        color: AppColors.getDanger(isDark),
                      ),
                      onPressed: () => _confirmDelete(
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
                      ),
                    ),
                  ],
                ],
              ),
              const Divider(height: 20),
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text(
                      '$roomCount phòng • $deviceCount thiết bị',
                      style: TextStyle(
                        color: green,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    InkWell(
                      onTap: () => setState(() {
                        _filterHouseId = id;
                        _subTabIndex = 1;
                      }),
                      child: Text(
                        'Xem danh sách phòng →',
                        style: TextStyle(
                          color: cyan,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildRoomsSection(
    bool isDark,
    bool isAdmin,
    Color cyan,
    Color green,
  ) {
    final visibleRooms = _filterHouseId == 'ALL'
        ? _rooms
        : _rooms
              .where((r) => (r['house_id'] ?? '').toString() == _filterHouseId)
              .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_houses.isNotEmpty) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildPill(
                  'Tất cả nhà',
                  _filterHouseId == 'ALL',
                  cyan,
                  isDark,
                  () => setState(() => _filterHouseId = 'ALL'),
                ),
                ..._houses.map(
                  (h) => _buildPill(
                    (h['name'] ?? '').toString(),
                    _filterHouseId == h['id'].toString(),
                    cyan,
                    isDark,
                    () => setState(() => _filterHouseId = h['id'].toString()),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (visibleRooms.isEmpty)
          _buildEmptyBox(isDark, 'Chưa có phòng nào thuộc lựa chọn hiện tại.')
        else
          ...visibleRooms.map((r) {
            final id = r['id'].toString();
            final name = (r['name'] ?? 'Phòng').toString();
            final floor = r['floor'] ?? 1;
            final houseId = (r['house_id'] ?? '').toString();
            final houseName = (r['house_name'] ?? _resolveHouseName(houseId))
                .toString();
            final devCount = _countDevicesInRoom(id);

            return GlassCard(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: AppColors.getGlass(isDark),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: AppColors.getBorder(isDark)),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: AppColors.getPrimaryTint(isDark, 0.15),
                    child: Icon(Icons.meeting_room, color: green, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$name (Tầng $floor)',
                          style: TextStyle(
                            color: AppColors.getTextPrimary(isDark),
                            fontWeight: FontWeight.w600,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${houseName.isNotEmpty ? "$houseName • " : ""}$devCount thiết bị',
                          style: TextStyle(
                            color: AppColors.getTextSecondary(isDark),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.info_outline, color: green, size: 19),
                    tooltip: 'Xem chi tiết phòng',
                    onPressed: () => _showRoomDetailSheet(isDark, r),
                  ),
                  IconButton(
                    icon: Icon(Icons.devices, color: cyan, size: 19),
                    tooltip: 'Xem thiết bị trong phòng',
                    onPressed: () => setState(() {
                      _filterRoomId = id;
                      _subTabIndex = 2;
                    }),
                  ),
                  if (isAdmin) ...[
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 19),
                      onPressed: () => _openRoomDialog(isDark, room: r),
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.delete_outline,
                        size: 19,
                        color: AppColors.getDanger(isDark),
                      ),
                      onPressed: () => _confirmDelete(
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
                      ),
                    ),
                  ],
                ],
              ),
            );
          }),
      ],
    );
  }

  Widget _buildDevicesSection(
    bool isDark,
    bool isAdmin,
    bool canControl,
    Color cyan,
    Color green,
    Color amber,
  ) {
    final query = _searchCtrl.text.trim().toLowerCase();
    final filtered = _devices.where((d) {
      final name = (d['name'] ?? '').toString().toLowerCase();
      final topic = (d['mqtt_topic'] ?? '').toString().toLowerCase();
      final type = (d['device_type'] ?? 'switch').toString().toUpperCase();
      final roomId = (d['room_id'] ?? '').toString();

      final matchQuery =
          query.isEmpty || name.contains(query) || topic.contains(query);
      final matchType =
          _filterDeviceType == 'TẤT CẢ' || type == _filterDeviceType;
      final matchRoom =
          _filterRoomId == 'ALL' ||
          (_filterRoomId == 'UNASSIGNED' && roomId.isEmpty) ||
          roomId == _filterRoomId;

      return matchQuery && matchType && matchRoom;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isAdmin) ...[
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: green,
                side: BorderSide(color: green.withOpacity(0.6)),
                padding: const EdgeInsets.symmetric(vertical: 10),
              ),
              onPressed: () => showDeviceExcelSheet(
                context: context,
                isDark: isDark,
                api: _api,
                devices: _devices,
                rooms: _rooms,
                onLog: (_, __) {},
                onSnack: _showSnack,
                onRefresh: _loadAll,
              ),
              icon: const Icon(Icons.table_view, size: 18),
              label: const Text(
                'Nhập / xuất danh sách thiết bị Excel (.xlsx)',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
        TextField(
          controller: _searchCtrl,
          onChanged: (_) => setState(() {}),
          style: TextStyle(
            color: AppColors.getTextPrimary(isDark),
            fontSize: 14,
          ),
          decoration: InputDecoration(
            hintText: 'Tìm kiếm tên thiết bị hoặc MQTT topic...',
            hintStyle: TextStyle(
              color: AppColors.getTextSecondary(isDark),
              fontSize: 13,
            ),
            prefixIcon: Icon(Icons.search, color: cyan, size: 19),
            filled: true,
            fillColor: AppColors.getPanel(isDark),
            isDense: true,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(22),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _buildPill(
                'Tất cả phòng',
                _filterRoomId == 'ALL',
                green,
                isDark,
                () => setState(() => _filterRoomId = 'ALL'),
              ),
              _buildPill(
                'Chưa gán phòng',
                _filterRoomId == 'UNASSIGNED',
                amber,
                isDark,
                () => setState(() => _filterRoomId = 'UNASSIGNED'),
              ),
              ..._rooms.map(
                (r) => _buildPill(
                  (r['name'] ?? '').toString(),
                  _filterRoomId == r['id'].toString(),
                  green,
                  isDark,
                  () => setState(() => _filterRoomId = r['id'].toString()),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: ['TẤT CẢ', 'LIGHT', 'SWITCH', 'FAN', 'AC', 'SENSOR']
                .map(
                  (t) => _buildPill(
                    HomeDeviceCard.labelForType(t),
                    _filterDeviceType == t,
                    cyan,
                    isDark,
                    () => setState(() => _filterDeviceType = t),
                  ),
                )
                .toList(),
          ),
        ),
        const SizedBox(height: 12),
        if (filtered.isEmpty)
          _buildEmptyBox(isDark, 'Không có thiết bị nào khớp bộ lọc hiện tại.')
        else
          ...filtered.map((device) {
            final id = (device['id'] ?? '').toString();
            final name = (device['name'] ?? 'Thiết bị').toString();
            final topic = (device['mqtt_topic'] ?? '').toString();

            return HomeDeviceCard(
              device: device,
              roomName: _resolveRoomName(device),
              isDark: isDark,
              isOwner: isAdmin,
              canControl: canControl,
              onToggle: (newVal) async {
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
                  _showSnack(
                    e.toString().replaceFirst('Exception: ', ''),
                    isError: true,
                  );
                }
              },
              onEdit: () => showDeviceFormDialog(
                context: context,
                isDark: isDark,
                api: _api,
                rooms: _rooms,
                existingDevice: device,
                onLog: (_, __) {},
                onSnack: _showSnack,
                onRefresh: _loadAll,
              ),
              onDelete: () => _confirmDelete(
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
              ),
            );
          }),
      ],
    );
  }

  Widget _buildPill(
    String label,
    bool selected,
    Color color,
    bool isDark,
    VoidCallback onTap,
  ) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.getTint(isDark, color, 0.2)
                : AppColors.getPanel(isDark),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? color : AppColors.getBorder(isDark),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? color : AppColors.getTextSecondary(isDark),
              fontSize: 12,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyBox(bool isDark, String text) {
    return GlassCard(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
      decoration: BoxDecoration(
        gradient: AppColors.getGlass(isDark),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.getBorder(isDark)),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: AppColors.getTextSecondary(isDark),
          fontSize: 13,
        ),
      ),
    );
  }
}
