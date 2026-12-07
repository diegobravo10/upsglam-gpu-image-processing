import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models.dart';
import '../core/state.dart';
import '../theme/ups_theme.dart';
import '../widgets/common.dart';
import '../widgets/nav.dart';

/// Notificaciones (el ♥ de arriba): me gusta, comentarios y nuevos seguidores.
class ActivityScreen extends ConsumerWidget {
  const ActivityScreen({super.key});

  String _section(DateTime? d) {
    if (d == null) return 'Anteriores';
    final diff = DateTime.now().difference(d.toLocal());
    if (diff.inHours < 24) return 'Hoy';
    if (diff.inDays < 7) return 'Esta semana';
    if (diff.inDays < 30) return 'Este mes';
    return 'Anteriores';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activity = ref.watch(activityProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Notificaciones')),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(activityProvider),
        child: activity.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => EmptyState(icon: Icons.cloud_off, title: 'No se pudo cargar', subtitle: '$e'),
          data: (items) {
            if (items.isEmpty) {
              return const EmptyState(
                icon: Icons.favorite_border,
                title: 'Actividad en tus publicaciones',
                subtitle: 'Cuando alguien le dé me gusta, comente o te siga, lo verás aquí.',
              );
            }
            final rows = <Widget>[];
            String? current;
            for (final a in items) {
              final s = _section(a.createdAt);
              if (s != current) {
                current = s;
                rows.add(Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
                  child: Text(s, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                ));
              }
              rows.add(_ActivityTile(a));
            }
            return ListView(padding: const EdgeInsets.only(bottom: 24), children: rows);
          },
        ),
      ),
    );
  }
}

class _ActivityTile extends StatelessWidget {
  const _ActivityTile(this.a);
  final Activity a;

  @override
  Widget build(BuildContext context) {
    final action = switch (a.type) {
      'like' => ' le gustó tu publicación.',
      'comment' => ' comentó: ${a.text ?? ''}',
      'follow' => ' comenzó a seguirte.',
      _ => '',
    };
    return InkWell(
      onTap: () => a.postId != null ? Nav.post(context, a.postId!) : Nav.user(context, a.actor.id),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            GestureDetector(
              onTap: () => Nav.user(context, a.actor.id),
              child: UpsAvatar(url: a.actor.avatarUrl, name: a.actor.label, radius: 22, ring: false),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: RichText(
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                text: TextSpan(
                  style: const TextStyle(color: Colors.black87, fontSize: 14, height: 1.3),
                  children: [
                    TextSpan(text: a.actor.handle, style: const TextStyle(fontWeight: FontWeight.w700)),
                    TextSpan(text: action),
                    TextSpan(
                        text: '  ${timeAgo(a.createdAt).replaceFirst('hace ', '')}',
                        style: const TextStyle(color: Ups.grey)),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            if (a.type == 'follow')
              FollowButton(userId: a.actor.id, following: a.actor.followedByMe, compact: true)
            else if (a.postImageUrl != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: CachedNetworkImage(
                  imageUrl: a.postImageUrl!,
                  cacheKey: stableImageKey(a.postImageUrl!),
                  useOldImageOnUrlChange: true,
                  fadeInDuration: const Duration(milliseconds: 120), width: 46, height: 46, fit: BoxFit.cover),
              ),
          ],
        ),
      ),
    );
  }
}
