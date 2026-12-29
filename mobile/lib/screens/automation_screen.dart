import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/smarthome_models.dart';
import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/theme_provider.dart';
import '../widgets/glass.dart';

class AutomationScreen extends StatefulWidget {
  const AutomationScreen({super.key});

  @override
  State<AutomationScreen> createState() => _AutomationScreenState();
}

class _AutomationScreenState extends State<AutomationScreen> {
  static const _timeMetric = 'Theo giờ';

  final ApiService _api = ApiService();
  JsonList _rules = [];
  List<Device> _devices = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    try {
      final results = await Future.wait([
        _api.getAutomations(),
        _api.getDevices().catchError((_) => <JsonMap>[]),
      ]);
      if (!mounted) return;
      setState(() {
        _rules = results[0];
        _devices = results[1]
            .map((e) => Device.fromJson(e))
            .where((d) => d.deviceType.toLowerCase() != 'sensor')
            .toList();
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

  void _showAddRuleDialog(bool isDark) {
    final nameCtrl = TextEditingController();
    final condCtrl = TextEditingController(text: 'Nhiệt độ > 30');
    final actionCtrl = TextEditingController(
      text: _devices.isNotEmpty
          ? 'Bật ${_devices.first.name} (ON)'
          : 'Bật Quạt Phòng Khách (ON)',
    );

    String sensorMetric = 'Nhiệt độ';
    String operatorSymbol = '>';
    final thresholdCtrl = TextEditingController(text: '30');
    String targetDeviceName = _devices.isNotEmpty
        ? _devices.first.name
        : 'Quạt Phòng Khách';
    String targetAction = 'ON';
    TimeOfDay triggerTime = const TimeOfDay(hour: 23, minute: 0);
    String? saveError;
    bool saving = false;

    String two(int n) => n.toString().padLeft(2, '0');
    String timeText() => '${two(triggerTime.hour)}:${two(triggerTime.minute)}';

    final cyan = AppColors.getPrimary(isDark);

    void syncTextsFromBuilder() {
      condCtrl.text = sensorMetric == _timeMetric
          ? 'Thời gian đạt ${timeText()}'
          : '$sensorMetric $operatorSymbol ${thresholdCtrl.text.trim()}';
      actionCtrl.text =
          '${targetAction == "ON" ? "Bật" : "Tắt"} $targetDeviceName ($targetAction)';
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            backgroundColor: AppColors.getSurface(isDark),
            title: Text(
              'Tạo kịch bản tự động',
              style: TextStyle(
                color: AppColors.getTextPrimary(isDark),
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Mẫu kích hoạt nhanh Wokwi:',
                    style: TextStyle(
                      color: AppColors.getTextSecondary(isDark),
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ActionChip(
                        label: const Text(
                          'Nóng > 30°C → Bật Quạt',
                          style: TextStyle(fontSize: 12),
                        ),
                        onPressed: () {
                          setDialogState(() {
                            nameCtrl.text = 'Tự động làm mát phòng khách';
                            condCtrl.text = 'Nhiệt độ > 30';
                            actionCtrl.text = 'Bật Quạt Phòng Khách (ON)';
                          });
                        },
                      ),
                      ActionChip(
                        label: const Text(
                          'Tối < 300 lx → Bật Đèn',
                          style: TextStyle(fontSize: 12),
                        ),
                        onPressed: () {
                          setDialogState(() {
                            nameCtrl.text = 'Bật đèn khi trời tối';
                            condCtrl.text = 'Ánh sáng < 300';
                            actionCtrl.text = 'Bật Đèn Phòng Khách (ON)';
                          });
                        },
                      ),
                      ActionChip(
                        label: const Text(
                          'Có chuyển động → Bật Đèn',
                          style: TextStyle(fontSize: 12),
                        ),
                        onPressed: () {
                          setDialogState(() {
                            nameCtrl.text = 'Cảnh báo chuyển động PIR';
                            condCtrl.text = 'Chuyển động == 1';
                            actionCtrl.text = 'Bật Đèn Phòng Khách (ON)';
                          });
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameCtrl,
                    style: TextStyle(color: AppColors.getTextPrimary(isDark)),
                    decoration: const InputDecoration(
                      labelText: 'Tên kịch bản',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: DropdownButtonFormField<String>(
                          value: sensorMetric,
                          isExpanded: true,
                          dropdownColor: AppColors.getSurface(isDark),
                          style: TextStyle(
                            color: AppColors.getTextPrimary(isDark),
                            fontSize: 13,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Điều kiện',
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'Nhiệt độ',
                              child: Text('Nhiệt độ'),
                            ),
                            DropdownMenuItem(
                              value: 'Độ ẩm',
                              child: Text('Độ ẩm'),
                            ),
                            DropdownMenuItem(
                              value: 'Ánh sáng',
                              child: Text('Ánh sáng'),
                            ),
                            DropdownMenuItem(
                              value: 'Chuyển động',
                              child: Text('Chuyển động'),
                            ),
                            DropdownMenuItem(
                              value: _timeMetric,
                              child: Text(
                                _timeMetric,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                          onChanged: (val) {
                            if (val != null) {
                              setDialogState(() {
                                sensorMetric = val;
                                syncTextsFromBuilder();
                              });
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (sensorMetric == _timeMetric)
                        Expanded(
                          flex: 3,
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.schedule, size: 18),
                            label: Text(timeText()),
                            onPressed: () async {
                              final picked = await showTimePicker(
                                context: context,
                                initialTime: triggerTime,
                                helpText: 'Chạy hằng ngày lúc',
                                cancelText: 'Hủy',
                                confirmText: 'Chọn',
                                builder: (context, child) => MediaQuery(
                                  data: MediaQuery.of(context)
                                      .copyWith(alwaysUse24HourFormat: true),
                                  child: child!,
                                ),
                              );
                              if (picked == null || !context.mounted) return;
                              setDialogState(() {
                                triggerTime = picked;
                                syncTextsFromBuilder();
                              });
                            },
                          ),
                        )
                      else ...[
                        Expanded(
                          flex: 2,
                          child: DropdownButtonFormField<String>(
                            value: operatorSymbol,
                            dropdownColor: AppColors.getSurface(isDark),
                            style: TextStyle(
                              color: AppColors.getTextPrimary(isDark),
                              fontSize: 13,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'So sánh',
                              isDense: true,
                            ),
                            items: const [
                              DropdownMenuItem(value: '>', child: Text('>')),
                              DropdownMenuItem(value: '<', child: Text('<')),
                              DropdownMenuItem(value: '==', child: Text('==')),
                            ],
                            onChanged: (val) {
                              if (val != null) {
                                setDialogState(() {
                                  operatorSymbol = val;
                                  syncTextsFromBuilder();
                                });
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: thresholdCtrl,
                            keyboardType: TextInputType.number,
                            style: TextStyle(
                              color: AppColors.getTextPrimary(isDark),
                              fontSize: 13,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Ngưỡng',
                              isDense: true,
                            ),
                            onChanged: (_) => syncTextsFromBuilder(),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (_devices.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: DropdownButtonFormField<String>(
                            value: targetDeviceName,
                            dropdownColor: AppColors.getSurface(isDark),
                            style: TextStyle(
                              color: AppColors.getTextPrimary(isDark),
                              fontSize: 13,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Thiết bị thực thi',
                              isDense: true,
                            ),
                            items: _devices
                                .map(
                                  (d) => DropdownMenuItem(
                                    value: d.name,
                                    child: Text(
                                      d.name,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (val) {
                              if (val != null) {
                                setDialogState(() {
                                  targetDeviceName = val;
                                  syncTextsFromBuilder();
                                });
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          flex: 2,
                          child: DropdownButtonFormField<String>(
                            value: targetAction,
                            dropdownColor: AppColors.getSurface(isDark),
                            style: TextStyle(
                              color: AppColors.getTextPrimary(isDark),
                              fontSize: 13,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Lệnh',
                              isDense: true,
                            ),
                            items: const [
                              DropdownMenuItem(value: 'ON', child: Text('Bật')),
                              DropdownMenuItem(
                                value: 'OFF',
                                child: Text('Tắt'),
                              ),
                            ],
                            onChanged: (val) {
                              if (val != null) {
                                setDialogState(() {
                                  targetAction = val;
                                  syncTextsFromBuilder();
                                });
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: condCtrl,
                    style: TextStyle(color: AppColors.getTextPrimary(isDark)),
                    decoration: const InputDecoration(
                      labelText: 'Điều kiện kích hoạt (IF)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: actionCtrl,
                    style: TextStyle(color: AppColors.getTextPrimary(isDark)),
                    decoration: const InputDecoration(
                      labelText: 'Hành động thực thi (THEN)',
                    ),
                  ),
                  if (saveError != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      saveError!,
                      style: TextStyle(
                        color: AppColors.getDanger(isDark),
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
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
                onPressed: saving
                    ? null
                    : () async {
                        if (nameCtrl.text.trim().isEmpty ||
                            condCtrl.text.trim().isEmpty) {
                          setDialogState(
                            () => saveError =
                                'Vui lòng nhập tên kịch bản và điều kiện.',
                          );
                          return;
                        }
                        setDialogState(() {
                          saveError = null;
                          saving = true;
                        });
                        try {
                          await _api.createAutomation(
                            nameCtrl.text.trim(),
                            condCtrl.text.trim(),
                            actionCtrl.text.trim(),
                          );
                        } catch (e) {
                          // Giữ hộp thoại mở để người dùng sửa lại
                          if (!ctx.mounted) return;
                          setDialogState(() {
                            saving = false;
                            saveError = e.toString().replaceFirst(
                              'Exception: ',
                              '',
                            );
                          });
                          return;
                        }
                        if (ctx.mounted) Navigator.pop(ctx);
                        _showSnack('Đã lưu kịch bản vào Database');
                        await _loadData();
                      },
                child: const Text(
                  'Lưu kịch bản',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Provider.of<ThemeProvider>(context).isDarkMode;
    final apiService = Provider.of<ApiService>(context);
    final cyan = AppColors.getPrimary(isDark);
    final canEdit = apiService.currentUserRole.toLowerCase() != 'guest';

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: canEdit
          ? FloatingActionButton.extended(
              heroTag: 'fab_automation',
              backgroundColor: cyan,
              foregroundColor: AppColors.getOnPrimary(isDark),
              onPressed: () => _showAddRuleDialog(isDark),
              icon: const Icon(Icons.add),
              label: const Text(
                'Thêm luật',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            )
          : null,
      body: RefreshIndicator(
        color: cyan,
        onRefresh: _loadData,
        child: _isLoading
            ? Center(child: CircularProgressIndicator(color: cyan))
            : _rules.isEmpty
            ? ListView(
                children: [
                  SizedBox(height: 120),
                  Center(
                    child: Text(
                      'Chưa có kịch bản tự động nào trong Database',
                      style: TextStyle(
                        color: AppColors.getTextSecondary(isDark),
                      ),
                    ),
                  ),
                ],
              )
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
                itemCount: _rules.length,
                itemBuilder: (context, index) {
                  final rule = _rules[index];
                  final id = (rule['id'] ?? '').toString();
                  final active = rule['is_active'] != false;
                  final condText =
                      (rule['condition_text'] ??
                              '${rule['condition_type'] ?? ''} ${rule['operator'] ?? ''} ${rule['threshold'] ?? ''}')
                          .toString();
                  final actionText =
                      (rule['action_text'] ??
                              'Hành động: ${rule['action'] ?? 'ON'}')
                          .toString();

                  return GlassCard(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      gradient: AppColors.getGlass(isDark),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: active ? cyan : AppColors.getBorder(isDark),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.auto_awesome,
                          color: active
                              ? cyan
                              : AppColors.getTextSecondary(isDark),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                rule['name']?.toString() ?? 'Kịch bản',
                                style: TextStyle(
                                  color: AppColors.getTextPrimary(isDark),
                                  fontWeight: FontWeight.w600,
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'IF $condText',
                                style: TextStyle(
                                  color: AppColors.getPrimary(isDark),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (actionText.isNotEmpty)
                                Text(
                                  'THEN $actionText',
                                  style: TextStyle(
                                    color: AppColors.getTextSecondary(isDark),
                                    fontSize: 13,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Switch(
                          value: active,
                          onChanged: canEdit
                              ? (val) async {
                                  setState(() => rule['is_active'] = val);
                                  try {
                                    await _api.toggleAutomation(id, val);
                                  } catch (e) {
                                    setState(() => rule['is_active'] = !val);
                                    _showSnack(
                                      e.toString().replaceFirst(
                                        'Exception: ',
                                        '',
                                      ),
                                      isError: true,
                                    );
                                  }
                                }
                              : null,
                        ),
                        if (canEdit)
                          IconButton(
                            icon: Icon(
                              Icons.delete_outline,
                              color: AppColors.getDanger(isDark),
                              size: 20,
                            ),
                            onPressed: () async {
                              try {
                                await _api.deleteAutomation(id);
                                _loadData();
                              } catch (e) {
                                _showSnack(
                                  e.toString().replaceFirst('Exception: ', ''),
                                  isError: true,
                                );
                              }
                            },
                          ),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }
}
