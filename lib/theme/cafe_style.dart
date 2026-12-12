import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

abstract final class Cafe {
  static const cream = Color(0xFFF7EFE3);
  static const paper = Color(0xFFFFF8EE);
  static const line = Color(0xFFE1CEBC);
  static const ink = Color(0xFF35232B);
  static const muted = Color(0xFF775A5A);
  static const wine = Color(0xFF622C42);
  static const deep = Color(0xFF452133);
  static const night = Color(0xFF281820);
  static const panel = Color(0xFF3A2530);
  static const copper = Color(0xFFD9AA83);
  static const lightMuted = Color(0xFFD9BEB5);

  static TextStyle text(
    double size, {
    Color color = ink,
    FontWeight weight = FontWeight.w400,
    double height = 1.45,
  }) =>
      TextStyle(
        fontSize: size,
        color: color,
        fontWeight: weight,
        height: height,
      );
}

enum CafeArt {
  play,
  rooms,
  cards,
  trophy,
  profile,
  help,
  settings,
  sort,
  hint,
  expand,
  back,
  link,
  coffee,
  friends,
  sound,
  reaction,
  shayeb,
  court,
  jack,
  cardBack,
  challengeDeal,
  basra,
  botTeacher,
  botLucky,
  botPrince,
  botSabry,
  botCool,
  table,
  radio,
  musicNote,
  playMusic,
  pauseMusic,
  skipNext,
  skipPrev,
  shuffleMusic,
  repeatMusic,
  volumeMute,
  chat,
  microphone,
  microphoneOff,
  close,
  send,
  check,
  waiting,
  photo,
  copy,
  share,
  door,
  refresh,
  key,
  add,
  trash,
  removePlayer,
  seat,
  home,
  edit,
  night,
  shield,
  info,
  connectivityOff,
  touch,
  chevron;

  String get file => switch (this) {
        cardBack => 'card_back',
        challengeDeal => 'challenge_deal',
        botTeacher => 'bot_teacher',
        botLucky => 'bot_lucky',
        botPrince => 'bot_prince',
        botSabry => 'bot_sabry',
        botCool => 'bot_cool',
        musicNote => 'music_note',
        playMusic => 'play_music',
        pauseMusic => 'pause_music',
        skipNext => 'skip_next',
        skipPrev => 'skip_prev',
        shuffleMusic => 'shuffle_music',
        repeatMusic => 'repeat_music',
        volumeMute => 'volume_mute',
        microphoneOff => 'microphone_off',
        removePlayer => 'remove_player',
        connectivityOff => 'connectivity_off',
        _ => name,
      };
}

class CafeImage extends StatelessWidget {
  const CafeImage(this.art, {super.key, this.size, this.fit = BoxFit.contain});

  final CafeArt art;
  final double? size;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
        'assets/identity/vectors/${art.file}.svg',
        width: size,
        height: size,
        fit: fit,
        excludeFromSemantics: true,
      );
}

enum CafeIconState { active, inactive, muted, disabled }

/// Small toolbar glyphs use the same SVGs as the larger illustrations.
class CafeIcon extends StatelessWidget {
  const CafeIcon(
    this.art, {
    super.key,
    this.size = 24,
    this.semanticLabel,
    this.state = CafeIconState.active,
  });

  final CafeArt art;
  final double size;
  final String? semanticLabel;
  final CafeIconState state;

  @override
  Widget build(BuildContext context) {
    final inherited = IconTheme.of(context).opacity ?? 1;
    final opacity = switch (state) {
      CafeIconState.active => 1.0,
      CafeIconState.inactive => .74,
      CafeIconState.muted => .64,
      CafeIconState.disabled => .40,
    };
    final image = Opacity(
      opacity: opacity * inherited,
      child: CafeImage(art, size: size),
    );
    return semanticLabel == null
        ? image
        : Semantics(label: semanticLabel, child: image);
  }
}

class ArtAction extends StatefulWidget {
  const ArtAction({
    super.key,
    required this.label,
    required this.art,
    required this.onTap,
    this.dark = false,
  });

  final String label;
  final CafeArt art;
  final VoidCallback? onTap;
  final bool dark;

  @override
  State<ArtAction> createState() => _ArtActionState();
}

