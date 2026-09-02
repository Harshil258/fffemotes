import 'package:flutter/material.dart';
import '../app_theme.dart';
import '../app_data.dart';
import '../ad_manager.dart';
import '../widgets/neon_button.dart';
import '../widgets/status_badge.dart';
import '../widgets/app_banner_ad.dart';
import 'how_to_use_screen.dart';

class LanguageSelectionScreen extends StatefulWidget {
  final bool isFromSettings;
  final bool isInitialLaunch;

  const LanguageSelectionScreen({
    super.key,
    this.isFromSettings = false,
    this.isInitialLaunch = false,
  });

  @override
  State<LanguageSelectionScreen> createState() =>
      _LanguageSelectionScreenState();
}

class _LanguageSelectionScreenState extends State<LanguageSelectionScreen> {
  late String _selectedCode;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _selectedCode = AppData.selectedLanguageCode;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<LanguageItem> get _filteredLanguages {
    if (_searchQuery.trim().isEmpty) {
      return AppData.languages;
    }
    final q = _searchQuery.toLowerCase().trim();
    return AppData.languages.where((l) {
      return l.name.toLowerCase().contains(q) ||
          l.nativeName.toLowerCase().contains(q) ||
          l.region.toLowerCase().contains(q);
    }).toList();
  }

  void _onConfirmLanguage() {
    AppData.saveLanguage(_selectedCode);

    AdManager.showAdWithCallback(context, () {
      if (!mounted) return;

      if (widget.isFromSettings) {
        Navigator.pop(context, _selectedCode);
      } else if (widget.isInitialLaunch) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => const HowToUseScreen(isFirstTime: true),
          ),
        );
      } else {
        Navigator.pop(context, _selectedCode);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredLanguages;

    return Scaffold(
      backgroundColor: AppColors.bgDarkest,
      body: SafeArea(
        child: Column(
          children: [
            // ── Top Bar ──
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Row(
                children: [
                  if (widget.isFromSettings || !widget.isInitialLaunch)
                    GestureDetector(
                      onTap: () => Navigator.pop(context),
                      child: Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppColors.accentCyan.withValues(alpha: 0.15),
                          border: Border.all(
                            color: AppColors.accentCyan.withValues(alpha: 0.4),
                            width: 1,
                          ),
                        ),
                        child: const Icon(
                          Icons.arrow_back_rounded,
                          color: AppColors.accentCyan,
                          size: 20,
                        ),
                      ),
                    )
                  else
                    const SizedBox(width: 42),
                  const Expanded(
                    child: Center(
                      child: StatusBadge(
                        text: 'LANGUAGE MATRIX',
                        color: AppColors.accentCyan,
                      ),
                    ),
                  ),
                  if (widget.isInitialLaunch)
                    TextButton(
                      onPressed: _onConfirmLanguage,
                      child: Text(
                        'SKIP',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: AppColors.accentCyan.withValues(alpha: 0.8),
                          letterSpacing: 1.5,
                        ),
                      ),
                    )
                  else
                    const SizedBox(width: 42),
                ],
              ),
            ),

            // ── Header Titles ──
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              child: Column(
                children: [
                  const Text(
                    'SELECT LANGUAGE',
                    style: AppTextStyles.screenTitle,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'अपनी भाषा चुनें • Choose your gaming terminal language',
                    style: AppTextStyles.bodyText.copyWith(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),

            // ── Search Input ──
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Container(
                height: 48,
                decoration: BoxDecoration(
                  color: AppColors.bgCard,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppColors.borderCyan.withValues(alpha: 0.3),
                    width: 1,
                  ),
                ),
                child: TextField(
                  controller: _searchController,
                  onChanged: (val) => setState(() => _searchQuery = val),
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Search Hindi, Gujarati, Marathi, Tamil...',
                    hintStyle: TextStyle(
                      color: AppColors.textMuted.withValues(alpha: 0.6),
                      fontSize: 12,
                    ),
                    prefixIcon: const Icon(
                      Icons.search_rounded,
                      color: AppColors.accentCyan,
                      size: 20,
                    ),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(
                              Icons.close_rounded,
                              color: AppColors.textMuted,
                              size: 18,
                            ),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                  ),
                ),
              ),
            ),

            // ── Banner Ad in Language Screen ──
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: AppBannerAd(
                height: 80,
                margin: EdgeInsets.symmetric(vertical: 6),
                borderColor: AppColors.borderCyan,
              ),
            ),

            // ── Language Grid List ──
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.translate_rounded,
                            size: 48,
                            color: AppColors.textMuted.withValues(alpha: 0.4),
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'No matching language found',
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final lang = filtered[index];
                        final isSelected = lang.code == _selectedCode;

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: GestureDetector(
                            onTap: () {
                              setState(() => _selectedCode = lang.code);
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 14,
                              ),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? AppColors.accentCyan.withValues(alpha: 0.12)
                                    : AppColors.bgCard,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: isSelected
                                      ? AppColors.accentCyan
                                      : AppColors.borderCyan.withValues(alpha: 0.2),
                                  width: isSelected ? 1.5 : 1,
                                ),
                                boxShadow: isSelected
                                    ? [
                                        BoxShadow(
                                          color: AppColors.accentCyan
                                              .withValues(alpha: 0.2),
                                          blurRadius: 12,
                                          spreadRadius: 1,
                                        ),
                                      ]
                                    : null,
                              ),
                              child: Row(
                                children: [
                                  // Symbol avatar
                                  Container(
                                    width: 44,
                                    height: 44,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: isSelected
                                          ? AppColors.accentCyan
                                              .withValues(alpha: 0.25)
                                          : AppColors.bgMedium,
                                      border: Border.all(
                                        color: isSelected
                                            ? AppColors.accentCyan
                                            : AppColors.borderCyan
                                                .withValues(alpha: 0.3),
                                        width: 1.5,
                                      ),
                                    ),
                                    child: Center(
                                      child: Text(
                                        lang.symbol,
                                        style: TextStyle(
                                          color: isSelected
                                              ? AppColors.accentCyan
                                              : AppColors.textPrimary,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 16),

                                  // Language details
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Text(
                                              lang.nativeName,
                                              style: TextStyle(
                                                fontSize: 16,
                                                fontWeight: FontWeight.w800,
                                                color: isSelected
                                                    ? AppColors.accentCyan
                                                    : AppColors.textPrimary,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Text(
                                              '(${lang.name})',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: isSelected
                                                    ? AppColors.accentCyan
                                                        .withValues(alpha: 0.8)
                                                    : AppColors.textMuted,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          lang.region,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w500,
                                            color: AppColors.textMuted
                                                .withValues(alpha: 0.8),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),

                                  // Radio / selection icon
                                  Container(
                                    width: 26,
                                    height: 26,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: isSelected
                                          ? AppColors.accentCyan
                                          : Colors.transparent,
                                      border: Border.all(
                                        color: isSelected
                                            ? AppColors.accentCyan
                                            : AppColors.textMuted
                                                .withValues(alpha: 0.4),
                                        width: 2,
                                      ),
                                    ),
                                    child: isSelected
                                        ? const Icon(
                                            Icons.check_rounded,
                                            size: 16,
                                            color: AppColors.bgDarkest,
                                          )
                                        : null,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),

            // ── Bottom Action Button ──
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: SizedBox(
                width: double.infinity,
                child: NeonButton(
                  text: widget.isFromSettings
                      ? 'APPLY LANGUAGE'
                      : 'CONTINUE',
                  icon: Icons.check_circle_rounded,
                  onPressed: _onConfirmLanguage,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
