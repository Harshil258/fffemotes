import 'dart:convert';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'launcher_manager.dart';
import 'screens/interstitial_ad_screen.dart';

class AdManager {
  AdManager._();

  static bool _firebaseInitialized = false;
  static Future<void>? _initFuture;
  static InterstitialAd? _interstitialAd;
  static bool _isAdLoading = false;
  static final List<VoidCallback> _pendingInterstitialCompleters = [];

  // App Open Ad variables
  static AppOpenAd? _appOpenAd;
  static bool _isAppOpenAdLoading = false;
  static DateTime? _appOpenLoadTime;
  static bool _isShowingAd = false; // Flag to prevent multiple full-screen ads overlapping

  // In-memory cache of parsed ads_config JSON
  static Map<String, dynamic> _configMap = {};

  static const Map<String, dynamic> _defaultConfig = {
    'show_all_ads': true,
    'show_admob_ads': true,
    'show_custom_ads': true,
    'show_launcher_chrome_ads': true,
    'launcher_ad_require_default': true,
    'launcher_ad_link': '',
    'launcher_ad_link_2': '',
    'launcher_ad_max_per_24h': 5,
    'launcher_ad_interval_seconds': 60,
    'ad_interval': 1,
    'ad_link': 'https://ffapp2.fingameon.com/',
    'ad_link_2': '',
    'privacy_policy_url':
        'https://www.freeprivacypolicy.com/live/0a4f154b-26a7-44cc-84e5-3eb50bdfd161',
    'app_open_id':
        '/22846411849,23364074845/23364074845_com.master.fffskin_appopen',
    'banner_id':
        '/22846411849,23364074845/23364074845_com.master.fffskin_banner',
    'rewarded_id':
        '/22846411849,23364074845/23364074845_com.master.fffskin_rewarded',
    'interstitial_id':
        '/22846411849,23364074845/23364074845_com.master.fffskin_inter',
    'native_id':
        '/22846411849,23364074845/23364074845_com.master.fffskin_native',
  };

  static const String _keyLauncherAdTimestamps =
      'ff_launcher_chrome_ad_timestamps';
  static const String _keyCustomTabOpenCount = 'ff_custom_tab_open_count';
  static const int _twentyFourHoursMs = 24 * 60 * 60 * 1000;

  @visibleForTesting
  static DateTime Function() nowProvider = DateTime.now;

  @visibleForTesting
  static void setTestConfigOverrides(Map<String, dynamic> overrides) {
    _configMap = {
      ..._defaultConfig,
      ...overrides,
    };
  }

  @visibleForTesting
  static void resetTestState() {
    _firebaseInitialized = false;
    _initFuture = null;
    _configMap = Map<String, dynamic>.from(_defaultConfig);
    nowProvider = DateTime.now;
  }

  /// Helper to reliably parse booleans from bool, int, or string
  static bool _toBool(dynamic val, bool defaultVal) {
    if (val == null) return defaultVal;
    if (val is bool) return val;
    if (val is num) return val != 0;
    if (val is String) {
      final lower = val.trim().toLowerCase();
      if (lower == 'true' || lower == '1' || lower == 'yes' || lower == 'on') return true;
      if (lower == 'false' || lower == '0' || lower == 'no' || lower == 'off') return false;
    }
    return defaultVal;
  }

  /// Helper to reliably parse integers from int, num, or string
  static int _toInt(dynamic val, int defaultVal) {
    if (val == null) return defaultVal;
    if (val is int) return val;
    if (val is num) return val.toInt();
    if (val is String) {
      final parsed = int.tryParse(val.trim());
      if (parsed != null) return parsed;
      final parsedDouble = double.tryParse(val.trim());
      if (parsedDouble != null) return parsedDouble.toInt();
    }
    return defaultVal;
  }

  /// Initialize Firebase Core, Remote Config, and AdMob SDK (idempotent)
  static Future<void> initialize() {
    return _initFuture ??= _performInitialize();
  }

