import 'dart:math';
import 'package:flutter/material.dart';
import '../app_theme.dart';
import '../ad_manager.dart';
import '../screens/interstitial_ad_screen.dart';

class AppBannerAd extends StatefulWidget {
  final int? bannerIndex;
  final double? height;
  final double? width;
  final EdgeInsetsGeometry margin;
  final double borderRadius;
  final Color? borderColor;
  final BoxFit fit;

  const AppBannerAd({
    super.key,
    this.bannerIndex,
    this.height,
    this.width,
    this.margin = const EdgeInsets.symmetric(vertical: 12),
    this.borderRadius = 14,
    this.borderColor,
    this.fit = BoxFit.cover,
  });

  /// Factory for splash or hero screen large banners
  const AppBannerAd.large({
    super.key,
    this.bannerIndex,
    this.height = 150,
    this.width,
    this.margin = const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
    this.borderRadius = 16,
    this.borderColor,
    this.fit = BoxFit.cover,
  });

  /// Factory for compact in-between banners
  const AppBannerAd.compact({
    super.key,
    this.bannerIndex,
    this.height = 85,
    this.width,
    this.margin = const EdgeInsets.symmetric(vertical: 10),
    this.borderRadius = 12,
    this.borderColor,
    this.fit = BoxFit.cover,
  });

  static const List<String> bannerAssets = [
    'assets/images/banner_1.webp',
    'assets/images/banner_2.webp',
    'assets/images/banner_3.webp',
    'assets/images/banner_4.webp',
    'assets/images/banner_5.webp',
    'assets/images/banner_6.webp',
  ];

  static int _globalCounter = 0;

  @override
  State<AppBannerAd> createState() => _AppBannerAdState();
}

class _AppBannerAdState extends State<AppBannerAd> {
  late final String _bannerAsset;

  @override
  void initState() {
    super.initState();
    if (widget.bannerIndex != null) {
      _bannerAsset = AppBannerAd.bannerAssets[
          widget.bannerIndex! % AppBannerAd.bannerAssets.length];
    } else {
      // Pick randomized banner from the pool using global rotation + random jitter
      final random = Random();
      final index = (AppBannerAd._globalCounter++ + random.nextInt(3)) %
          AppBannerAd.bannerAssets.length;
      _bannerAsset = AppBannerAd.bannerAssets[index];
    }
  }

  void _onBannerTap() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => InterstitialAdScreen(url: AdManager.adLink),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final borderCol = widget.borderColor ??
        AppColors.accentCyan.withValues(alpha: 0.35);

    return Container(
      width: widget.width ?? double.infinity,
      margin: widget.margin,
      decoration: BoxDecoration(
        color: AppColors.bgCard,
        borderRadius: BorderRadius.circular(widget.borderRadius),
        border: Border.all(
          color: borderCol,
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: borderCol.withValues(alpha: 0.12),
            blurRadius: 10,
            spreadRadius: 1,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.borderRadius - 1),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: _onBannerTap,
            child: Stack(
              children: [
                Image.asset(
                  _bannerAsset,
                  width: widget.width ?? double.infinity,
                  height: widget.height,
                  fit: widget.fit,
                ),
                Positioned(
                  top: 6,
                  right: 6,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.25),
                        width: 0.5,
                      ),
                    ),
                    child: const Text(
                      'AD',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 8,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
