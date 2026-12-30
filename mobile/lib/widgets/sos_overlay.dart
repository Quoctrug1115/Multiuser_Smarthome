import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/api_service.dart';
import '../services/sos_service.dart';
import '../utils/health_format.dart';

/// Đặt trên mọi màn hình: khi có SOS thì phủ kín, che cả hộp thoại đang mở.
class SosHost extends StatelessWidget {
  final Widget child;

  const SosHost({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final sos = SosService.instance;
    return ListenableBuilder(
      listenable: sos,
      child: child,
      builder: (context, child) {
        final event = sos.visible;
        return Stack(
          children: [
            ExcludeFocus(excluding: event != null, child: child!),
            if (event != null)
              Positioned.fill(
                child: BlockSemantics(
                  child: SosOverlay(key: ValueKey(event['id']), event: event),
                ),
              ),
          ],
        );
      },
    );
  }
}

class SosOverlay extends StatefulWidget {
  final JsonMap event;

  const SosOverlay({super.key, required this.event});

  @override
  State<SosOverlay> createState() => _SosOverlayState();
}

class _SosOverlayState extends State<SosOverlay> {
  static const _red = Color(0xFF7A1420);

  Timer? _buzz;
  bool _isSending = false;
  String? _error;

  String get _id => widget.event['id'].toString();
  bool get _isHandled => widget.event['handled_at'] != null;

  @override
  void initState() {
    super.initState();
    if (_isHandled) return;
    HapticFeedback.vibrate();
    _buzz = Timer.periodic(
      const Duration(seconds: 2),
      (_) => HapticFeedback.vibrate(),
    );
  }

  @override
  void didUpdateWidget(SosOverlay old) {
    super.didUpdateWidget(old);
    if (_isHandled) _buzz?.cancel();
  }

  @override
  void dispose() {
    _buzz?.cancel();
    super.dispose();
  }

  Future<void> _accept() async {
    setState(() {
      _isSending = true;
      _error = null;
    });
    String? error;
    try {
      await SosService.instance.handle(_id);
    } catch (e) {
      error = healthErrorText(e);
    }
    if (!mounted) return;
    setState(() {
      _isSending = false;
      _error = error;
    });
  }

  Future<void> _call(String phone) async {
    final number = phone.replaceAll(RegExp(r'[^\d+]'), '');
    var opened = false;
    try {
      opened = await launchUrl(Uri(scheme: 'tel', path: number));
    } catch (_) {}
    if (!opened && mounted) {
      setState(() => _error = 'Máy này không gọi được. Hãy gọi số $phone.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final event = widget.event;
    final rooms = '${event['rooms'] ?? ''}';
    const strong = TextStyle(fontSize: 18, fontWeight: FontWeight.w600);

    return Material(
      color: _red,
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: Colors.white, fontSize: 18),
        textAlign: TextAlign.center,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const CircleAvatar(
                      radius: 40,
                      backgroundColor: Colors.white,
                      child: Icon(Icons.sos, color: _red, size: 44),
                    ),
                    const SizedBox(height: 20),
                    Semantics(
                      liveRegion: true,
                      header: true,
                      child: Text(
                        _isHandled
                            ? 'Đã có người xử lý'
                            : 'Có người bấm nút SOS',
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (rooms.isNotEmpty) Text(rooms, style: strong),
                    Text('Lúc ${formatHealthTime(event['created_at'])}'),
                    if (_isHandled) ...[
                      const SizedBox(height: 8),
                      Text(
                        '${event['handled_by'] ?? 'Một thành viên'} đang xử lý',
                        style: strong,
                      ),
                    ],
                    const SizedBox(height: 24),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: _red,
                        disabledBackgroundColor: Colors.white70,
                        disabledForegroundColor: _red,
                        minimumSize: const Size.fromHeight(56),
                        textStyle: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      onPressed: _isHandled
                          ? () => SosService.instance.close(_id)
                          : _isSending
                          ? null
                          : _accept,
                      child: Text(_isHandled ? 'Đóng' : 'Tôi đang xử lý'),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          _error!,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    _callButton('Gọi cấp cứu 115', '115'),
                    for (final c in event['contacts'] as List? ?? const []) ...[
                      const SizedBox(height: 12),
                      _callButton(
                        'Gọi ${c['name'] ?? 'người liên hệ'} '
                            '(${c['profile_name']})\n${c['phone']}',
                        '${c['phone']}',
                      ),
                    ],
                    const SizedBox(height: 20),
                    const Text(
                      'Nút SOS chỉ báo cho người nhà, không tự gọi cấp cứu. '
                      'Nếu nguy hiểm tính mạng, hãy gọi 115 ngay.',
                      style: TextStyle(fontSize: 14),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _callButton(String label, String phone) => OutlinedButton.icon(
    style: OutlinedButton.styleFrom(
      foregroundColor: Colors.white,
      side: const BorderSide(color: Colors.white70),
      minimumSize: const Size.fromHeight(52),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    ),
    onPressed: () => _call(phone),
    icon: const Icon(Icons.phone, size: 20),
    label: Text(label, textAlign: TextAlign.center),
  );
}