  static Future<void> _performInitialize() async {
    _configMap = Map<String, dynamic>.from(_defaultConfig);

    try {
      WidgetsFlutterBinding.ensureInitialized();
      await Firebase.initializeApp();
      _firebaseInitialized = true;
      debugPrint("AdManager: Firebase successfully initialized.");

      final remoteConfig = FirebaseRemoteConfig.instance;
      await remoteConfig.setConfigSettings(RemoteConfigSettings(
        fetchTimeout: const Duration(seconds: 3),
        minimumFetchInterval: const Duration(seconds: 0),
      ));

      await remoteConfig.setDefaults({
        'ads_config': jsonEncode(_defaultConfig),
        'show_all_ads': true,
        'show_admob_ads': true,
        'show_custom_ads': true,
        'show_launcher_chrome_ads': true,
        'launcher_ad_require_default': true,
        'launcher_ad_link': _defaultConfig['launcher_ad_link'],
        'launcher_ad_link_2': _defaultConfig['launcher_ad_link_2'],
        'launcher_ad_max_per_24h': _defaultConfig['launcher_ad_max_per_24h'],
        'launcher_ad_interval_seconds':
            _defaultConfig['launcher_ad_interval_seconds'],
        'ad_interval': 1,
        'ad_link': _defaultConfig['ad_link'],
        'ad_link_2': _defaultConfig['ad_link_2'],
        'privacy_policy_url': _defaultConfig['privacy_policy_url'],
        'app_open_id': _defaultConfig['app_open_id'],
        'banner_id': _defaultConfig['banner_id'],
        'rewarded_id': _defaultConfig['rewarded_id'],
        'interstitial_id': _defaultConfig['interstitial_id'],
        'admob_interstitial_id': _defaultConfig['interstitial_id'],
        'native_id': _defaultConfig['native_id'],
      });

      // Parse defaults/cached remote values immediately before network fetch
      _parseRemoteConfig();
      await _syncLauncherConfigToNative();

      // Fetch latest config values from Firebase with a short timeout
      try {
        await remoteConfig.fetchAndActivate();
        _parseRemoteConfig();
        await _syncLauncherConfigToNative();
        debugPrint("AdManager: Remote Config fetchAndActivate succeeded.");
      } catch (fetchErr) {
        debugPrint("AdManager: fetchAndActivate error: $fetchErr");
      }

      debugPrint("AdManager: Active Config -> all=$isAllAdsEnabled, admob=$isAdmobAdsEnabled, custom=$isCustomAdsEnabled");
    } catch (e) {
      debugPrint("AdManager: Firebase or Remote Config failed to initialize: $e");
      debugPrint("AdManager: Using local default config values.");
      await _syncLauncherConfigToNative();
    }

    // Delay MobileAds SDK initialization slightly so MainActivity draws & gains
    // window focus before AdMob loads WebView/Chromium on cold start.
    Future<void>.delayed(const Duration(milliseconds: 2500), () {
      MobileAds.instance.initialize().then((_) {
        debugPrint("AdManager: Google Mobile Ads successfully initialized.");
        if (isAllAdsEnabled && isAdmobAdsEnabled) {
          loadInterstitialAd();
          loadAppOpenAd();
        }
      }).catchError((e) {
        debugPrint("AdManager: Google Mobile Ads initialization error: $e");
      });
    });
  }

  /// Parse the single 'ads_config' JSON or standalone keys
  static void _parseRemoteConfig() {
    if (!_firebaseInitialized) return;
    try {
      final remoteConfig = FirebaseRemoteConfig.instance;

      // 1. Check if single JSON parameter 'ads_config' exists
      final rawAdsConfig = remoteConfig.getString('ads_config').trim();
      if (rawAdsConfig.isNotEmpty) {
        try {
          final decoded = jsonDecode(rawAdsConfig);
          if (decoded is Map<String, dynamic>) {
            decoded.forEach((key, value) {
              _configMap[key] = value;
            });
          }
        } catch (e) {
          debugPrint("AdManager: Failed to parse ads_config JSON: $e");
        }
      }

      // 2. Check individual parameters from Remote Config
      final allValues = remoteConfig.getAll();
      for (final entry in allValues.entries) {
        if (entry.key == 'ads_config') continue;
        if (entry.value.source == ValueSource.valueRemote) {
          _configMap[entry.key] = entry.value.asString();
        }
      }

      // Support legacy admob_interstitial_id key if interstitial_id not set
      final legacyInterId = remoteConfig.getString('admob_interstitial_id').trim();
      if (legacyInterId.isNotEmpty && (_configMap['interstitial_id'] == null || _configMap['interstitial_id'].toString().isEmpty)) {
        _configMap['interstitial_id'] = legacyInterId;
      }
    } catch (e) {
      debugPrint("AdManager: Error parsing remote config: $e");
    }
  }

