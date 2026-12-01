import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models.dart';
import '../core/state.dart';
import '../theme/ups_theme.dart';
import '../widgets/common.dart';
import '../widgets/nav.dart';

final _connectionsProvider =
    FutureProvider.family<List<UserSummary>, (String, bool)>((ref, args) {
  final api = ref.watch(apiProvider);
  return args.$2 ? api.followers(args.$1) : api.following(args.$1);
});

/// Lista de seguidores o seguidos.
class ConnectionsScreen extends ConsumerWidget {
  const ConnectionsScreen({required this.userId, required this.username, required this.followers, super.key});

  final String userId;
  final String username;
  final bool followers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(_connectionsProvider((userId, followers)));
    final myId = ref.watch(myIdProvider);
    return Scaffold(
      appBar: AppBar(title: Text('$username · ${followers ? 'Seguidores' : 'Seguidos'}')),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(_connectionsProvider),
        child: list.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => EmptyState(icon: Icons.cloud_off, title: 'No se pudo cargar', subtitle: '$e'),
          data: (users) => users.isEmpty
              ? EmptyState(
                  icon: Icons.people_outline,
                  title: followers ? 'Aún no hay seguidores' : 'Aún no sigue a nadie',
                )
              : ListView(
                  children: [
                    for (final u in users)
                      ListTile(
                        onTap: () => Nav.user(context, u.id),
                        leading: UpsAvatar(url: u.avatarUrl, name: u.label, radius: 24, ring: false),
                        title: Text(u.handle, style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(u.label, style: const TextStyle(color: Ups.grey)),
                        trailing: u.id == myId
                            ? null
                            : FollowButton(userId: u.id, following: u.followedByMe, compact: true),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}
