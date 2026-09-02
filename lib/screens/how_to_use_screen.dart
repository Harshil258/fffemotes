import 'package:flutter/material.dart';
import '../app_theme.dart';
import '../app_data.dart';
import '../ad_manager.dart';
import '../widgets/glass_card.dart';
import '../widgets/neon_button.dart';
import '../widgets/status_badge.dart';
import '../widgets/app_banner_ad.dart';
import 'home_screen.dart';

class HowToUseScreen extends StatefulWidget {
  final bool isFirstTime;
  final bool isFromSettings;

  const HowToUseScreen({
    super.key,
    this.isFirstTime = true,
    this.isFromSettings = false,
  });

  @override
  State<HowToUseScreen> createState() => _HowToUseScreenState();
}

class _HowToUseScreenState extends State<HowToUseScreen> {
  final PageController _pageController = PageController();
  int _currentPage = 0;

  final List<_GuidePageData> _guidePages = [
    // ── PAGE 1: BROWSE EMOTES & WEAPONS ──
    const _GuidePageData(
      stepNumber: '01',
      stepTitle: 'STEP 01 // EXPLORATION',
      mainTitle: 'BROWSE & SELECT EMOTES',
      subtitle:
          'Explore an extensive vault of legendary Free Fire emotes, battle dances, and level 7 evo weapons.',
      accentColor: AppColors.accentCyan,
      secondaryColor: AppColors.accentPurple,
      showcaseType: _ShowcaseType.emotes,
      points: [
        'Browse 150+ Mythic, Legendary & Epic Emotes',
        'Inspect full animated choreography & move types',
        'Preview high-res character dance sequences',
      ],
    ),

    // ── PAGE 2: UID & IDENTITY PROTOCOL ──
    const _GuidePageData(
      stepNumber: '02',
      stepTitle: 'STEP 02 // CONFIGURATION',
      mainTitle: 'ENTER UID & SELECT BRACKET',
      subtitle:
          'Choose your competitive league tier and configure your Player UID for secure handshake targeting.',
      accentColor: AppColors.accentGold,
      secondaryColor: AppColors.accentPink,
      showcaseType: _ShowcaseType.uidProtocol,
      points: [
        'Select your competitive bracket (Gold to Grandmaster)',
        'Input your 9-digit in-game Player UID',
        '256-bit simulated encrypted bypass protocol',
      ],
    ),

    // ── PAGE 3: SERVER GATEWAY & SYNC ──
    const _GuidePageData(
      stepNumber: '03',
      stepTitle: 'STEP 03 // SYNCHRONIZATION',
      mainTitle: 'CONNECT SERVER & SYNC VAULT',
      subtitle:
          'Connect to lowest-latency regional gateways and initiate real-time synchronization directly to your game inventory.',
      accentColor: AppColors.accentGreen,
      secondaryColor: AppColors.accentCyan,
      showcaseType: _ShowcaseType.serverSync,
      points: [
        'Select optimal low-ping servers (India, Asia, Global)',
        'Instant uplink telemetry & status confirmation',
        '100% Free, safe and unlimited daily unlocks',
      ],
    ),
  ];

