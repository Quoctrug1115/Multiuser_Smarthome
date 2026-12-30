import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import 'health_sheet.dart';

/// Chọn ai trong nhà được xem hoặc nhập giúp một hồ sơ.
class SharingSheet extends StatefulWidget {
  final JsonMap profile;

  const SharingSheet({super.key, required this.profile});

  @override
  State<SharingSheet> createState() => _SharingSheetState();
}

class _SharingSheetState extends State<SharingSheet> {
  final _api = ApiService();
  late final String _id = widget.profile['id'].toString();
  JsonList? _members;
  String? _loadError;

  /// Mã người dùng -> 'view' hoặc 'edit'. Không có là không được xem.
  final Map<String, String> _permissions = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final (members, viewers) = await (
        _api.getHealthMembers(),
        _api.getHealthViewers(_id),
      ).wait;
      if (!mounted) return;
      setState(() {
        _members = members.where((m) => m['is_me'] != true).toList();
        for (final v in viewers) {
          _permissions[v['user_id'].toString()] = v['can_edit'] == true
              ? 'edit'
              : 'view';
        }
      });
    } catch (_) {
      if (mounted) {
        setState(() => _loadError = 'Không tải được danh sách thành viên.');
      }
    }
  }

  Future<void> _save() => _api.saveHealthViewers(_id, [
    // Chỉ gửi người còn trong nhà, để người đã rời đi không chặn việc lưu
    for (final m in _members!)
      if (_permissions[m['id']] case final permission?)
        {'user_id': m['id'], 'can_edit': permission == 'edit'},
  ]);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final members = _members;
    final muted = TextStyle(
      color: AppColors.getTextSecondary(isDark),
      fontSize: 14,
    );
    return HealthSheet(
      title: 'Ai được xem hồ sơ của ${widget.profile['full_name']}',
      hint:
          'Người được chọn sẽ thấy mọi số đo, bệnh nền và nhận cảnh báo. '
          'Khách không bao giờ xem được.'
          '${widget.profile['has_account'] == true ? '' : ' Chủ nhà và Admin luôn xem được hồ sơ này.'}',
      submitLabel: 'Lưu chia sẻ',
      enabled: members != null,
      onSubmit: _save,
      children: [
        if (_loadError != null)
          Text(_loadError!, style: muted)
        else if (members == null)
          Text('Đang tải danh sách thành viên...', style: muted)
        else if (members.isEmpty)
          Text('Trong nhà chưa có thành viên nào khác.', style: muted)
        else
          for (final m in members)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: DropdownButtonFormField<String>(
                initialValue: _permissions[m['id']] ?? 'none',
                isExpanded: true,
                decoration: InputDecoration(labelText: m['name'].toString()),
                items: const [
                  DropdownMenuItem(value: 'none', child: Text('Không xem')),
                  DropdownMenuItem(value: 'view', child: Text('Chỉ xem')),
                  DropdownMenuItem(
                    value: 'edit',
                    child: Text('Xem và nhập giúp'),
                  ),
                ],
                onChanged: (v) {
                  if (v == null || v == 'none') {
                    _permissions.remove(m['id']);
                  } else {
                    _permissions[m['id'].toString()] = v;
                  }
                },
              ),
            ),
      ],
    );
  }
}
