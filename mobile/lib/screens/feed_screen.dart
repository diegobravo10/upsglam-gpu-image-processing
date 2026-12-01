import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models.dart';
import '../core/state.dart';
import '../theme/ups_theme.dart';
import '../widgets/common.dart';
import '../widgets/nav.dart';
import '../widgets/post_card.dart';
import 'activity_screen.dart';
import 'story_viewer.dart';

class FeedScreen extends ConsumerWidget {
  const FeedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const FeedQuery query = (limit: 30, offset: 0);
    final feed = ref.watch(feedProvider(query));
    final activity = ref.watch(activityProvider).valueOrNull ?? const <Activity>[];
    final recent = activity.any((a) =>
        a.createdAt != null && DateTime.now().difference(a.createdAt!.toLocal()).inHours < 24);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Crear',
          icon: const Icon(Icons.add, size: 30),
          onPressed: () => Nav.create(context),
        ),
        centerTitle: true,
        title: const UpsLogo(size: 28),
        actions: [
          IconButton(
            tooltip: 'Notificaciones',
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                const Icon(Icons.favorite_border, size: 28),
                if (recent)
                  Positioned(
                    right: -1,
                    top: -1,
                    child: Container(
                      width: 9,
                      height: 9,
                      decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
                    ),
                  ),
              ],
            ),
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => const ActivityScreen())),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: RefreshIndicator(
        color: Ups.navy,
        onRefresh: () async {
          ref.invalidate(feedProvider);
          ref.invalidate(storiesProvider);
          ref.invalidate(activityProvider);
          ref.invalidate(chatsProvider);
        },
        child: feed.when(
          loading: () => ListView(children: const [
            StoriesBar(),
            SizedBox(height: 120),
            Center(child: CircularProgressIndicator()),
          ]),
          error: (error, _) => EmptyState(
            icon: Icons.cloud_off,
            title: 'No se pudo cargar el inicio',
            subtitle: '$error',
            action: FilledButton(
              onPressed: () => ref.invalidate(feedProvider),
              child: const Text('Reintentar'),
            ),
          ),
          data: (posts) => ListView.builder(
            padding: const EdgeInsets.only(bottom: 96),
            itemCount: posts.isEmpty ? 2 : posts.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) return const StoriesBar();
              if (posts.isEmpty) return const _Welcome();
              final post = posts[i - 1];
              return PostCard(
                key: ValueKey(post.id),
                post: post,
                onOpen: () => Nav.post(context, post.id),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Fila de historias: "Tu historia" + las de las personas que sigues.
class StoriesBar extends ConsumerWidget {
  const StoriesBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = ref.watch(storiesProvider).valueOrNull ?? const <StoryGroup>[];
    final me = ref.watch(profileProvider).valueOrNull;
    final mine = groups.where((g) => g.me).firstOrNull;
    final others = groups.where((g) => !g.me).toList();

    void open(StoryGroup g) {
      final all = [if (mine != null) mine, ...others];
      Navigator.of(context).push(PageRouteBuilder<void>(
        opaque: false,
        pageBuilder: (_, __, ___) => StoryViewer(groups: all, initial: all.indexOf(g)),
        transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
      )).then((_) => ref.invalidate(storiesProvider)); // anillos grises para las ya vistas
    }

    return Container(
      height: 112,
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Ups.line, width: 0.8))),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        children: [
          _StoryBubble(
            label: 'Tu historia',
            url: me?.avatarUrl,
            name: me?.displayName ?? me?.username,
            state: mine == null ? _Ring.none : (mine.allSeen ? _Ring.seen : _Ring.unseen),
            plus: true,
            onTap: () => mine != null ? open(mine) : Nav.create(context, story: true),
            onPlus: () => Nav.create(context, story: true),
          ),
          for (final g in others)
            _StoryBubble(
              label: g.user.handle,
              url: g.user.avatarUrl,
              name: g.user.label,
              state: g.allSeen ? _Ring.seen : _Ring.unseen,
              onTap: () => open(g),
            ),
        ],
      ),
    );
  }
}

enum _Ring { none, seen, unseen }

class _StoryBubble extends StatelessWidget {
  const _StoryBubble({
    required this.label,
    required this.state,
    required this.onTap,
    this.url,
    this.name,
    this.plus = false,
    this.onPlus,
  });

  final String label;
  final String? url;
  final String? name;
  final _Ring state;
  final bool plus;
  final VoidCallback onTap;
  final VoidCallback? onPlus;

  @override
  Widget build(BuildContext context) {
    final decoration = switch (state) {
      _Ring.unseen => const BoxDecoration(shape: BoxShape.circle, gradient: Ups.ring),
      _Ring.seen => BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Ups.line, width: 2)),
      _Ring.none => const BoxDecoration(shape: BoxShape.circle),
    };
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 82,
        child: Column(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  padding: const EdgeInsets.all(2.6),
                  decoration: decoration,
                  child: Container(
                    padding: const EdgeInsets.all(2.4),
                    decoration: const BoxDecoration(shape: BoxShape.circle, color: Ups.white),
                    child: UpsAvatar(url: url, name: name, radius: 30, ring: false),
                  ),
                ),
                if (plus)
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: GestureDetector(
                      onTap: onPlus,
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: Ups.navy,
                          shape: BoxShape.circle,
                          border: Border.all(color: Ups.white, width: 2.5),
                        ),
                        child: const Icon(Icons.add, color: Ups.gold, size: 15),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 5),
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: state == _Ring.seen ? Ups.grey : Colors.black87)),
          ],
        ),
      ),
    );
  }
}

/// Inicio vacío: sugerencias de personas para seguir.
class _Welcome extends ConsumerWidget {
  const _Welcome();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final suggestions = ref.watch(userSearchProvider('')).valueOrNull ?? const <UserSummary>[];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 28, 16, 0),
      child: Column(
        children: [
          const Icon(Icons.people_outline, size: 60, color: Ups.navy),
          const SizedBox(height: 10),
          const Text('Bienvenido a UPSGlam',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Ups.navy)),
          const SizedBox(height: 4),
          const Text('Sigue a personas para ver sus fotos e historias aquí.',
              textAlign: TextAlign.center, style: TextStyle(color: Ups.grey)),
          const SizedBox(height: 18),
          if (suggestions.isNotEmpty)
            SizedBox(
              height: 210,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: suggestions.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (_, i) {
                  final u = suggestions[i];
                  return Container(
                    width: 150,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      border: Border.all(color: Ups.line),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      children: [
                        GestureDetector(
                          onTap: () => Nav.user(context, u.id),
                          child: UpsAvatar(url: u.avatarUrl, name: u.label, radius: 36, ring: false),
                        ),
                        const SizedBox(height: 8),
                        Text(u.handle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text(u.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Ups.grey, fontSize: 12)),
                        const Spacer(),
                        SizedBox(
                          width: double.infinity,
                          child: FollowButton(userId: u.id, following: u.followedByMe, compact: true),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: () => ref.read(tabProvider.notifier).state = 3,
            icon: const Icon(Icons.search),
            label: const Text('Explorar publicaciones'),
          ),
        ],
      ),
    );
  }
}
