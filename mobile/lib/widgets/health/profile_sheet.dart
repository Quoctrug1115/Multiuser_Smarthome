import 'package:flutter/material.dart';

import '../../services/api_service.dart';
import '../../utils/health_format.dart';
import 'health_sheet.dart';

/// Tạo hoặc sửa hồ sơ sức khỏe.
class ProfileSheet extends StatefulWidget {
  /// Có thì sửa hồ sơ này, không thì tạo mới.
  final JsonMap? profile;
  final bool forSelf;
  final ValueChanged<String> onSaved;

  const ProfileSheet({
    super.key,
    this.profile,
    this.forSelf = false,
    required this.onSaved,
  });

  @override
  State<ProfileSheet> createState() => _ProfileSheetState();
}

class _ProfileSheetState extends State<ProfileSheet> {
  late final _name = _controller(
    'full_name',
    widget.forSelf ? ApiService().userProfile?.name : null,
  );
  late final _birth = TextEditingController(
    text: widget.profile == null
        ? ''
        : formatHealthDate(DateTime.parse(widget.profile!['birth_date'])),
  );
  late final _height = TextEditingController(
    text: widget.profile?['height_cm'] is num
        ? formatHealthNumber(widget.profile!['height_cm'])
        : '',
  );
  late final _conditions = _controller('conditions');
  late final _contactName = _controller('emergency_name');
  late final _contactPhone = _controller('emergency_phone');
  late String _sex = widget.profile?['sex']?.toString() ?? '';

  TextEditingController _controller(String key, [String? fallback]) =>
      TextEditingController(
        text: (widget.profile?[key] ?? fallback ?? '').toString(),
      );

  @override
  void dispose() {
    for (final c in [
      _name,
      _birth,
      _height,
      _conditions,
      _contactName,
      _contactPhone,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final id = await ApiService().saveHealthProfile({
      'for_self': widget.forSelf,
      'full_name': _name.text,
      'birth_date': parseHealthBirthDate(_birth.text),
      'sex': _sex.isEmpty ? null : _sex,
      'height_cm': parseHealthNumber(_height.text),
      'conditions': _conditions.text,
      'emergency_name': _contactName.text,
      'emergency_phone': _contactPhone.text,
    }, id: widget.profile?['id']?.toString());
    widget.onSaved(id);
  }

  @override
  Widget build(BuildContext context) {
    final own = widget.forSelf || widget.profile?['is_mine'] == true;
    return HealthSheet(
      title: widget.profile != null
          ? 'Sửa hồ sơ sức khỏe'
          : widget.forSelf
          ? 'Tạo hồ sơ của tôi'
          : 'Thêm hồ sơ người thân',
      hint: own
          ? 'Chỉ mình bạn xem được, cho tới khi bạn chia sẻ với người khác.'
          : 'Dành cho người không có tài khoản, như ông bà hoặc trẻ nhỏ. '
                'Chủ nhà và Admin cùng quản lý hồ sơ này.',
      submitLabel: 'Lưu hồ sơ',
      onSubmit: _save,
      children: [
        HealthField(label: 'Họ tên', controller: _name, maxLength: 100),
        HealthField(
          label: 'Ngày sinh (ngày/tháng/năm)',
          controller: _birth,
          example: '25/12/1960',
          keyboard: TextInputType.datetime,
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: DropdownButtonFormField<String>(
            initialValue: _sex,
            decoration: const InputDecoration(labelText: 'Giới tính'),
            items: const [
              DropdownMenuItem(value: '', child: Text('Không ghi')),
              DropdownMenuItem(value: 'female', child: Text('Nữ')),
              DropdownMenuItem(value: 'male', child: Text('Nam')),
              DropdownMenuItem(value: 'other', child: Text('Khác')),
            ],
            onChanged: (v) => _sex = v ?? '',
          ),
        ),
        HealthField.number(label: 'Chiều cao (cm)', controller: _height),
        HealthField(
          label: 'Bệnh nền, dị ứng, lưu ý',
          controller: _conditions,
          maxLines: 3,
          maxLength: 1000,
        ),
        HealthField(
          label: 'Người liên hệ khẩn cấp',
          controller: _contactName,
          maxLength: 100,
        ),
        HealthField(
          label: 'Số điện thoại khẩn cấp',
          controller: _contactPhone,
          keyboard: TextInputType.phone,
          maxLength: 30,
        ),
      ],
    );
  }
}
