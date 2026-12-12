import '../../../../theme/cafe_style.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../application/game_visual_theme_provider.dart';
import '../../domain/game_visual_theme.dart';

/// Compact in-game switcher. Both themes share the same game controller.
class ThemeSwitcherWidget extends ConsumerWidget {
  const ThemeSwitcherWidget({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(gameVisualThemeProvider);
    final theme = GameVisualTheme.fromType(current);
    return PopupMenuButton<GameVisualThemeType>(
      key: const Key('visual_theme_switcher'),
      tooltip: 'غيّر شكل القعدة',
      initialValue: current,
      onSelected: (next) {
        ref.read(gameVisualThemeProvider.notifier).setTheme(next);
      },
      color: const Color(0xFF2B211B),
      position: PopupMenuPosition.under,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: theme.goldColor.withValues(alpha: 0.8)),
        borderRadius: BorderRadius.circular(16),
      ),
      itemBuilder: (context) => [
        for (final type in GameVisualThemeType.values)
          PopupMenuItem<GameVisualThemeType>(
            value: type,
            child: Row(
              children: [
                CafeIcon(
                  type == GameVisualThemeType.ahwaClassic
                      ? CafeArt.coffee
                      : CafeArt.night,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(GameVisualTheme.fromType(type).title),
                ),
                if (current == type) const CafeIcon(CafeArt.check),
              ],
            ),
          ),
      ],
      child: Semantics(
        button: true,
        label: 'غيّر المنظر، الشكل الحالي ${theme.title}',
        child: Container(
          key: const Key('theme_switcher_button'),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xE8261A13),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: theme.goldColor, width: 1.25),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CafeIcon(
                current == GameVisualThemeType.ahwaClassic
                    ? CafeArt.coffee
                    : CafeArt.night,
                size: 16,
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  theme.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: theme.goldColor,
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(width: 3),
              const CafeIcon(CafeArt.chevron, size: 15),
            ],
          ),
        ),
      ),
    );
  }
}
