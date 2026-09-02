import 'package:flutter/material.dart';
import '../app_theme.dart';
import '../ad_manager.dart';
import '../widgets/neon_button.dart';
import '../widgets/status_badge.dart';
import '../widgets/app_banner_ad.dart';
import 'home_screen.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _pageController = PageController();
  int _currentPage = 0;

  final List<Map<String, dynamic>> _pages = [
    {
      'badge': 'EMOTE VAULT',
      'title': 'ELITE DANCES &\nVICTORY TAUNTS',
      'subtitle':
          'Explore premium emote databases, master step-by-step choreographies, and unlock rare seasonal animations.',
      'image': 'assets/images/ff_char_1.webp',
      'color': AppColors.accentCyan,
      'accent': AppColors.accentGreen,
      'stat': '150+ EMOTES READY',
    },
    {
      'badge': 'ARSENAL EVOLUTION',
      'title': 'LEVEL 7 EVO WEAPONS\n& COMPANIONS',
      'subtitle':
          'Sync maximum evolution modifications, laser barrel specs, custom fire rates, and tactical companion modules.',
      'image': 'assets/images/ff_weapon_1.webp',
      'color': AppColors.accentPink,
      'accent': AppColors.accentGold,
      'stat': 'ALL EVO LEVELS INCLUDED',
    },
    {
      'badge': 'GLOBAL GATEWAY',
      'title': 'FAST & SECURE\nUID SYNCHRONIZATION',
      'subtitle':
          'Instant cloud proxy verification, low latency regional game servers, and one-tap automated telemetry uplink.',
      'image': 'assets/images/ff_asset_1.webp',
      'color': AppColors.accentPurple,
      'accent': AppColors.accentCyan,
      'stat': 'ZERO LATENCY UPLINK',
    },
  ];

  void _finishOnboarding() {
    AdManager.showAdWithCallback(context, () {
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => const HomeScreen(),
        ),
      );
    });
  }

  void _nextPage() {
    if (_currentPage < _pages.length - 1) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOutCubic,
      );
    } else {
      _finishOnboarding();
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isLast = _currentPage == _pages.length - 1;
    final activeData = _pages[_currentPage];
    final activeColor = activeData['color'] as Color;

    return Scaffold(
      backgroundColor: AppColors.bgDarkest,
      body: SafeArea(
        child: Column(
          children: [
            // ── Top Header Bar ──
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  StatusBadge(
                    text: 'CYBER ONBOARDING',
                    color: activeColor,
                  ),
                  TextButton(
                    onPressed: _finishOnboarding,
                    child: Text(
                      'SKIP',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textSecondary.withValues(alpha: 0.8),
                        letterSpacing: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // ── PageView Content ──
            Expanded(
              child: PageView.builder(
                controller: _pageController,
                onPageChanged: (index) {
                  setState(() => _currentPage = index);
                },
                itemCount: _pages.length,
                itemBuilder: (context, index) {
                  final page = _pages[index];
                  final pageColor = page['color'] as Color;
                  final pageAccent = page['accent'] as Color;

                  return SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const SizedBox(height: 12),

                        // ── Glowing Image Feature Card ──
                        Container(
                          width: 170,
                          height: 170,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: [
                                pageColor.withValues(alpha: 0.25),
                                Colors.transparent,
                              ],
                            ),
                            border: Border.all(
                              color: pageColor.withValues(alpha: 0.35),
                              width: 1.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: pageColor.withValues(alpha: 0.2),
                                blurRadius: 40,
                                spreadRadius: 4,
                              ),
                            ],
                          ),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Padding(
                                padding: const EdgeInsets.all(22),
                                child: Image.asset(
                                  page['image'] as String,
                                  fit: BoxFit.contain,
                                  errorBuilder: (context, error, stackTrace) =>
                                      Icon(
                                    Icons.auto_awesome_rounded,
                                    size: 56,
                                    color: pageColor,
                                  ),
                                ),
                              ),
                              Positioned(
                                bottom: 8,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.bgDarkest,
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: pageAccent.withValues(alpha: 0.5),
                                      width: 1,
                                    ),
                                  ),
                                  child: Text(
                                    page['stat'] as String,
                                    style: TextStyle(
                                      fontSize: 8,
                                      fontWeight: FontWeight.w900,
                                      color: pageAccent,
                                      letterSpacing: 1.2,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 20),

                        // ── Sub-badge ──
                        Text(
                          page['badge'] as String,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: pageColor,
                            letterSpacing: 2.5,
                          ),
                        ),

                        const SizedBox(height: 8),

                        // ── Slide Title ──
                        Text(
                          page['title'] as String,
                          style: AppTextStyles.heroTitle.copyWith(
                            fontSize: 22,
                            height: 1.2,
                          ),
                          textAlign: TextAlign.center,
                        ),

                        const SizedBox(height: 10),

                        // ── Description ──
                        Text(
                          page['subtitle'] as String,
                          style: AppTextStyles.bodyText.copyWith(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                            height: 1.4,
                          ),
                          textAlign: TextAlign.center,
                        ),

                        const SizedBox(height: 12),
                      ],
                    ),
                  );
                },
              ),
            ),

            // ── Banner Ad in Onboarding Screen ──
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: AppBannerAd(
                height: 85,
                margin: const EdgeInsets.symmetric(vertical: 6),
                borderColor: activeColor.withValues(alpha: 0.4),
              ),
            ),

            // ── Page Dots & Navigation Action ──
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: Column(
                children: [
                  // Dot Indicators
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(_pages.length, (i) {
                      final isSelected = i == _currentPage;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        width: isSelected ? 28 : 8,
                        height: 8,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(4),
                          color: isSelected
                              ? activeColor
                              : AppColors.bgMedium.withValues(alpha: 0.6),
                          boxShadow: isSelected
                              ? [
                                  BoxShadow(
                                    color: activeColor.withValues(alpha: 0.5),
                                    blurRadius: 8,
                                  ),
                                ]
                              : null,
                        ),
                      );
                    }),
                  ),

                  const SizedBox(height: 20),

                  // Button
                  SizedBox(
                    width: double.infinity,
                    child: NeonButton(
                      text: isLast ? 'GET STARTED' : 'CONTINUE',
                      icon: isLast
                          ? Icons.rocket_launch_rounded
                          : Icons.arrow_forward_rounded,
                      gradientColors: isLast
                          ? [AppColors.accentCyan, AppColors.accentGreen]
                          : [activeColor, AppColors.accentPurple],
                      onPressed: _nextPage,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
