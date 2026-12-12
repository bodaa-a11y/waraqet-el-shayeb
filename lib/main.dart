import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'config/supabase_config.dart';
import 'core/music/qada_music_controller.dart';
import 'features/chat/presentation/room_chat_sheet.dart';
import 'features/basra/presentation/basra_screen.dart';
import 'features/platform/game_platform.dart';
import 'features/platform/game_selection_screen.dart';
import 'features/game/application/game_controller.dart';
import 'features/game/application/game_visual_theme_provider.dart';
import 'features/game/domain/bot_behavior.dart';
import 'features/game/presentation/game_table_screen.dart';
import 'features/home/presentation/home_screen.dart';
import 'features/lobby/presentation/lobby_screen.dart';
import 'features/profile/presentation/onboarding_profile_screen.dart';
import 'features/results/presentation/results_and_challenges_screens.dart';
import 'features/rooms/presentation/rooms_screens.dart';
import 'features/rooms/presentation/room_connection_view.dart';
import 'features/splash/presentation/creative_splash_screen.dart';
import 'localization/ar_eg_strings.dart';
import 'theme/shayeb_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await _initializeSupabaseIfConfigured();
  runApp(
      const ProviderScope(child: ElShayebOnlineApp(gameSelectionFirst: true)));
}

Future<void> _initializeSupabaseIfConfigured() async {
  try {
    await Supabase.initialize(
      url: SupabaseConfig.activeUrl,
      publishableKey: SupabaseConfig.activeAnonKey,
      authOptions: const FlutterAuthClientOptions(
        authFlowType: AuthFlowType.implicit,
      ),
    );
  } catch (error, stack) {
    debugPrint('Supabase initialization failed: $error');
    debugPrintStack(stackTrace: stack);
  }
}

enum AppRouteStage {
  splash,
  gameSelection,
  basra,
  onboarding,
  home,
  createRoom,
  joinByCode,
  publicRooms,
  activeRoom,
  howToPlay,
  challengesLibrary,
  settings,
}

class ElShayebOnlineApp extends ConsumerStatefulWidget {
  const ElShayebOnlineApp({
    super.key,
    this.skipOnboarding = false,
    this.skipSplash,
    this.gameSelectionFirst = false,
  });

  final bool skipOnboarding;
  final bool? skipSplash;
  final bool gameSelectionFirst;

  @override
  ConsumerState<ElShayebOnlineApp> createState() => _ElShayebOnlineAppState();
}

class _ElShayebOnlineAppState extends ConsumerState<ElShayebOnlineApp> {
  late AppRouteStage _stage;
  bool _createPublicRoom = false;
  bool _guidedPractice = false;
  bool _firstProfile = true;
  AppRouteStage get _startPage => widget.gameSelectionFirst
      ? AppRouteStage.gameSelection
      : AppRouteStage.home;
  late final AppLifecycleListener _lifecycleListener;

  @override
  void initState() {
    super.initState();
    final effectiveSkipSplash = widget.skipSplash ?? widget.skipOnboarding;
    _stage = effectiveSkipSplash
        ? (widget.skipOnboarding ? _startPage : AppRouteStage.onboarding)
        : AppRouteStage.splash;
    _lifecycleListener = AppLifecycleListener(
      onPause: () => ref
          .read(qadaMusicProvider.notifier)
          .handleAppLifecycle(AppLifecycleState.paused),
      onHide: () => ref
          .read(qadaMusicProvider.notifier)
          .handleAppLifecycle(AppLifecycleState.hidden),
      onResume: () => ref
          .read(qadaMusicProvider.notifier)
          .handleAppLifecycle(AppLifecycleState.resumed),
    );
    Future.microtask(() {
      ref.read(playerProfileProvider.notifier).loadSavedPreferences();
      ref.read(gameVisualThemeProvider.notifier).loadSavedTheme();
      ref.read(qadaMusicProvider.notifier).loadPreferences();
    });
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    super.dispose();
  }

