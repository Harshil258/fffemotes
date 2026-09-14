import 'dart:convert';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'screens/interstitial_ad_screen.dart';

class AdManager {
  AdManager._();

  static bool _firebaseInitialized = false;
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
    'ad_interval': 1,
    'ad_link': 'https://ffapp2.fingameon.com/',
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

  /// Initialize Firebase Core, Remote Config, and AdMob SDK
  static Future<void> initialize() async {
    _configMap = Map<String, dynamic>.from(_defaultConfig);

    try {
      WidgetsFlutterBinding.ensureInitialized();
      await Firebase.initializeApp();
      _firebaseInitialized = true;
      debugPrint("AdManager: Firebase successfully initialized.");

      final remoteConfig = FirebaseRemoteConfig.instance;
      await remoteConfig.setConfigSettings(RemoteConfigSettings(
        fetchTimeout: const Duration(seconds: 10),
        minimumFetchInterval: const Duration(seconds: 0),
      ));

      await remoteConfig.setDefaults({
        'ads_config': jsonEncode(_defaultConfig),
        'show_all_ads': true,
        'show_admob_ads': true,
        'show_custom_ads': true,
        'ad_interval': 1,
        'ad_link': _defaultConfig['ad_link'],
        'privacy_policy_url': _defaultConfig['privacy_policy_url'],
        'app_open_id': _defaultConfig['app_open_id'],
        'banner_id': _defaultConfig['banner_id'],
        'rewarded_id': _defaultConfig['rewarded_id'],
        'interstitial_id': _defaultConfig['interstitial_id'],
        'admob_interstitial_id': _defaultConfig['interstitial_id'],
        'native_id': _defaultConfig['native_id'],
      });

      // Fetch latest config values from Firebase
      try {
        await remoteConfig.fetchAndActivate();
        debugPrint("AdManager: Remote Config fetchAndActivate succeeded.");
      } catch (fetchErr) {
        debugPrint("AdManager: fetchAndActivate error: $fetchErr");
      }

      _parseRemoteConfig();
      debugPrint("AdManager: Active Config -> all=$isAllAdsEnabled, admob=$isAdmobAdsEnabled, custom=$isCustomAdsEnabled");
    } catch (e) {
      debugPrint("AdManager: Firebase or Remote Config failed to initialize: $e");
      debugPrint("AdManager: Using local default config values.");
    }

    // Initialize Mobile Ads SDK
    try {
      await MobileAds.instance.initialize();
      debugPrint("AdManager: Google Mobile Ads successfully initialized.");
      if (isAllAdsEnabled && isAdmobAdsEnabled) {
        loadInterstitialAd();
        loadAppOpenAd();
      }
    } catch (e) {
      debugPrint("AdManager: Google Mobile Ads initialization error: $e");
    }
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

  /// Master Switch: Are all ads enabled?
  static bool get isAllAdsEnabled {
    _parseRemoteConfig();
    return _toBool(_configMap['show_all_ads'], true);
  }

  /// Switch: Are AdMob / GAM ads enabled?
  static bool get isAdmobAdsEnabled {
    if (!isAllAdsEnabled) return false;
    _parseRemoteConfig();
    return _toBool(
      _configMap['show_admob_ads'] ?? _configMap['is_admob_enabled'],
      true,
    );
  }

  /// Switch: Are other / custom ads enabled (2x WebViews, custom banners)?
  static bool get isCustomAdsEnabled {
    if (!isAllAdsEnabled) return false;
    _parseRemoteConfig();
    return _toBool(
      _configMap['show_custom_ads'] ?? _configMap['show_other_ads'] ?? _configMap['is_custom_ads_enabled'],
      true,
    );
  }

  // ── URLs & Ad Unit IDs ──────────────────────────────────────────────────

  /// Get the target link/url for WebView
  static String get adLink {
    _parseRemoteConfig();
    final link = _configMap['ad_link']?.toString().trim() ?? '';
    return link.isNotEmpty ? link : (_defaultConfig['ad_link'] as String);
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
  /// - Both enabled: 2x Webviews -> Interstitial Ad -> proceed
  /// - Only AdMob enabled: NO Webview -> ONLY Interstitial Ad -> proceed
  /// - Only Custom enabled: 2x Webviews -> NO Interstitial Ad -> proceed
  /// - Neither enabled: Instant proceed
  static void showAdWithCallback(BuildContext context, VoidCallback onProceed) {
    if (!isAllAdsEnabled) {
      debugPrint("AdManager: All ads disabled via Remote Config.");
      onProceed();
      return;
    }

    final customEnabled = isCustomAdsEnabled;
    final admobEnabled = isAdmobAdsEnabled;

    debugPrint("AdManager: showAdWithCallback -> customEnabled=$customEnabled, admobEnabled=$admobEnabled");

    // Case 1: Neither is enabled -> Proceed immediately
    if (!customEnabled && !admobEnabled) {
      debugPrint("AdManager: Both custom and AdMob ads disabled.");
      onProceed();
      return;
    }

    // Case 2: Only AdMob is enabled (custom WebViews are disabled) -> Show ONLY Interstitial Ad
    if (!customEnabled && admobEnabled) {
      debugPrint("AdManager: Custom ads disabled, showing ONLY Interstitial Ad.");
      _showAdMobInterstitial(onProceed);
      return;
    }

    // Case 3 & 4: Custom ads enabled -> Show 2x Webviews first
    final link = adLink;
    _isShowingAd = true;
    debugPrint("AdManager: Custom ads enabled, starting 2x Webview sequence (1st time)");

    // 1st Webview
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => InterstitialAdScreen(url: link),
      ),
    ).then((_) {
      if (!context.mounted) {
        _isShowingAd = false;
        onProceed();
        return;
      }

      debugPrint("AdManager: 1st Webview closed, triggering 2nd Webview");
      // 2nd Webview
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => InterstitialAdScreen(url: link),
        ),
      ).then((_) {
        _isShowingAd = false;
        if (!context.mounted) {
          onProceed();
          return;
        }

        // After 2nd Webview: If AdMob is also enabled, show Interstitial Ad; otherwise proceed
        if (admobEnabled) {
          debugPrint("AdManager: 2nd Webview closed, triggering Interstitial Ad");
          _showAdMobInterstitial(onProceed);
        } else {
          debugPrint("AdManager: 2nd Webview closed, AdMob ads disabled, proceeding.");
          onProceed();
        }
      });
    });
  }
}



