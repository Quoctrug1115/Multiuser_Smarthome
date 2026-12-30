import '../models/smarthome_models.dart';

/// Ba mẫu tạo nhanh kịch bản một chạm.
const sceneTemplates = ['Đi ngủ', 'Ra khỏi nhà', 'Về nhà'];

/// Thiết bị bật/tắt được, giống cách máy chủ lọc.
List<Device> switchable(List<Device> devices) => [
  for (final d in devices)
    if (!{'sensor', 'dht22'}.contains(d.deviceType.trim().toLowerCase())) d,
];

/// Về nhà thì bật đèn, hai mẫu còn lại tắt hết. Người dùng sửa lại được trước
/// khi lưu.
Map<String, bool> templateActions(String template, List<Device> devices) {
  final goingHome = template == 'Về nhà';
  final light = RegExp('light|led|đèn', caseSensitive: false);
  return {
    for (final d in switchable(devices))
      if (!goingHome || light.hasMatch('${d.deviceType} ${d.name}'))
        d.id: goingHome,
  };
}

/// "Bật Đèn khách. Tắt Quạt, Đèn ngủ."
String describeScene(Map<String, dynamic> scene) {
  final actions = (scene['actions'] as List).cast<Map>();
  String names(bool isOn) => actions
      .where((a) => a['is_on'] == isOn)
      .map((a) => a['device'])
      .join(', ');
  final parts = [
    if (names(true).isNotEmpty) 'Bật ${names(true)}.',
    if (names(false).isNotEmpty) 'Tắt ${names(false)}.',
  ];
  return parts.isEmpty
      ? 'Các thiết bị của kịch bản này đã bị xóa.'
      : parts.join(' ');
}

String describeRun(String name, Map<String, dynamic> result) {
  final sent = result['sent'] as int;
  final missed = (result['missed'] as List).join(', ');
  final text = sent > 0
      ? 'Đã gửi lệnh "$name" tới $sent thiết bị.'
      : 'Chưa gửi được lệnh "$name".';
  return missed.isEmpty ? text : '$text Mất kết nối: $missed.';
}
