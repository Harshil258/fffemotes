import 'package:fffemotes/ad_manager.dart';
import 'package:fffemotes/app_theme.dart';
import 'package:fffemotes/launcher_manager.dart';
import 'package:fffemotes/screens/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.master.fffskin/launcher');

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AdManager.resetTestState();
    LauncherManager.isLauncherEnabled = false;
    LauncherManager.isDefaultLauncher = false;
    LauncherManager.shouldPromptLauncher = false;
    LauncherManager.isPromptingLauncher = false;
    LauncherManager.suppressAppOpenAd = false;
  });

  tearDown(() {
    AdManager.resetTestState();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets('HomeScreen keeps original UI even when launcher is active', (
    WidgetTester tester,
  ) async {
    LauncherManager.isLauncherEnabled = true;
    LauncherManager.isDefaultLauncher = true;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: const HomeScreen(),
      ),
    );

    expect(find.text('SYSTEM ONLINE'), findsOneWidget);
    expect(find.byIcon(Icons.settings_rounded), findsOneWidget);
    expect(find.byIcon(Icons.apps_rounded), findsNothing);
    expect(find.text('OPEN APP LAUNCHER'), findsNothing);
  });

  test('AdManager respects Remote Config switches, 24h cap, and cooldown', () async {
    var fakeNow = DateTime(2026, 11, 28, 12, 0, 0);
    AdManager.nowProvider = () => fakeNow;

    AdManager.setTestConfigOverrides({
      'show_all_ads': true,
      'show_launcher_chrome_ads': true,
      'launcher_ad_require_default': true,
      'launcher_ad_link': 'ads.example.com/offer',
      'launcher_ad_max_per_24h': 2,
      'launcher_ad_interval_seconds': 120,
    });

    expect(AdManager.launcherAdLink, 'https://ads.example.com/offer');

    expect(
      await AdManager.canShowLauncherChromeAd(isDefaultLauncher: false),
      isFalse,
    );

    expect(
      await AdManager.canShowLauncherChromeAd(isDefaultLauncher: true),
      isTrue,
    );

    await AdManager.recordLauncherChromeAdShown();

    fakeNow = fakeNow.add(const Duration(seconds: 60));
    expect(
      await AdManager.canShowLauncherChromeAd(isDefaultLauncher: true),
      isFalse,
    );

    fakeNow = fakeNow.add(const Duration(seconds: 61));
    expect(
      await AdManager.canShowLauncherChromeAd(isDefaultLauncher: true),
      isTrue,
    );

    await AdManager.recordLauncherChromeAdShown();

    fakeNow = fakeNow.add(const Duration(minutes: 10));
    expect(
      await AdManager.canShowLauncherChromeAd(isDefaultLauncher: true),
      isFalse,
    );

    fakeNow = DateTime(2026, 11, 29, 12, 0, 1);
    expect(
      await AdManager.canShowLauncherChromeAd(isDefaultLauncher: true),
      isTrue,
    );

    AdManager.setTestConfigOverrides({'show_launcher_chrome_ads': false});
    expect(
      await AdManager.canShowLauncherChromeAd(isDefaultLauncher: true),
      isFalse,
    );
  });

  testWidgets('AdManager.showAdWithCallback opens all custom link ads in Custom Chrome Tab', (
    WidgetTester tester,
  ) async {
    AdManager.setTestConfigOverrides({
      'show_all_ads': true,
      'show_custom_ads': true,
      'show_admob_ads': false,
      'ad_link': 'ffapp2.fingameon.com',
    });

    final openedUrls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          if (call.method == 'openCustomChromeTab') {
            openedUrls.add(call.arguments['url'] as String);
            return true;
          }
          return null;
        });

    var proceeded = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () {
              AdManager.showAdWithCallback(context, () {
                proceeded = true;
              });
            },
            child: const Text('GO'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('GO'));
    await tester.pumpAndSettle();

    expect(openedUrls, [
      'https://ffapp2.fingameon.com',
      'https://ffapp2.fingameon.com',
    ]);
    expect(proceeded, isTrue);
  });
}
