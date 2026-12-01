import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/state.dart';
import '../theme/ups_theme.dart';
import '../widgets/common.dart';
import 'chats_screen.dart';
import 'feed_screen.dart';
import 'missions_screen.dart';
import 'search_screen.dart';
import 'user_profile_screen.dart';

/// Navegación estilo Instagram con barra flotante:
/// Inicio · Mensajes · Buscar · Misiones · Perfil.
class HomeShell extends ConsumerWidget {
  const HomeShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(realtimeProvider);
    final index = ref.watch(tabProvider);
    final myId = ref.watch(myIdProvider);
    final profile = ref.watch(profileProvider).valueOrNull;
    final unread = ref.watch(unreadChatsProvider);

    final pages = <Widget>[
      const FeedScreen(),
      const ChatsScreen(),
      const SearchScreen(),
      const MissionsScreen(),
      if (myId != null) UserProfileScreen(userId: myId, asTab: true) else const SizedBox(),
    ];

    void go(int i) {
      if (i == index) {
        // tocar de nuevo la pestaña refresca, como en Instagram
        if (i == 0) {
          ref.invalidate(feedProvider);
          ref.invalidate(storiesProvider);
        }
      }
      ref.read(tabProvider.notifier).state = i;
    }

    Widget item(int i, IconData icon, IconData active, {bool dot = false}) {
      final selected = index == i;
      return Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => go(i),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            decoration: BoxDecoration(
              color: selected ? Ups.navy.withValues(alpha: 0.08) : Colors.transparent,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(selected ? active : icon, color: Ups.navy, size: 27),
                if (dot)
                  Positioned(
                    top: 9,
                    right: 18,
                    child: Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: Colors.red,
                        shape: BoxShape.circle,
                        border: Border.all(color: Ups.white, width: 1.5),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      extendBody: true,
      body: IndexedStack(index: index, children: pages),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(14, 0, 14, 10),
        child: Container(
          height: 62,
          decoration: BoxDecoration(
            color: Ups.white.withValues(alpha: 0.97),
            borderRadius: BorderRadius.circular(32),
            border: Border.all(color: Ups.line),
            boxShadow: [
              BoxShadow(color: Ups.navy.withValues(alpha: 0.12), blurRadius: 18, offset: const Offset(0, 6)),
            ],
          ),
          child: Row(
            children: [
              item(0, Icons.home_outlined, Icons.home),
              item(1, Icons.send_outlined, Icons.send, dot: unread > 0),
              item(2, Icons.search, Icons.search),
              item(3, Icons.flag_outlined, Icons.flag),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => go(4),
                  child: Center(
                    child: UpsAvatar(
                      url: profile?.avatarUrl,
                      name: profile?.displayName ?? profile?.username,
                      radius: 13,
                      ring: index == 4,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
