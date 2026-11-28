import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'app_theme.dart';
import 'ad_manager.dart';
import 'launcher_manager.dart';
import 'screens/splash_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: AppColors.bgDarkest,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  runApp(const FFEmotesApp());
}

class FFEmotesApp extends StatefulWidget {
  const FFEmotesApp({super.key});

  @override
  State<FFEmotesApp> createState() => _FFEmotesAppState();
}

class _FFEmotesAppState extends State<FFEmotesApp> {
  late final AppLifecycleListener _lifecycleListener;

  @override
  void initState() {
    super.initState();
    LauncherManager.initialize();
    AdManager.initialize();
    _lifecycleListener = AppLifecycleListener(
      onResume: () async {
        await LauncherManager.refreshStatus();
        if (!LauncherManager.shouldSuppressAppOpenAd) {
          AdManager.showAppOpenAdIfAvailable();
        }
      },
    );
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FF Skin Emotes',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      home: const SplashScreen(),
    );
  }
}
