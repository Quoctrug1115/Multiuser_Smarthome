import 'package:flutter/material.dart';

import '../../models/smarthome_models.dart';
import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../utils/health_format.dart';
import '../../utils/scene_format.dart';
import '../glass.dart';
import '../health/health_sheet.dart';
import 'scene_sheet.dart';

/// Tăng lên mỗi khi thêm, sửa, xóa kịch bản, để màn Tổng quan tải lại theo.
final _scenesChanged = ValueNotifier(0);

/// Tải và chạy kịch bản một chạm, dùng chung cho hai chỗ hiển thị bên dưới.
mixin _Scenes<T extends StatefulWidget> on State<T> {
  JsonList? scenes;
  String? error;
  String? runningId;

  @override
  void initState() {
    super.initState();
    _scenesChanged.addListener(load);
    load();
  }

  @override
  void dispose() {
    _scenesChanged.removeListener(load);
    super.dispose();
  }

  Future<void> load() async {
    try {
      final list = await ApiService().getScenes();
      if (mounted) {
        setState(() {
          scenes = list;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = healthErrorText(e));
    }
  }

  void say(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        backgroundColor: isError ? AppColors.accent : AppColors.secondary,
      ),
    );
  }

  Future<void> run(JsonMap scene) async {
    final name = scene['name'].toString();
    setState(() => runningId = scene['id'].toString());
    try {
      final result = await ApiService().runScene(scene['id'].toString());
      say(
        describeRun(name, result),
        isError: (result['missed'] as List).isNotEmpty,
      );
    } catch (e) {
      say(healthErrorText(e), isError: true);
    } finally {
      if (mounted) setState(() => runningId = null);
    }
  }
}

/// Hàng nút chạy nhanh trên màn Tổng quan. Chưa có kịch bản thì không hiện.
class SceneBar extends StatefulWidget {
  const SceneBar({super.key});

  @override
  State<SceneBar> createState() => _SceneBarState();
}

class _SceneBarState extends State<SceneBar> with _Scenes {
  @override
  Widget build(BuildContext context) {
    final list = scenes ?? const [];
    if (list.isEmpty) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Kịch bản một chạm',
            style: TextStyle(
              color: AppColors.getTextPrimary(isDark),
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in list)
                OutlinedButton.icon(
                  onPressed: runningId == null ? () => run(s) : null,
                  icon: const Icon(Icons.play_arrow, size: 18),
                  label: Text(s['name'].toString()),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Mục kịch bản một chạm trên màn Tự động: chạy, thêm, sửa, xóa.
class ScenesSection extends StatefulWidget {
  final List<Device> devices;
  final bool canEdit;

  const ScenesSection({
    super.key,
    required this.devices,
    required this.canEdit,
  });

  @override
  State<ScenesSection> createState() => _ScenesSectionState();
}

class _ScenesSectionState extends State<ScenesSection> with _Scenes {
  Future<void> _edit({
    String? id,
    String name = '',
    Map<String, bool> actions = const {},
  }) async {
    final saved = await showHealthSheet(
      context,
      SceneSheet(id: id, name: name, actions: actions, devices: widget.devices),
    );
    if (saved) _scenesChanged.value++;
  }

  Future<void> _delete(JsonMap scene) async {
    final agreed = await confirmHealthDelete(
      context,
      'Xóa kịch bản "${scene['name']}"?',
      'Thiết bị vẫn giữ nguyên, chỉ xóa nút bấm này.',
    );
    if (!agreed) return;
    try {
      await ApiService().deleteScene(scene['id'].toString());
      _scenesChanged.value++;
    } catch (e) {
      say(healthErrorText(e), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = TextStyle(
      color: AppColors.getTextSecondary(isDark),
      fontSize: 14,
    );
    final list = scenes;
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(16),
      decoration: AppColors.getCard(isDark),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Text(
                'Kịch bản một chạm',
                style: TextStyle(
                  color: AppColors.getTextPrimary(isDark),
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (widget.canEdit && (list ?? const []).isNotEmpty)
                TextButton.icon(
                  onPressed: _edit,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Thêm kịch bản'),
                ),
            ],
          ),
          const SizedBox(height: 4),
          if (error != null)
            Text(error!, style: TextStyle(color: AppColors.getDanger(isDark)))
          else if (list == null)
            Text('Đang tải kịch bản...', style: muted)
          else if (list.isEmpty) ...[
            Text(
              widget.canEdit
                  ? 'Một nút bật hoặc tắt nhiều thiết bị. Chọn một mẫu rồi sửa '
                        'theo nhà bạn:'
                  : 'Chủ nhà chưa tạo kịch bản nào.',
              style: muted,
            ),
            if (widget.canEdit) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final t in sceneTemplates)
                    OutlinedButton.icon(
                      onPressed: () => _edit(
                        name: t,
                        actions: templateActions(t, widget.devices),
                      ),
                      icon: const Icon(Icons.add, size: 18),
                      label: Text(t),
                    ),
                ],
              ),
            ],
          ] else
            for (final s in list) _row(s, isDark, muted),
        ],
      ),
    );
  }

  Widget _row(JsonMap scene, bool isDark, TextStyle muted) {
    final id = scene['id'].toString();
    final name = scene['name'].toString();
    return Column(
      children: [
        const Divider(height: 17),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: TextStyle(
                      color: AppColors.getTextPrimary(isDark),
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(describeScene(scene), style: muted),
                ],
              ),
            ),
            if (widget.canEdit)
              PopupMenuButton<String>(
                tooltip: 'Thao tác khác với $name',
                onSelected: (choice) => choice == 'edit'
                    ? _edit(
                        id: id,
                        name: name,
                        actions: {
                          for (final a in scene['actions'] as List)
                            a['device_id'].toString(): a['is_on'] == true,
                        },
                      )
                    : _delete(scene),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Sửa')),
                  PopupMenuItem(value: 'delete', child: Text('Xóa')),
                ],
              ),
            IconButton.filled(
              tooltip: 'Chạy $name',
              onPressed: runningId == null ? () => run(scene) : null,
              icon: const Icon(Icons.play_arrow),
            ),
          ],
        ),
      ],
    );
  }
}
