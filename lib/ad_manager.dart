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

  // In-memory cache of parsed ads_config JSON
  static Map<String, dynamic> _configMap = {};

  static const Map<String, dynamic> _defaultConfig = {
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
        fetchTimeout: const Duration(seconds: 1),
        minimumFetchInterval: const Duration(seconds: 0),
      ));

      await remoteConfig.setDefaults({
        'ads_config': jsonEncode(_defaultConfig),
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
      await remoteConfig.fetchAndActivate();
      _parseRemoteConfig();
      debugPrint("AdManager: Remote Config active values: $_configMap");
    } catch (e) {
      debugPrint("AdManager: Firebase or Remote Config failed to initialize: $e");
      debugPrint("AdManager: Using local default config values.");
    }

    // Initialize Mobile Ads SDK
    try {
      await MobileAds.instance.initialize();
      debugPrint("AdManager: Google Mobile Ads successfully initialized.");
      loadInterstitialAd();
    } catch (e) {
      debugPrint("AdManager: Google Mobile Ads initialization error: $e");
    }
  }

  /// Parse the single 'ads_config' JSON or fallback keys
  static void _parseRemoteConfig() {
    if (!_firebaseInitialized) return;
    try {
      final remoteConfig = FirebaseRemoteConfig.instance;
      final rawAdsConfig = remoteConfig.getString('ads_config').trim();

      if (rawAdsConfig.isNotEmpty) {
        try {
          final decoded = jsonDecode(rawAdsConfig);
          if (decoded is Map<String, dynamic>) {
            _configMap.addAll(decoded);
          }
        } catch (e) {
          debugPrint("AdManager: Failed to parse ads_config JSON: $e");
        }
      }

      // Standalone key overrides/fallbacks if present in Remote Config
      for (final key in _defaultConfig.keys) {
        final val = remoteConfig.getString(key).trim();
        if (val.isNotEmpty && (!_configMap.containsKey(key) || _configMap[key] == null || _configMap[key].toString().isEmpty)) {
          _configMap[key] = val;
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

  /// Preload AdMob Interstitial Ad if ID is provided
  static void loadInterstitialAd() {
    final adUnitId = interstitialId;
    if (adUnitId.isEmpty) {
      debugPrint("AdManager: interstitial_id is empty, skipping Interstitial Ad load.");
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
        },
        onAdFailedToLoad: (error) {
          debugPrint("AdManager: Interstitial Ad failed to load: $error");
          _interstitialAd = null;
          _isAdLoading = false;
        },
      ),
    );
  }

  /// Show Interstitial Ad with callback on completion
  static void _showAdMobInterstitial(VoidCallback onComplete) {
    final adUnitId = interstitialId;
    if (adUnitId.isEmpty) {
      debugPrint("AdManager: interstitial_id is empty, skipping Interstitial Ad.");
      onComplete();
      return;
    }

    if (_interstitialAd != null) {
      debugPrint("AdManager: Displaying Interstitial Ad...");
      _interstitialAd!.fullScreenContentCallback = FullScreenContentCallback(
        onAdDismissedFullScreenContent: (ad) {
          debugPrint("AdManager: Interstitial dismissed by user.");
          ad.dispose();
          _interstitialAd = null;
          loadInterstitialAd();
          onComplete();
        },
        onAdFailedToShowFullScreenContent: (ad, error) {
          debugPrint("AdManager: Interstitial failed to display: $error");
          ad.dispose();
          _interstitialAd = null;
          loadInterstitialAd();
          onComplete();
        },
      );
      _interstitialAd!.show();
    } else {
      debugPrint("AdManager: No Interstitial ready, preloading for next time.");
      loadInterstitialAd();
      onComplete();
    }
  }

  /// Trigger the 2x Webview + Interstitial Ad sequence, then execute [onProceed]
  static void showAdWithCallback(BuildContext context, VoidCallback onProceed) {
    final link = adLink;
    debugPrint("AdManager: Triggering 2x Webview sequence (1st time)");

    // 1st Webview
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => InterstitialAdScreen(url: link),
      ),
    ).then((_) {
      if (!context.mounted) {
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
        debugPrint("AdManager: 2nd Webview closed, triggering Interstitial Ad");
        // Show Interstitial Ad (skipped if interstitial_id is empty)
        _showAdMobInterstitial(onProceed);
      });
    });
  }
}