  Future<void> _openPracticeSetup(BuildContext pageContext) async {
    var difficulty = BotDifficulty.medium;
    var players = 4;
    final setup = await showModalBottomSheet<(BotDifficulty, int)>(
      context: pageContext,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('تمرّن مع الكمبيوتر',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              const Text('مستوى الكمبيوتر'),
              Wrap(spacing: 8, children: [
                for (final level in BotDifficulty.values)
                  ChoiceChip(
                      label: Text(level.label),
                      selected: difficulty == level,
                      onSelected: (_) => update(() => difficulty = level)),
              ]),
              const SizedBox(height: 10),
              const Text('عدد اللاعبين معاك'),
              Wrap(spacing: 8, children: [
                for (final seats in [2, 3, 4, 5, 6])
                  ChoiceChip(
                      label: Text('$seats'),
                      selected: players == seats,
                      onSelected: (_) => update(() => players = seats)),
              ]),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => Navigator.pop(context, (difficulty, players)),
                child: const Text('ادخل قعدة التدريب'),
              ),
            ],
          ),
        ),
      ),
    );
    if (setup != null && mounted) {
      await _startPractice(difficulty: setup.$1, players: setup.$2);
    }
  }

  Future<void> _startPractice({
    bool guided = false,
    BotDifficulty difficulty = BotDifficulty.medium,
    int players = 4,
  }) async {
    final profile = ref.read(playerProfileProvider);
    final room = await ref.read(activeGameSessionProvider.notifier).createRoom(
          title: 'قعدة ${profile.nickname}',
          maxPlayers: guided ? 2 : players,
          totalRounds: guided ? 1 : 5,
          direction: 'clockwise',
          visibility: 'private',
          challengeMode: guided ? 'disabled' : 'every_round',
          turnTimerSeconds: guided ? 0 : 45,
          localPracticeMode: true,
          botDifficulty: difficulty,
        );
    if (room != null && mounted) {
      setState(() {
        _guidedPractice = guided;
        _stage = AppRouteStage.activeRoom;
      });
    }
  }

  void _openChatModal(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const RoomChatSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(activeGameSessionProvider);

    return MaterialApp(
      title: ArEgStrings.gameTitle,
      debugShowCheckedModeBanner: false,
      theme: ShayebTheme.buildTheme(),
      locale: const Locale('ar', 'EG'),
      supportedLocales: const [Locale('ar', 'EG'), Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: Builder(
        builder: (innerContext) => AnimatedSwitcher(
          duration: const Duration(milliseconds: 450),
          child: KeyedSubtree(
            key: ValueKey(_stage == AppRouteStage.splash ? 'splash' : 'main'),
            child: _stage == AppRouteStage.activeRoom &&
                    session.isOnlineFirebase
                ? RoomConnectionView(
                    connection: session.connection,
                    hasSnapshot: session.room != null,
                    onRetry: ref
                        .read(activeGameSessionProvider.notifier)
                        .retryRoomConnection,
                    onLeave: () async {
                      await ref
                          .read(activeGameSessionProvider.notifier)
                          .leaveCurrentRoom();
                      if (mounted) setState(() => _stage = AppRouteStage.home);
                    },
                    child: _buildActiveScreen(innerContext, session),
                  )
                : _buildActiveScreen(innerContext, session),
          ),
        ),
      ),
    );
  }

  Widget _buildActiveScreen(
      BuildContext context, ActiveGameSessionState session) {
    final profile = ref.watch(playerProfileProvider);
    if (_stage == AppRouteStage.splash) {
      return CreativeSplashScreen(
        reducedMotion: profile.reducedMotion,
        onCompleted: () {
          if (!mounted) return;
          setState(() {
            _stage =
                widget.skipOnboarding ? _startPage : AppRouteStage.onboarding;
          });
        },
      );
    }

    // If a multiplayer room is active, route dynamically based on authoritative room status
    if (_stage == AppRouteStage.activeRoom && session.room != null) {
      final status = session.room!.status;
      if (status == 'playing') {
        return GameTableScreen(
          guidedPractice: _guidedPractice && !session.isOnlineFirebase,
          onOpenChat: () => _openChatModal(context),
          onLeaveMatch: () => setState(() => _stage = AppRouteStage.home),
        );
      }
      if (status == 'round_results' || status == 'finished') {
        return ResultsAndChallengeScreen(
          onOpenChat: () => _openChatModal(context),
          onReturnHome: () => setState(() => _stage = AppRouteStage.home),
        );
      }
      return LobbyScreen(
        onLeaveLobby: () => setState(() => _stage = AppRouteStage.home),
        onOpenChat: () => _openChatModal(context),
      );
    }

    switch (_stage) {
      case AppRouteStage.splash:
      case AppRouteStage.gameSelection:
        return GameSelectionScreen(onOpen: (game) {
          setState(() => _stage = game == GameKind.basra
              ? AppRouteStage.basra
              : AppRouteStage.home);
        });
      case AppRouteStage.basra:
        return BasraScreen(
            onBack: () => setState(() => _stage = AppRouteStage.gameSelection));
      case AppRouteStage.onboarding:
        return OnboardingProfileScreen(
          onCompleted: () => setState(() {
            _stage = _firstProfile ? _startPage : AppRouteStage.home;
            _firstProfile = false;
          }),
        );
      case AppRouteStage.createRoom:
        return CreateRoomScreen(
          initiallyPublic: _createPublicRoom,
          onRoomCreated: (_) =>
              setState(() => _stage = AppRouteStage.activeRoom),
          onBack: () => setState(() => _stage = AppRouteStage.home),
        );
      case AppRouteStage.joinByCode:
        return JoinRoomScreen(
          onJoined: (_) => setState(() => _stage = AppRouteStage.activeRoom),
          onBack: () => setState(() => _stage = AppRouteStage.home),
        );
      case AppRouteStage.publicRooms:
        return PublicRoomsScreen(
          onJoinRoomId: (_) =>
              setState(() => _stage = AppRouteStage.activeRoom),
          onCreateInstead: () => setState(() {
            _createPublicRoom = true;
            _stage = AppRouteStage.createRoom;
          }),
          onBack: () => setState(() => _stage = AppRouteStage.home),
        );
      case AppRouteStage.howToPlay:
        return HowToPlayScreen(
          onPractice: () => _startPractice(guided: true),
          onBack: () => setState(() => _stage = AppRouteStage.home),
        );
      case AppRouteStage.challengesLibrary:
        return ChallengesLibraryScreen(
          onBack: () => setState(() => _stage = AppRouteStage.home),
        );
      case AppRouteStage.settings:
        return SettingsScreen(
          onBack: () => setState(() => _stage = AppRouteStage.home),
          onEditProfile: () =>
              setState(() => _stage = AppRouteStage.onboarding),
          onOpenHowToPlay: () =>
              setState(() => _stage = AppRouteStage.howToPlay),
        );
      case AppRouteStage.home:
      case AppRouteStage.activeRoom:
        return HomeScreen(
          onGameSelection: widget.gameSelectionFirst
              ? () => setState(() => _stage = AppRouteStage.gameSelection)
              : null,
          onCreateRoom: () => setState(() {
            _createPublicRoom = false;
            _stage = AppRouteStage.createRoom;
          }),
          onJoinByCode: () => setState(() => _stage = AppRouteStage.joinByCode),
          onBrowsePublicRooms: () =>
              setState(() => _stage = AppRouteStage.publicRooms),
          onStartQuickPractice: () => _openPracticeSetup(context),
          onOpenHowToPlay: () =>
              setState(() => _stage = AppRouteStage.howToPlay),
          onOpenChallenges: () =>
              setState(() => _stage = AppRouteStage.challengesLibrary),
          onOpenSettings: () => setState(() => _stage = AppRouteStage.settings),
          onEditProfile: () =>
              setState(() => _stage = AppRouteStage.onboarding),
        );
    }
  }
}