  void _finishGuide() {
    AppData.markGuideAsSeen();

    AdManager.showAdWithCallback(context, () {
      if (!mounted) return;

      if (widget.isFromSettings) {
        Navigator.pop(context);
      } else {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => const HomeScreen(),
          ),
        );
      }
    });
  }

  void _nextPage() {
    if (_currentPage < _guidePages.length - 1) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOutCubic,
      );
    } else {
      _finishGuide();
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isLast = _currentPage == _guidePages.length - 1;
    final currentData = _guidePages[_currentPage];
    final activeColor = currentData.accentColor;

    return Scaffold(
      backgroundColor: AppColors.bgDarkest,
      body: SafeArea(
        child: Column(
          children: [
            // ── Top Bar ──
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              child: Row(
                children: [
                  if (widget.isFromSettings)
                    GestureDetector(
                      onTap: () => Navigator.pop(context),
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: activeColor.withValues(alpha: 0.15),
                          border: Border.all(
                            color: activeColor.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Icon(
                          Icons.arrow_back_rounded,
                          color: activeColor,
                          size: 18,
                        ),
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: activeColor.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: activeColor.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Text(
                        'STEP ${_currentPage + 1} OF ${_guidePages.length}',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          color: activeColor,
                          letterSpacing: 1.5,
                        ),
                      ),
                    ),
                  const Spacer(),
                  StatusBadge(
                    text: 'HOW TO USE GUIDE',
                    color: activeColor,
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: _finishGuide,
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
                itemCount: _guidePages.length,
                itemBuilder: (context, index) {
                  final page = _guidePages[index];
                  return _GuideSlideContent(data: page);
                },
              ),
            ),

            // ── Banner Ad in How-To-Use Screen ──
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: AppBannerAd(
                height: 85,
                margin: const EdgeInsets.symmetric(vertical: 4),
                borderColor: activeColor.withValues(alpha: 0.4),
              ),
            ),

            // ── Bottom Navigation Controls ──
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: Column(
                children: [
                  // Animated Page Indicator Dots
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(_guidePages.length, (i) {
                      final isSelected = i == _currentPage;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        width: isSelected ? 30 : 8,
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

                  const SizedBox(height: 16),

                  // Action Button
                  SizedBox(
                    width: double.infinity,
                    child: NeonButton(
                      text: isLast ? 'GET STARTED & LAUNCH' : 'NEXT STEP',
                      icon: isLast
                          ? Icons.rocket_launch_rounded
                          : Icons.arrow_forward_rounded,
                      gradientColors: isLast
                          ? [AppColors.accentCyan, AppColors.accentGreen]
                          : [activeColor, currentData.secondaryColor],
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

// ── Slide Content Widget ───────────────────────────────────────────────────
class _GuideSlideContent extends StatelessWidget {
  final _GuidePageData data;

  const _GuideSlideContent({required this.data});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        children: [
          const SizedBox(height: 6),

          // ── Step Tag ──
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: data.accentColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: data.accentColor.withValues(alpha: 0.4),
                width: 1,
              ),
            ),
            child: Text(
              data.stepTitle,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w900,
                color: data.accentColor,
                letterSpacing: 2,
              ),
            ),
          ),
          const SizedBox(height: 8),

          // ── Main Title ──
          Text(
            data.mainTitle,
            style: AppTextStyles.heroTitle.copyWith(
              fontSize: 22,
              height: 1.15,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),

          // ── Subtitle ──
          Text(
            data.subtitle,
            style: AppTextStyles.bodyText.copyWith(
              fontSize: 12,
              color: AppColors.textSecondary,
              height: 1.35,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 14),

          // ── Interactive Visual Showcase Card ──
          _buildShowcase(context),

          const SizedBox(height: 14),

          // ── Key Step Points ──
          ...List.generate(data.points.length, (index) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: data.accentColor.withValues(alpha: 0.15),
                      border: Border.all(
                        color: data.accentColor.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Center(
                      child: Icon(
                        Icons.check_rounded,
                        size: 12,
                        color: data.accentColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      data.points[index],
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),

          const SizedBox(height: 10),
        ],
      ),
    );
  }

  Widget _buildShowcase(BuildContext context) {
    switch (data.showcaseType) {
      case _ShowcaseType.emotes:
        return _buildEmoteShowcase();
      case _ShowcaseType.uidProtocol:
        return _buildUidShowcase();
      case _ShowcaseType.serverSync:
        return _buildServerSyncShowcase();
    }
  }

  // ── Showcase 1: Popular Emotes Grid ──
  Widget _buildEmoteShowcase() {
    return GlassCard(
      borderColor: data.accentColor.withValues(alpha: 0.35),
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Row(
            children: [
              // Emote 1 Card
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.bgDarkest,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.accentGold.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Column(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.asset(
                          'assets/images/ff_char_1.webp',
                          height: 70,
                          fit: BoxFit.contain,
                          errorBuilder: (context, error, stackTrace) =>
                              const Icon(
                            Icons.person_rounded,
                            size: 50,
                            color: AppColors.accentGold,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'APEX VICTORY',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          color: AppColors.textPrimary,
                          letterSpacing: 0.5,
                        ),
                        maxLines: 1,
                      ),
                      const SizedBox(height: 2),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.accentGold.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          'MYTHIC DANCE',
                          style: TextStyle(
                            fontSize: 7,
                            fontWeight: FontWeight.w900,
                            color: AppColors.accentGold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),

              // Emote 2 Card
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.bgDarkest,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.accentCyan.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Column(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.asset(
                          'assets/images/ff_char_4.webp',
                          height: 70,
                          fit: BoxFit.contain,
                          errorBuilder: (context, error, stackTrace) =>
                              const Icon(
                            Icons.person_rounded,
                            size: 50,
                            color: AppColors.accentCyan,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'COBRA SURGE',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          color: AppColors.textPrimary,
                          letterSpacing: 0.5,
                        ),
                        maxLines: 1,
                      ),
                      const SizedBox(height: 2),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.accentCyan.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          'LEGENDARY TAUNT',
                          style: TextStyle(
                            fontSize: 7,
                            fontWeight: FontWeight.w900,
                            color: AppColors.accentCyan,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: data.accentColor.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.touch_app_rounded,
                  size: 14,
                  color: data.accentColor,
                ),
                const SizedBox(width: 6),
                Text(
                  'TAP ANY EMOTE TO START SYNC PROTOCOL',
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    color: data.accentColor,
                    letterSpacing: 1,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Showcase 2: UID & Tier Configuration ──
  Widget _buildUidShowcase() {
    return GlassCard(
      borderColor: data.accentColor.withValues(alpha: 0.35),
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          // Simulated UID Box
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.bgDarkest,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: data.accentColor.withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.person_pin_rounded,
                  color: data.accentColor,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'PLAYER UID TARGET',
                        style: TextStyle(
                          fontSize: 8,
                          fontWeight: FontWeight.w800,
                          color: data.accentColor,
                          letterSpacing: 1,
                        ),
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        '849201948 // VALIDATED',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                          color: AppColors.textPrimary,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.check_circle_rounded,
                  color: AppColors.accentGreen,
                  size: 18,
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // League Brackets Row
          Row(
            children: [
              _buildTierMiniPill('GOLD III', AppColors.accentGold),
              const SizedBox(width: 6),
              _buildTierMiniPill('HEROIC', AppColors.accentCyan),
              const SizedBox(width: 6),
              _buildTierMiniPill('GRANDMASTER', AppColors.accentPurple),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTierMiniPill(String name, Color col) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(
          color: col.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: col.withValues(alpha: 0.4),
          ),
        ),
        child: Center(
          child: Text(
            name,
            style: TextStyle(
              fontSize: 8,
              fontWeight: FontWeight.w900,
              color: col,
              letterSpacing: 0.5,
            ),
          ),
        ),
      ),
    );
  }

  // ── Showcase 3: Regional Server Ping & Handshake ──
  Widget _buildServerSyncShowcase() {
    return GlassCard(
      borderColor: data.accentColor.withValues(alpha: 0.35),
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.bgDarkest,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: AppColors.accentGreen.withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.accentGreen.withValues(alpha: 0.15),
                  ),
                  child: const Icon(
                    Icons.dns_rounded,
                    color: AppColors.accentGreen,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'INDIA & SOUTH ASIA',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'LATENCY: 42ms // STABLE',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                          color: AppColors.accentGreen,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.accentGreen.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text(
                    'ONLINE',
                    style: TextStyle(
                      fontSize: 8,
                      fontWeight: FontWeight.w900,
                      color: AppColors.accentGreen,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Uplink Status banner
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.accentCyan.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: AppColors.accentCyan.withValues(alpha: 0.3),
              ),
            ),
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.verified_rounded,
                  size: 16,
                  color: AppColors.accentCyan,
                ),
                SizedBox(width: 8),
                Text(
                  'HANDSHAKE PROTOCOL READY',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    color: AppColors.accentCyan,
                    letterSpacing: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Models & Enums ─────────────────────────────────────────────────────────
enum _ShowcaseType {
  emotes,
  uidProtocol,
  serverSync,
}

class _GuidePageData {
  final String stepNumber;
  final String stepTitle;
  final String mainTitle;
  final String subtitle;
  final Color accentColor;
  final Color secondaryColor;
  final _ShowcaseType showcaseType;
  final List<String> points;

  const _GuidePageData({
    required this.stepNumber,
    required this.stepTitle,
    required this.mainTitle,
    required this.subtitle,
    required this.accentColor,
    required this.secondaryColor,
    required this.showcaseType,
    required this.points,
  });
}
