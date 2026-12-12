import 'package:flutter/material.dart';

import '../../theme/cafe_style.dart';
import '../music/presentation/qada_music_player.dart';
import 'game_platform.dart';

class GameSelectionScreen extends StatelessWidget {
  const GameSelectionScreen({super.key, required this.onOpen});
  final ValueChanged<GameKind> onOpen;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Cafe.night,
        appBar: AppBar(
            backgroundColor: Cafe.night,
            title: const Text('قهوة الشايب'),
            actions: [
              ArtAction(
                  label: 'راديو القعدة',
                  art: CafeArt.radio,
                  dark: true,
                  onTap: () => showQadaMusicSheet(context)),
              const SizedBox(width: 8),
            ]),
        body: SafeArea(
            child: Center(
                child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                Container(
                    padding: const EdgeInsets.all(21),
                    decoration: BoxDecoration(
                        color: Cafe.wine,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: Cafe.copper)),
                    child: Row(children: [
                      const SizedBox(
                          width: 79,
                          height: 81,
                          child: CafeImage(CafeArt.shayeb)),
                      const SizedBox(width: 15),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text('اختار لعبتك',
                                style: Cafe.text(31,
                                    color: Cafe.paper,
                                    weight: FontWeight.w900)),
                            Text('قعدة كوتشينة مع أصحابك أو مع الكمبيوتر.',
                                style: Cafe.text(14, color: Cafe.cream)),
                          ])),
                    ])),
                const SizedBox(height: 14),
                for (final game in GameKind.values) ...[
                  _GameTile(
                      game: game,
                      onTap: game.available ? () => onOpen(game) : null),
                  const SizedBox(height: 10),
                ],
              ]),
        ))),
      );
}

class _GameTile extends StatelessWidget {
  const _GameTile({required this.game, this.onTap});
  final GameKind game;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final art = switch (game) {
      GameKind.shayeb => CafeArt.shayeb,
      GameKind.basra => CafeArt.basra,
      GameKind.estimation => CafeArt.trophy,
      GameKind.crazyEights => CafeArt.cards,
    };
    return Material(
      color: game.available ? Cafe.panel : Cafe.deep,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                CafeImage(art, size: 62),
                const SizedBox(width: 13),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(game.title,
                          style: Cafe.text(19,
                              color: Cafe.paper, weight: FontWeight.w800)),
                      Text(game.description,
                          style: Cafe.text(13, color: Cafe.cream)),
                      Text(game.subtitle,
                          style: Cafe.text(12,
                              color: Cafe.copper, weight: FontWeight.w700)),
                    ])),
                if (onTap != null) ...[
                  const SizedBox(width: 9),
                  const CafeImage(CafeArt.play, size: 30)
                ],
              ]))),
    );
  }
}