class _ArtActionState extends State<ArtAction> {
  bool _pressed = false;

  void _press(bool pressed) {
    if (_pressed != pressed && mounted) setState(() => _pressed = pressed);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return Listener(
      onPointerDown: enabled ? (_) => _press(true) : null,
      onPointerUp: (_) => _press(false),
      onPointerCancel: (_) => _press(false),
      child: IconButton(
        tooltip: widget.label,
        onPressed: widget.onTap,
        constraints: const BoxConstraints.tightFor(width: 46, height: 46),
        padding: EdgeInsets.zero,
        style: IconButton.styleFrom(
          backgroundColor: widget.dark ? Cafe.panel : Cafe.paper,
          side: BorderSide(
              color: widget.dark ? const Color(0xFF654553) : Cafe.line),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        icon: AnimatedScale(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 140),
          scale: _pressed && enabled ? .91 : 1,
          child: CafeIcon(widget.art,
              size: 28,
              state: enabled ? CafeIconState.active : CafeIconState.disabled),
        ),
      ),
    );
  }
}

class CafeMark extends StatelessWidget {
  const CafeMark({super.key, this.dark = false});

  final bool dark;

  @override
  Widget build(BuildContext context) => Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: dark ? Cafe.panel : Cafe.deep,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: const Color(0xFF8E6159)),
        ),
        child: const Center(child: CafeImage(CafeArt.coffee, size: 29)),
      );
}

void showCafeSheet(BuildContext context, String title, String body) {
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: Cafe.cream,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Cafe.text(23, weight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text(body, style: Cafe.text(15, color: Cafe.muted, height: 1.8)),
            const SizedBox(height: 14),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('تمام'),
            ),
          ],
        ),
      ),
    ),
  );
}

class CafeAvatar extends StatelessWidget {
  const CafeAvatar(this.id, {super.key, this.size = 36});
  final String id;
  final double size;

  @override
  Widget build(BuildContext context) {
    final art = switch (id) {
      'avatar_1' || 'avatar_3' => CafeArt.shayeb,
      'avatar_2' || 'avatar_5' => CafeArt.jack,
      'avatar_4' => CafeArt.court,
      'avatar_6' => CafeArt.friends,
      'avatar_7' => CafeArt.coffee,
      'avatar_8' => CafeArt.trophy,
      'bot_teacher' => CafeArt.botTeacher,
      'bot_lucky' => CafeArt.botLucky,
      'bot_prince' => CafeArt.botPrince,
      'bot_sabry' => CafeArt.botSabry,
      'bot_cool' => CafeArt.botCool,
      _ => CafeArt.profile,
    };
    return CafeImage(art, size: size);
  }
}

class CafeReaction extends StatelessWidget {
  const CafeReaction(this.text, {super.key, this.size = 25});
  final String text;
  final double size;

  static String labelFor(String text) => switch (text) {
        '\u{1f602}' => 'ضحكة',
        '\u{1f631}' => 'مفاجأة',
        '\u{1f451}' => 'برافو',
        '\u{1f480}' => 'يا ساتر',
        '\u{2615}' => 'قهوة',
        '\u{1f474}' => 'الشايب',
        '\u{1f525}' => 'عاش',
        _ => withoutDecorativeCharacters(text),
      };

  @override
  Widget build(BuildContext context) {
    final label = labelFor(text);
    final art = switch (label) {
      'برافو' => CafeArt.trophy,
      'قهوة' => CafeArt.coffee,
      'الشايب' => CafeArt.shayeb,
      'مفاجأة' || 'يا ساتر' => CafeArt.hint,
      'عاش' => CafeArt.play,
      _ => CafeArt.reaction,
    };
    return Semantics(label: label, child: CafeImage(art, size: size));
  }
}

final _decorativeCharacters = RegExp(
  r'[\u{1f000}-\u{1faff}\u{2600}-\u{27bf}\u{200d}\u{fe0e}\u{fe0f}\u{20e3}]',
  unicode: true,
);

String withoutDecorativeCharacters(String text) => text
    .replaceAllMapped(
      _decorativeCharacters,
      (match) => '♥♦♣♠✓'.contains(match[0]!) ? match[0]! : '',
    )
    .trim();
