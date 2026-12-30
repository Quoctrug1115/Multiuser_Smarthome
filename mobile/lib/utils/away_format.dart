String _two(int n) => '$n'.padLeft(2, '0');

String _clock(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

/// "08:10", hoặc "08:10 ngày 28/12" khi không phải hôm nay.
String awaySince(DateTime started, DateTime now) {
  final sameDay =
      started.year == now.year &&
      started.month == now.month &&
      started.day == now.day;
  return sameDay
      ? _clock(started)
      : '${_clock(started)} ngày ${_two(started.day)}/${_two(started.month)}';
}

/// Giờ bắt đầu canh, hoặc null khi đã qua thời gian ra khỏi nhà.
String? awayArmsAt(DateTime started, int graceMinutes, DateTime now) {
  final at = started.add(Duration(minutes: graceMinutes));
  return at.isAfter(now) ? _clock(at) : null;
}

/// Nói rõ chỗ nào canh được và chỗ nào không, để không ai tưởng nhầm là an toàn.
({String? ok, String? problem}) awaySensorText(List<dynamic> sensors) {
  if (sensors.isEmpty) {
    return (
      ok: null,
      problem:
          'Nhà chưa có cảm biến chuyển động nào, nên app không báo được khi '
          'có người vào.',
    );
  }
  String rooms(String status) => [
    for (final s in sensors)
      if (s['status'] == status)
        '${s['rooms']}'.isEmpty ? 'chưa gán phòng' : '${s['rooms']}',
  ].join('; ');
  final offline = rooms('offline');
  final noMotion = rooms('no_motion');
  final problems = [
    if (offline.isNotEmpty) '$offline (mất kết nối)',
    if (noMotion.isNotEmpty) '$noMotion (không có số liệu chuyển động)',
  ];
  final ok = rooms('ok');
  return (
    ok: ok.isEmpty ? null : ok,
    problem: problems.isEmpty
        ? null
        : 'Không canh được: ${problems.join('; ')}.',
  );
}
