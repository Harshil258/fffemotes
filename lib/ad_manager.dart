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

  /// Initialize Firebase Core, Remote Config, and AdMob
  static Future<void> initialize() async {
    try {
      WidgetsFlutterBinding.ensureInitialized();
      await Firebase.initializeApp();
      _firebaseInitialized = true;
      debugPrint("AdManager: Firebase successfully initialized.");

      final remoteConfig = FirebaseRemoteConfig.instance;
      await remoteConfig.setConfigSettings(RemoteConfigSettings(
        fetchTimeout: const Duration(seconds: 0),
        minimumFetchInterval: const Duration(minutes: 0),
      ));

      await remoteConfig.setDefaults(const {
        'ad_interval': 1,
        'ad_link': 'www.google.com',
        'privacy_policy_url': 'https://www.google.com',
        'admob_interstitial_id': 'ca-app-pub-3940256099942544/1033173712',
      });

      // Fetch latest values from the cloud
      await remoteConfig.fetchAndActivate();
      debugPrint("AdManager: Remote Config fetched: "
          "link=${remoteConfig.getString('ad_link')}, "
          "admobId=${remoteConfig.getString('admob_interstitial_id')}");
    } catch (e) {
      debugPrint("AdManager: Firebase or Remote Config failed to initialize: $e");
      debugPrint("AdManager: Falling back to local default values.");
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

  /// Get the target link/url for WebView
  static String get adLink {
    if (_firebaseInitialized) {
      try {
        final val = FirebaseRemoteConfig.instance.getString('ad_link');
        if (val.isNotEmpty) return val;
      } catch (e) {
        debugPrint("Error reading ad_link from Remote Config: $e");
      }
    }
    return "www.google.com"; // Fallback default
  }

  /// Get the privacy policy link/url
  static String get privacyPolicyUrl {
    if (_firebaseInitialized) {
      try {
        final val = FirebaseRemoteConfig.instance.getString('privacy_policy_url');
        if (val.isNotEmpty) return val;
      } catch (e) {
        debugPrint("Error reading privacy_policy_url from Remote Config: $e");
      }
    }
    return "https://www.google.com"; // Fallback default
  }

  /// Get AdMob Interstitial Ad Unit ID
  static String get admobInterstitialId {
    if (_firebaseInitialized) {
      try {
        final val = FirebaseRemoteConfig.instance.getString('admob_interstitial_id');
        if (val.isNotEmpty) return val;
      } catch (e) {
        debugPrint("Error reading admob_interstitial_id from Remote Config: $e");
      }
    }
    return "ca-app-pub-3940256099942544/1033173712"; // Standard Google Test Ad Unit ID
  }

  /// Preload AdMob Interstitial Ad
  static void loadInterstitialAd() {
    if (_isAdLoading || _interstitialAd != null) return;
    _isAdLoading = true;
    final adUnitId = admobInterstitialId;
    debugPrint("AdManager: Loading AdMob Interstitial Ad: $adUnitId");

    InterstitialAd.load(
      adUnitId: adUnitId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          debugPrint("AdManager: AdMob Interstitial Ad successfully loaded.");
          _interstitialAd = ad;
          _isAdLoading = false;
        },
        onAdFailedToLoad: (error) {
          debugPrint("AdManager: AdMob Interstitial Ad failed to load: $error");
          _interstitialAd = null;
          _isAdLoading = false;
        },
      ),
    );
  }

  /// Show AdMob Interstitial Ad with callback on completion
  static void _showAdMobInterstitial(VoidCallback onComplete) {
    if (_interstitialAd != null) {
      debugPrint("AdManager: Displaying AdMob Interstitial Ad...");
      _interstitialAd!.fullScreenContentCallback = FullScreenContentCallback(
        onAdDismissedFullScreenContent: (ad) {
          debugPrint("AdManager: AdMob Interstitial dismissed by user.");
          ad.dispose();
          _interstitialAd = null;
          loadInterstitialAd();
          onComplete();
        },
        onAdFailedToShowFullScreenContent: (ad, error) {
          debugPrint("AdManager: AdMob Interstitial failed to display: $error");
          ad.dispose();
          _interstitialAd = null;
          loadInterstitialAd();
          onComplete();
        },
      );
      _interstitialAd!.show();
    } else {
      debugPrint("AdManager: No AdMob Interstitial ready, proceeding.");
      loadInterstitialAd();
      onComplete();
    }
  }

  /// Trigger the 2x Webview + AdMob Interstitial Ad sequence, then execute [onProceed]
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
        debugPrint("AdManager: 2nd Webview closed, triggering AdMob Interstitial Ad");
        // Show AdMob Interstitial Ad
        _showAdMobInterstitial(onProceed);
      });
    });
  }
}