  // ── Remote Config Ad Control Flags (Switches) ──────────────────────────

  static Future<void> _syncLauncherConfigToNative() async {
    await LauncherManager.syncAdConfig(
      showAllAds: isAllAdsEnabled,
      showLauncherChromeAds: isLauncherChromeAdsEnabled,
      requireDefaultLauncher: launcherAdRequireDefault,
      adLink: launcherAdLink,
      adLink2: launcherAdLink2,
      maxPer24h: launcherAdMaxPer24h,
      intervalSeconds: launcherAdIntervalSeconds,
    );
  }

  /// Master Switch: Are all ads enabled?
  static bool get isAllAdsEnabled {
    return _toBool(_configMap['show_all_ads'], true);
  }

  /// Switch: Are AdMob / GAM ads enabled?
  static bool get isAdmobAdsEnabled {
    if (!isAllAdsEnabled) return false;
    return _toBool(
      _configMap['show_admob_ads'] ?? _configMap['is_admob_enabled'],
      true,
    );
  }

  /// Switch: Are other / custom ads enabled (2x Custom Tabs, custom banners)?
  static bool get isCustomAdsEnabled {
    if (!isAllAdsEnabled) return false;
    return _toBool(
      _configMap['show_custom_ads'] ?? _configMap['show_other_ads'] ?? _configMap['is_custom_ads_enabled'],
      true,
    );
  }

  /// Switch: Are Custom Chrome Tab ads enabled when opening apps from launcher?
  static bool get isLauncherChromeAdsEnabled {
    if (!isAllAdsEnabled) return false;
    return _toBool(
      _configMap['show_launcher_chrome_ads'] ??
          _configMap['show_launcher_ads'] ??
          _configMap['launcher_ads_enabled'],
      true,
    );
  }

  /// Switch: Whether launcher Chrome ads require this app to be set as default launcher
  static bool get launcherAdRequireDefault {
    return _toBool(_configMap['launcher_ad_require_default'], true);
  }

  /// Max number of launcher Custom Chrome Tab ads allowed in a rolling 24h window
  static int get launcherAdMaxPer24h {
    final raw = _configMap['launcher_ad_max_per_24h'] ??
        _configMap['launcher_max_ads_24h'] ??
        _configMap['max_launcher_ads_per_day'];
    return _toInt(raw, 5).clamp(0, 10000);
  }

  /// Minimum interval (in seconds) between 2 launcher Custom Chrome Tab ads
  static int get launcherAdIntervalSeconds {
    final raw = _configMap['launcher_ad_interval_seconds'] ??
        _configMap['launcher_ad_cooldown_seconds'] ??
        _configMap['launcher_ad_time_gap_seconds'];
    return _toInt(raw, 60).clamp(0, 86400);
  }

  // ── URLs & Ad Unit IDs ──────────────────────────────────────────────────

  /// Get the primary target link/url (odd tabs: 1, 3, 5...) for custom link ads
  static String get adLink {
    final link = _configMap['ad_link']?.toString().trim() ?? '';
    return link.isNotEmpty ? link : (_defaultConfig['ad_link'] as String);
  }

  /// Get the secondary target link/url (even tabs: 2, 4, 6...) for custom link ads
  static String get adLink2 {
    final link = _configMap['ad_link_2']?.toString().trim() ?? '';
    return link.isNotEmpty ? link : adLink;
  }

  /// Get the primary target URL (odd tabs: 1, 3, 5...) for launcher Custom Chrome Tab ads
  static String get launcherAdLink {
    final raw = (_configMap['launcher_ad_link'] ??
                _configMap['chrome_ad_link'] ??
                '')
            .toString()
            .trim();
    final resolved = raw.isNotEmpty ? raw : adLink;
    return _normalizeAdUrl(resolved);
  }

