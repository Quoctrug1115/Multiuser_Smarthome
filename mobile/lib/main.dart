import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'services/api_service.dart';
import 'services/websocket_service.dart';
import 'theme/app_colors.dart';
import 'theme/app_theme.dart';
import 'theme/theme_provider.dart';
import 'screens/login_screen.dart';
import 'screens/main_tab_screen.dart';
import 'screens/user_management_screen.dart';

void main() {
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ApiService()),
        ChangeNotifierProvider(create: (_) => WebSocketService()),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
      ],
      child: const SmartHomeApp(),
    ),
  );
}

class SmartHomeApp extends StatefulWidget {
  const SmartHomeApp({super.key});

  @override
  State<SmartHomeApp> createState() => _SmartHomeAppState();
}

class _SmartHomeAppState extends State<SmartHomeApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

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

    return MaterialApp(
      title: 'SmartHome',
      debugShowCheckedModeBanner: false,
      themeMode: themeProvider.themeMode,
      theme: buildAppTheme(false),
      darkTheme: buildAppTheme(true),
      initialRoute: '/login',
      routes: {
        '/login': (context) => page(const LoginScreen()),
        '/main': (context) => page(const MainTabScreen()),
        '/users': (context) => page(const UserManagementScreen()),
      },
    );
  }
}
