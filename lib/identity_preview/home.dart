import 'package:flutter/material.dart';
import '../features/home/presentation/home_screen.dart';
import 'table.dart';

class IdentityHome extends StatelessWidget {
  const IdentityHome({super.key});

  @override
  Widget build(BuildContext context) {
    void openTable({bool draw = false}) => Navigator.of(context).push<void>(
          MaterialPageRoute(
              builder: (_) => IdentityTable(startInDrawPhase: draw)),
        );
    return HomeScreen(
      onCreateRoom: () => openTable(draw: true),
      onJoinByCode: () => openTable(draw: true),
      onBrowsePublicRooms: () => openTable(draw: true),
      onStartQuickPractice: openTable,
      onOpenHowToPlay: openTable,
      onOpenChallenges: () {},
      onOpenSettings: () {},
      onEditProfile: () {},
    );
  }
}