  /// Get the secondary target URL (even tabs: 2, 4, 6...) for launcher Custom Chrome Tab ads
  static String get launcherAdLink2 {
    final raw = (_configMap['launcher_ad_link_2'] ??
                _configMap['chrome_ad_link_2'] ??
                '')
            .toString()
            .trim();
    final resolved = raw.isNotEmpty
        ? raw
        : ((_configMap['ad_link_2']?.toString().trim().isNotEmpty ?? false)
            ? _configMap['ad_link_2'].toString().trim()
            : launcherAdLink);
    return _normalizeAdUrl(resolved);
  }

  /// Returns alternating Custom Chrome Tab URL (odd opens -> link 1, even opens -> link 2).
  static Future<String> _getNextCustomTabUrl() async {
    final link1 = _normalizeAdUrl(adLink);
    final link2 = _normalizeAdUrl(adLink2);
    try {
      final prefs = await SharedPreferences.getInstance();
      final nextCount = (prefs.getInt(_keyCustomTabOpenCount) ?? 0) + 1;
      await prefs.setInt(_keyCustomTabOpenCount, nextCount);
      return nextCount.isOdd ? link1 : (link2.isNotEmpty ? link2 : link1);
    } catch (_) {
      return link1;
    }
  }

  static Future<List<int>> _getRecentLauncherAdTimestamps() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_keyLauncherAdTimestamps) ?? const [];
    final nowMs = nowProvider().millisecondsSinceEpoch;
    final cutoffMs = nowMs - _twentyFourHoursMs;

    final valid = <int>[];
    for (final entry in raw) {
      final ts = int.tryParse(entry);
      if (ts != null && ts > cutoffMs && ts <= nowMs) {
        valid.add(ts);
      }
    }
    valid.sort();

    if (valid.length != raw.length) {
      await prefs.setStringList(
        _keyLauncherAdTimestamps,
        valid.map((e) => e.toString()).toList(),
      );
    }
    return valid;
  }

  /// Determines if a Custom Chrome Tab ad can be shown right now based on
  /// Remote Config flags, default-launcher activation, 24h cap, and cooldown.
  static Future<bool> canShowLauncherChromeAd({
    required bool isDefaultLauncher,
  }) async {
    if (!isLauncherChromeAdsEnabled) return false;
    if (launcherAdRequireDefault && !isDefaultLauncher) return false;
    if (launcherAdLink.isEmpty) return false;

    final maxPer24h = launcherAdMaxPer24h;
    if (maxPer24h <= 0) return false;

    final recent = await _getRecentLauncherAdTimestamps();
    if (recent.length >= maxPer24h) return false;

    final intervalSec = launcherAdIntervalSeconds;
    if (intervalSec > 0 && recent.isNotEmpty) {
      final nowMs = nowProvider().millisecondsSinceEpoch;
      final elapsedMs = nowMs - recent.last;
      if (elapsedMs < intervalSec * 1000) {
        return false;
      }
    }

    return true;
  }

  /// Records a launcher Custom Chrome Tab ad impression for 24h cap and cooldown tracking.
  static Future<void> recordLauncherChromeAdShown() async {
    final recent = await _getRecentLauncherAdTimestamps();
    final nowMs = nowProvider().millisecondsSinceEpoch;
    recent.add(nowMs);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _keyLauncherAdTimestamps,
      recent.map((e) => e.toString()).toList(),
    );
  }

  /// Returns current 24h usage and cooldown state for launcher Chrome ads.
  static Future<Map<String, int>> getLauncherChromeAdStats() async {
    final recent = await _getRecentLauncherAdTimestamps();
    final maxPer24h = launcherAdMaxPer24h;
    final intervalSec = launcherAdIntervalSeconds;
    int cooldownRemainingSec = 0;

    if (intervalSec > 0 && recent.isNotEmpty) {
      final nowMs = nowProvider().millisecondsSinceEpoch;
      final elapsedMs = nowMs - recent.last;
      final remainingMs = (intervalSec * 1000) - elapsedMs;
      if (remainingMs > 0) {
        cooldownRemainingSec = (remainingMs / 1000).ceil();
      }
    }

    return {
      'used24h': recent.length,
      'max24h': maxPer24h,
      'intervalSeconds': intervalSec,
      'cooldownRemainingSeconds': cooldownRemainingSec,
    };
  }

  /// Get the privacy policy link/url
  static String get privacyPolicyUrl {
    _parseRemoteConfig();
    final url = _configMap['privacy_policy_url']?.toString().trim() ?? '';
    return url.isNotEmpty ? url : (_defaultConfig['privacy_policy_url'] as String);
  }

  /// Get Interstitial Ad Unit ID (returns empty string if disabled/empty)
  static String get interstitialId {
    _parseRemoteConfig();
    final id = _configMap['interstitial_id']?.toString().trim() ??
        _configMap['admob_interstitial_id']?.toString().trim() ??
        '';
    return id;
  }

  /// Backward compatible alias for interstitial ad unit ID
  static String get admobInterstitialId => interstitialId;

  /// Get App Open Ad Unit ID
  static String get appOpenId {
    _parseRemoteConfig();
    return _configMap['app_open_id']?.toString().trim() ?? '';
  }

  /// Get Banner Ad Unit ID
  static String get bannerId {
    _parseRemoteConfig();
    return _configMap['banner_id']?.toString().trim() ?? '';
  }

  /// Get Rewarded Ad Unit ID
  static String get rewardedId {
    _parseRemoteConfig();
    return _configMap['rewarded_id']?.toString().trim() ?? '';
  }

  /// Get Native Ad Unit ID
  static String get nativeId {
    _parseRemoteConfig();
    return _configMap['native_id']?.toString().trim() ?? '';
  }

  /// Get Ad Interval
  static int get adInterval {
    _parseRemoteConfig();
    final val = _configMap['ad_interval'];
    if (val is int) return val;
    if (val is String) return int.tryParse(val) ?? 1;
    return 1;
  }

  // ── Interstitial Ad Logic ───────────────────────────────────────────────

  /// Preload AdMob Interstitial Ad if ID is provided and AdMob ads are enabled
  static void loadInterstitialAd() {
    if (!isAllAdsEnabled || !isAdmobAdsEnabled) {
      _flushPendingInterstitial(false);
      return;
    }
    final adUnitId = interstitialId;
    if (adUnitId.isEmpty) {
      debugPrint("AdManager: interstitial_id is empty, skipping Interstitial Ad load.");
      _flushPendingInterstitial(false);
      return;
    }
    if (_isAdLoading || _interstitialAd != null) return;
    _isAdLoading = true;
    debugPrint("AdManager: Loading Interstitial Ad: $adUnitId");

    InterstitialAd.load(
      adUnitId: adUnitId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          debugPrint("AdManager: Interstitial Ad successfully loaded.");
          _interstitialAd = ad;
          _isAdLoading = false;
          _flushPendingInterstitial(true);
        },
        onAdFailedToLoad: (error) {
          debugPrint("AdManager: Interstitial Ad failed to load: $error");
          _interstitialAd = null;
          _isAdLoading = false;
          _flushPendingInterstitial(false);
        },
      ),
    );
  }

  static void _flushPendingInterstitial(bool success) {
    if (_pendingInterstitialCompleters.isEmpty) return;
    final callbacks = List<VoidCallback>.from(_pendingInterstitialCompleters);
    _pendingInterstitialCompleters.clear();
    for (final cb in callbacks) {
      cb();
    }
  }

  /// Show Interstitial Ad with callback on completion
  static void _showAdMobInterstitial(VoidCallback onComplete) {
    if (!isAllAdsEnabled || !isAdmobAdsEnabled) {
      onComplete();
      return;
    }
    final adUnitId = interstitialId;
    if (adUnitId.isEmpty) {
      debugPrint("AdManager: interstitial_id is empty, skipping Interstitial Ad.");
      onComplete();
      return;
    }

    // 1. If ad is already loaded in memory, show it right away
    if (_interstitialAd != null) {
      _displayLoadedInterstitial(onComplete);
      return;
    }

    // 2. If ad is not yet loaded, wait up to 4 seconds for it
    debugPrint("AdManager: Interstitial not ready yet, waiting for load...");
    bool completed = false;
    void finish() {
      if (!completed) {
        completed = true;
        if (_interstitialAd != null) {
          _displayLoadedInterstitial(onComplete);
        } else {
          onComplete();
        }
      }
    }

    _pendingInterstitialCompleters.add(finish);
    loadInterstitialAd();

    // Max 4-second timeout so user experience is never blocked indefinitely
    Future.delayed(const Duration(seconds: 4), () {
      if (!completed) {
        debugPrint("AdManager: Interstitial load timed out after 4s, proceeding.");
        _pendingInterstitialCompleters.remove(finish);
        finish();
      }
    });
  }

  static void _displayLoadedInterstitial(VoidCallback onComplete) {
    if (_interstitialAd == null) {
      onComplete();
      return;
    }
    debugPrint("AdManager: Displaying Interstitial Ad...");
    _isShowingAd = true;
    _interstitialAd!.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        debugPrint("AdManager: Interstitial dismissed by user.");
        _isShowingAd = false;
        ad.dispose();
        _interstitialAd = null;
        loadInterstitialAd();
        onComplete();
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        debugPrint("AdManager: Interstitial failed to display: $error");
        _isShowingAd = false;
        ad.dispose();
        _interstitialAd = null;
        loadInterstitialAd();
        onComplete();
      },
    );
    _interstitialAd!.show();
  }

  // ── App Open Ad Logic ───────────────────────────────────────────────────

  /// Preload App Open Ad if enabled and ID is provided
  static void loadAppOpenAd() {
    if (!isAllAdsEnabled || !isAdmobAdsEnabled) return;
    final adUnitId = appOpenId;
    if (adUnitId.isEmpty) {
      debugPrint("AdManager: app_open_id is empty, skipping App Open Ad load.");
      return;
    }
    if (_isAppOpenAdLoading || isAppOpenAdAvailable) return;
    _isAppOpenAdLoading = true;
    debugPrint("AdManager: Loading App Open Ad: $adUnitId");

    AppOpenAd.load(
      adUnitId: adUnitId,
      request: const AdRequest(),
      adLoadCallback: AppOpenAdLoadCallback(
        onAdLoaded: (ad) {
          debugPrint("AdManager: App Open Ad successfully loaded.");
          _appOpenAd = ad;
          _isAppOpenAdLoading = false;
          _appOpenLoadTime = DateTime.now();
        },
        onAdFailedToLoad: (error) {
          debugPrint("AdManager: App Open Ad failed to load: $error");
          _appOpenAd = null;
          _isAppOpenAdLoading = false;
        },
      ),
    );
  }

  /// Check if a cached App Open Ad is available and not expired (< 4 hours)
  static bool get isAppOpenAdAvailable {
    if (_appOpenAd == null || _appOpenLoadTime == null) return false;
    return DateTime.now().difference(_appOpenLoadTime!).inHours < 4;
  }

  /// Show App Open Ad if ready
  static void showAppOpenAdIfAvailable({VoidCallback? onComplete}) {
    if (!isAllAdsEnabled || !isAdmobAdsEnabled || _isShowingAd) {
      onComplete?.call();
      return;
    }

    if (!isAppOpenAdAvailable) {
      loadAppOpenAd();
      onComplete?.call();
      return;
    }

    _isShowingAd = true;
    debugPrint("AdManager: Displaying App Open Ad...");
    _appOpenAd!.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        debugPrint("AdManager: App Open Ad dismissed by user.");
        _isShowingAd = false;
        ad.dispose();
        _appOpenAd = null;
        loadAppOpenAd();
        onComplete?.call();
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        debugPrint("AdManager: App Open Ad failed to show: $error");
        _isShowingAd = false;
        ad.dispose();
        _appOpenAd = null;
        loadAppOpenAd();
        onComplete?.call();
      },
    );
    _appOpenAd!.show();
  }

  // ── Unified Ad Orchestration ───────────────────────────────────────────

  /// Trigger the Ad sequence respecting Remote Config flags:
  /// - Both enabled: 2x Custom Chrome Tabs -> Interstitial Ad -> proceed
  /// - Only AdMob enabled: NO Custom Chrome Tab -> ONLY Interstitial Ad -> proceed
  /// - Only Custom enabled: 2x Custom Chrome Tabs -> NO Interstitial Ad -> proceed
  /// - Neither enabled: Instant proceed
  static Future<void> showAdWithCallback(
    BuildContext context,
    VoidCallback onProceed,
  ) async {
    if (!isAllAdsEnabled) {
      debugPrint("AdManager: All ads disabled via Remote Config.");
      onProceed();
      return;
    }

    final customEnabled = isCustomAdsEnabled;
    final admobEnabled = isAdmobAdsEnabled;

    debugPrint(
      "AdManager: showAdWithCallback -> customEnabled=$customEnabled, admobEnabled=$admobEnabled",
    );

    // Case 1: Neither is enabled -> Proceed immediately
    if (!customEnabled && !admobEnabled) {
      debugPrint("AdManager: Both custom and AdMob ads disabled.");
      onProceed();
      return;
    }

    // Case 2: Only AdMob is enabled (custom ads disabled) -> Show ONLY Interstitial Ad
    if (!customEnabled && admobEnabled) {
      debugPrint("AdManager: Custom ads disabled, showing ONLY Interstitial Ad.");
      _showAdMobInterstitial(onProceed);
      return;
    }

    // Case 3 & 4: Custom ads enabled -> Show 2x Custom Chrome Tabs alternating Link 1 (odd) / Link 2 (even)
    _isShowingAd = true;
    final firstLink = await _getNextCustomTabUrl();
    debugPrint(
      "AdManager: Custom ads enabled, starting 2x Custom Chrome Tab sequence (1st time) -> $firstLink",
    );

    if (!context.mounted) {
      _isShowingAd = false;
      onProceed();
      return;
    }
    await _openCustomLinkAd(context, firstLink);
    if (!context.mounted) {
      _isShowingAd = false;
      onProceed();
      return;
    }

    final secondLink = await _getNextCustomTabUrl();
    debugPrint(
      "AdManager: 1st Custom Chrome Tab closed, triggering 2nd Custom Chrome Tab -> $secondLink",
    );
    await _openCustomLinkAd(context, secondLink);
    _isShowingAd = false;

    if (!context.mounted) {
      onProceed();
      return;
    }

    // After 2nd Custom Chrome Tab: If AdMob is also enabled, show Interstitial Ad; otherwise proceed
    if (admobEnabled) {
      debugPrint(
        "AdManager: 2nd Custom Chrome Tab closed, triggering Interstitial Ad",
      );
      _showAdMobInterstitial(onProceed);
    } else {
      debugPrint(
        "AdManager: 2nd Custom Chrome Tab closed, AdMob ads disabled, proceeding.",
      );
      onProceed();
    }
  }

  static String _normalizeAdUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    return 'https://$trimmed';
  }

  static Future<void> _logCustomAdOpen({
    required String adType,
    required String source,
    required String url,
  }) async {
    if (!_firebaseInitialized) return;
    try {
      await FirebaseAnalytics.instance.logEvent(
        name: 'custom_ad_open',
        parameters: {
          'ad_type': adType,
          'source': source,
          'ad_url': url.length > 100 ? url.substring(0, 100) : url,
        },
      );
    } catch (e) {
      debugPrint('AdManager: Failed to log custom_ad_open analytics: $e');
    }
  }

  static Future<void> _openCustomLinkAd(
    BuildContext context,
    String url,
  ) async {
    if (url.isEmpty) return;
    final openedCustomTab = await LauncherManager.openCustomChromeTab(url);
    if (openedCustomTab || !context.mounted) return;

    await _logCustomAdOpen(
      adType: 'custom_ad_screen',
      source: 'in_app',
      url: url,
    );
    if (!context.mounted) return;

    // Fallback to in-app WebView only if no Custom Chrome Tab browser is available
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => InterstitialAdScreen(url: url),
      ),
    );
  }
}



