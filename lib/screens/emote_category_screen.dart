import 'package:flutter/material.dart';
import '../app_theme.dart';
import '../app_data.dart';
import '../ad_manager.dart';
import '../widgets/emote_grid_card.dart';
import '../widgets/app_banner_ad.dart';
import 'emote_detail_screen.dart';

class EmoteCategoryScreen extends StatelessWidget {
  final EmoteCategory category;

  const EmoteCategoryScreen({super.key, required this.category});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgDark,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: Padding(
          padding: const EdgeInsets.only(left: 12),
          child: Center(
            child: GestureDetector(
              onTap: () => Navigator.pop(context),
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: AppColors.accentGreen.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: AppColors.accentGreen.withValues(alpha: 0.4),
                    width: 1,
                  ),
                ),
                child: const Icon(
                  Icons.arrow_back_rounded,
                  color: AppColors.accentGreen,
                  size: 20,
                ),
              ),
            ),
          ),
        ),
        centerTitle: true,
        title: Text(
          category.name,
          style: AppTextStyles.sectionTitle.copyWith(
            fontSize: 14,
            letterSpacing: 2.5,
          ),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          children: [
            const SizedBox(height: 16),

            // ── Section header with item count ──
            Row(
              children: [
                Container(
                  width: 3,
                  height: 20,
                  decoration: BoxDecoration(
                    color: AppColors.accentCyan,
                    borderRadius: BorderRadius.circular(2),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.accentCyan.withValues(alpha: 0.4),
                        blurRadius: 6,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                const Text(
                  'ASSET LIBRARY',
                  style: AppTextStyles.sectionTitle,
                ),
                const Spacer(),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(
                    color: AppColors.accentCyan.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: AppColors.accentCyan.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Text(
                    '${category.emotes.length} ITEMS',
                    style: AppTextStyles.label.copyWith(
                      color: AppColors.accentCyan,
                      fontSize: 10,
                      letterSpacing: 1.5,
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 20),

            // ── 2-column Grid with interleaved Banners ──
            Expanded(
              child: ListView.builder(
                physics: const BouncingScrollPhysics(),
                itemCount: (category.emotes.length / 2).ceil(),
                itemBuilder: (context, rowIndex) {
                  final firstIndex = rowIndex * 2;
                  final secondIndex = firstIndex + 1;
                  final hasSecond = secondIndex < category.emotes.length;

                  final firstEmote = category.emotes[firstIndex];
                  final secondEmote =
                      hasSecond ? category.emotes[secondIndex] : null;

                  return Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: AspectRatio(
                              aspectRatio: 0.82,
                              child: EmoteGridCard(
                                emote: firstEmote,
                                colorTheme: CardColorTheme.forIndex(firstIndex),
                                onTap: () {
                                  AdManager.showAdWithCallback(context, () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => EmoteDetailScreen(
                                            emote: firstEmote),
                                      ),
                                    );
                                  });
                                },
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: hasSecond
                                ? AspectRatio(
                                    aspectRatio: 0.82,
                                    child: EmoteGridCard(
                                      emote: secondEmote!,
                                      colorTheme:
                                          CardColorTheme.forIndex(secondIndex),
                                      onTap: () {
                                        AdManager.showAdWithCallback(context,
                                            () {
                                          Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (_) => EmoteDetailScreen(
                                                  emote: secondEmote),
                                            ),
                                          );
                                        });
                                      },
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      AppBannerAd(
                        height: 90,
                        margin: const EdgeInsets.symmetric(vertical: 6),
                        borderColor:
                            AppColors.borderCyan.withValues(alpha: 0.35),
                      ),
                      const SizedBox(height: 10),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
