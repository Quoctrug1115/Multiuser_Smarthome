import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/smarthome_models.dart';
import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/theme_provider.dart';
import '../utils/scene_format.dart';
import '../widgets/automation/rule_sheet.dart';
import '../widgets/automation/scenes_section.dart';
import '../widgets/glass.dart';
import '../widgets/health/health_sheet.dart';

class AutomationScreen extends StatefulWidget {
  const AutomationScreen({super.key});

  @override
  State<AutomationScreen> createState() => _AutomationScreenState();
}

class _AutomationScreenState extends State<AutomationScreen> {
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
        _devices = switchable([for (final e in results[1]) Device.fromJson(e)]);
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

  Future<void> _addRule() async {
    if (!await showHealthSheet(context, RuleSheet(devices: _devices))) return;
    _showSnack('Đã lưu luật tự động');
    await _loadData();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Provider.of<ThemeProvider>(context).isDarkMode;
    final apiService = Provider.of<ApiService>(context);
    final cyan = AppColors.getPrimary(isDark);
    final canEdit = apiService.currentUserRole.toLowerCase() != 'guest';

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: apiService.isAdmin
          ? FloatingActionButton.extended(
              heroTag: 'fab_automation',
              backgroundColor: cyan,
              foregroundColor: AppColors.getOnPrimary(isDark),
              onPressed: _addRule,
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
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
                children: [
                  if (canEdit)
                    ScenesSection(
                      devices: _devices,
                      canEdit: apiService.isAdmin,
                    ),
                  Text(
                    'Luật tự động (IF - THEN)',
                    style: TextStyle(
                      color: AppColors.getTextPrimary(isDark),
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (_rules.isEmpty)
                    Text(
                      'Chưa có luật tự động nào',
                      style: TextStyle(
                        color: AppColors.getTextSecondary(isDark),
                      ),
                    ),
                  for (final rule in _rules)
                    _ruleCard(rule, isDark, canEdit, apiService.isAdmin),
                ],
              ),
      ),
    );
  }

  Widget _ruleCard(JsonMap rule, bool isDark, bool canToggle, bool canDelete) {
    final cyan = AppColors.getPrimary(isDark);
    final id = (rule['id'] ?? '').toString();
    final active = rule['is_active'] != false;
    final condText =
        (rule['condition_text'] ??
                '${rule['condition_type'] ?? ''} ${rule['operator'] ?? ''} ${rule['threshold'] ?? ''}')
            .toString();
    final actionText =
        (rule['action_text'] ?? 'Hành động: ${rule['action'] ?? 'ON'}')
            .toString();

    return GlassCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: AppColors.getGlass(isDark),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: active ? cyan : AppColors.getBorder(isDark)),
      ),
      child: Row(
        children: [
          Icon(
            Icons.auto_awesome,
            color: active ? cyan : AppColors.getTextSecondary(isDark),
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
            onChanged: canToggle
                ? (val) async {
                    setState(() => rule['is_active'] = val);
                    try {
                      await _api.toggleAutomation(id, val);
                    } catch (e) {
                      setState(() => rule['is_active'] = !val);
                      _showSnack(
                        e.toString().replaceFirst('Exception: ', ''),
                        isError: true,
                      );
                    }
                  }
                : null,
          ),
          if (canDelete)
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
  }
}
