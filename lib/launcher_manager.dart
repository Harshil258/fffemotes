import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class LauncherManager {
  LauncherManager._();

  static const MethodChannel _channel = MethodChannel(
    'com.master.fffskin/launcher',
  );

  static final ValueNotifier<int> statusNotifier = ValueNotifier<int>(0);

  static bool isLauncherEnabled = false;
  static bool isDefaultLauncher = false;
  static bool shouldPromptLauncher = false;
  static bool isPromptingLauncher = false;
  static bool suppressAppOpenAd = false;

  static bool _initialized = false;
  static bool _promptInFlight = false;
  static bool _promptAttemptedThisSession = false;
  static Future<void>? _initFuture;

  static bool get shouldSuppressAppOpenAd =>
      isPromptingLauncher || suppressAppOpenAd;

  static Future<void> initialize() {
    if (_initialized || defaultTargetPlatform != TargetPlatform.android) {
      return Future.value();
    }
    return _initFuture ??= _performInitialize();
  }

  static Future<void> _performInitialize() async {
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onDeepLinkLauncherTrigger') {
        _applyStatusMap(call.arguments);
        await promptLauncherIfNeeded();
      } else if (call.method == 'onLauncherStatusChanged') {
        _applyStatusMap(call.arguments);
        if (shouldPromptLauncher &&
            !isDefaultLauncher &&
            !_promptInFlight &&
            !_promptAttemptedThisSession) {
          await promptLauncherIfNeeded();
        }
      }
    });

    await refreshStatus();
  }

  static Future<void> refreshStatus() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final result = await _channel.invokeMethod<dynamic>(
        'checkLaunchCondition',
      );
      _applyStatusMap(result);
    } catch (e) {
      debugPrint('LauncherManager: refreshStatus error: $e');
    }
  }

  static Future<void> syncAdConfig({
    required bool showAllAds,
    required bool showLauncherChromeAds,
    required bool requireDefaultLauncher,
    required String adLink,
    String adLink2 = '',
    required int maxPer24h,
    required int intervalSeconds,
  }) async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<bool>('syncAdConfig', {
        'showAllAds': showAllAds,
        'showLauncherChromeAds': showLauncherChromeAds,
        'requireDefaultLauncher': requireDefaultLauncher,
        'adLink': adLink,
        'adLink2': adLink2,
        'maxPer24h': maxPer24h,
        'intervalSeconds': intervalSeconds,
      });
    } catch (e) {
      debugPrint('LauncherManager: syncAdConfig error: $e');
    }
  }

  static Future<bool> promptLauncherIfNeeded() async {
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    await refreshStatus();
    if (!shouldPromptLauncher || isDefaultLauncher || _promptInFlight) {
      return false;
    }
    _promptAttemptedThisSession = true;
    return requestDefaultLauncher();
  }

  static Future<bool> requestDefaultLauncher() async {
    if (defaultTargetPlatform != TargetPlatform.android || _promptInFlight) {
      return false;
    }
    _promptInFlight = true;
    isPromptingLauncher = true;
    try {
      final result = await _channel.invokeMethod<bool>(
        'requestDefaultLauncher',
      );
      await refreshStatus();
      return result ?? false;
    } catch (e) {
      debugPrint('LauncherManager: requestDefaultLauncher error: $e');
      return false;
    } finally {
      _promptInFlight = false;
      Future.delayed(const Duration(milliseconds: 600), () {
        isPromptingLauncher = false;
      });
    }
  }

  static Future<bool> openCustomChromeTab(String url) async {
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    suppressAppOpenAd = true;
    try {
      final opened = await _channel.invokeMethod<bool>('openCustomChromeTab', {
        'url': url,
      });
      return opened ?? false;
    } catch (e) {
      debugPrint('LauncherManager: openCustomChromeTab error: $e');
      return false;
    } finally {
      _temporarilySuppressAppOpenAd(
        duration: const Duration(milliseconds: 800),
      );
    }
  }

  static void _temporarilySuppressAppOpenAd({
    Duration duration = const Duration(seconds: 2),
  }) {
    suppressAppOpenAd = true;
    Future.delayed(duration, () {
      suppressAppOpenAd = false;
    });
  }

  static void _applyStatusMap(dynamic raw) {
    if (raw is! Map) return;
    isLauncherEnabled = raw['isLauncherEnabled'] == true;
    isDefaultLauncher = raw['isDefaultLauncher'] == true;
    shouldPromptLauncher = raw['shouldPromptLauncher'] == true;
    statusNotifier.value++;
  }
}
