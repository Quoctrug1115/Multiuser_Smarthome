import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'services/api_service.dart';
import 'services/push_service.dart';
import 'services/sos_service.dart';
import 'services/websocket_service.dart';
import 'theme/app_colors.dart';
import 'theme/app_theme.dart';
import 'theme/theme_provider.dart';
import 'screens/activity_screen.dart';
import 'screens/login_screen.dart';
import 'screens/main_tab_screen.dart';
import 'screens/user_management_screen.dart';
import 'widgets/sos_overlay.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Còn phiên đã lưu thì vào thẳng trang chính
  final hasSession = await ApiService().restoreSession();
  SosService.instance.start();
  PushService.instance.start();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ApiService()),
        ChangeNotifierProvider(create: (_) => WebSocketService()),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
      ],
      child: SmartHomeApp(startOnMain: hasSession),
    ),
  );
}

class SmartHomeApp extends StatefulWidget {
  final bool startOnMain;

  const SmartHomeApp({super.key, this.startOnMain = false});

  @override
  State<SmartHomeApp> createState() => _SmartHomeAppState();
}

class _SmartHomeAppState extends State<SmartHomeApp>
    with WidgetsBindingObserver {
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final api = ApiService();
    api.onSessionExpired = _returnToLogin;
    // Kiểm tra phiên đã lưu ở nền; mất mạng thì vẫn giữ phiên
    if (widget.startOnMain) api.fetchCurrentUser().catchError((_) {});
  }

  void _returnToLogin() {
    WebSocketService().disconnect();
    _navigatorKey.currentState?.pushNamedAndRemoveUntil(
      '/login',
      (route) => false,
    );
    // Nhiều yêu cầu cùng bị từ chối sẽ xếp hàng nhiều thông báo, chỉ giữ một
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _messengerKey.currentState
        ?..clearSnackBars()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
            ),
            backgroundColor: AppColors.accent,
          ),
        );
    });
  }

  @override
  void dispose() {
    ApiService().onSessionExpired = null;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Đang hiện SOS thì nút quay lại của điện thoại không đóng màn hình bên dưới.
  @override
  Future<bool> didPopRoute() async => SosService.instance.visible != null;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final api = ApiService();
    final ws = WebSocketService();
    if (!api.isAuthenticated) return;

    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      ws.disconnect(temporary: true);
    } else if (state == AppLifecycleState.resumed) {
      ws.connect(api.wsUrl);
      SosService.instance.refresh();
      api.fetchCurrentUser().catchError((_) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);

    // Nền trang đặt ở đây; các màn hình để Scaffold trong suốt
    Widget page(Widget child) => DecoratedBox(
      decoration: AppColors.getPage(themeProvider.isDarkMode),
      // Các thẻ kính dùng chung một lần chụp nền để cuộn nhẹ hơn
      child: BackdropGroup(child: child),
    );

    final routes = <String, WidgetBuilder>{
      '/login': (context) => page(const LoginScreen()),
      '/main': (context) => page(const MainTabScreen()),
      '/users': (context) => page(const UserManagementScreen()),
      '/activity': (context) => page(const ActivityScreen()),
    };
    final firstRoute = widget.startOnMain ? '/main' : '/login';

    return MaterialApp(
      navigatorKey: _navigatorKey,
      scaffoldMessengerKey: _messengerKey,
      title: 'SmartHome',
      debugShowCheckedModeBanner: false,
      locale: const Locale('vi'),
      supportedLocales: const [Locale('vi')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      themeMode: themeProvider.themeMode,
      theme: buildAppTheme(false),
      darkTheme: buildAppTheme(true),
      builder: (context, child) => SosHost(child: child!),
      initialRoute: firstRoute,
      routes: routes,
      // Trên web, địa chỉ cũ (#/login) không được đè lên lựa chọn ở trên
      onGenerateInitialRoutes: (_) => [
        MaterialPageRoute(
          settings: RouteSettings(name: firstRoute),
          builder: routes[firstRoute]!,
        ),
      ],
    );
  }
}
