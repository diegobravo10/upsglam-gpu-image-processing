import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api_client.dart';
import '../core/models.dart';
import '../core/state.dart';
import '../theme/ups_theme.dart';
import '../widgets/common.dart';
import '../widgets/mission_widgets.dart';
import '../widgets/nav.dart';
import 'connections_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'story_viewer.dart';

/// Perfil estilo Instagram (propio o de otra persona).
class UserProfileScreen extends ConsumerStatefulWidget {
  const UserProfileScreen({required this.userId, this.asTab = false, super.key});

  final String userId;
  final bool asTab;

  @override
  ConsumerState<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends ConsumerState<UserProfileScreen> {
  int _tab = 0; // 0 publicaciones · 1 guardados

  void _refresh() {
    ref.invalidate(userProfileProvider(widget.userId));
    ref.invalidate(userPostsProvider(widget.userId));
    ref.invalidate(savedProvider);
    ref.invalidate(storiesProvider);
    ref.invalidate(historyProvider);
  }

  Future<void> _edit(UserProfile p) async {
    final displayName = TextEditingController(text: p.displayName ?? '');
    final bio = TextEditingController(text: p.bio ?? '');
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Ups.white,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Editar perfil',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Ups.navy)),
            const SizedBox(height: 14),
            TextField(controller: displayName, decoration: const InputDecoration(labelText: 'Nombre')),
            const SizedBox(height: 12),
            TextField(
              controller: bio,
              maxLines: 3,
              maxLength: 160,
              decoration: const InputDecoration(labelText: 'Presentación'),
            ),
            const SizedBox(height: 8),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Guardar')),
          ],
        ),
      ),
    );
    if (saved != true) return;
    try {
      await ref.read(apiProvider).updateMe({'displayName': displayName.text.trim(), 'bio': bio.text.trim()});
      ref.invalidate(profileProvider);
      ref.invalidate(feedProvider);
      _refresh();
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profileAsync = ref.watch(userProfileProvider(widget.userId));
    final posts = ref.watch(userPostsProvider(widget.userId));
    final groups = ref.watch(storiesProvider).valueOrNull ?? const <StoryGroup>[];
    final storyGroup = groups.where((g) => g.user.id == widget.userId).firstOrNull;
    final p = profileAsync.valueOrNull;
    final me = p?.me ?? false;


    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.asTab,
        title: Text(p?.handle ?? '', style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          if (me) ...[
            IconButton(
              tooltip: 'Crear',
              icon: const Icon(Icons.add_box_outlined),
              onPressed: () => Nav.create(context),
            ),
            IconButton(
              tooltip: 'Ajustes',
              icon: const Icon(Icons.menu),
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen())),
            ),
          ],
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => _refresh(),
        child: profileAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => EmptyState(
            icon: Icons.person_off_outlined,
            title: 'No se pudo cargar el perfil',
            subtitle: '$e',
            action: FilledButton(onPressed: _refresh, child: const Text('Reintentar')),
          ),
          data: (p) {
            final grid = _tab == 0 ? posts : ref.watch(savedProvider);
            return CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            GestureDetector(
                              onTap: storyGroup == null
                                  ? null
                                  : () => Navigator.of(context)
                                      .push(PageRouteBuilder<void>(
                                        opaque: false,
                                        pageBuilder: (_, __, ___) => StoryViewer(groups: [storyGroup]),
                                      ))
                                      .then((_) => ref.invalidate(storiesProvider)),
                              child: Container(
                                padding: const EdgeInsets.all(3),
                                decoration: storyGroup == null
                                    ? null
                                    : BoxDecoration(
                                        shape: BoxShape.circle,
                                        gradient: storyGroup.allSeen ? null : Ups.ring,
                                        border: storyGroup.allSeen
                                            ? Border.all(color: Ups.line, width: 2)
                                            : null,
                                      ),
                                child: Container(
                                  padding: const EdgeInsets.all(2.5),
                                  decoration: const BoxDecoration(shape: BoxShape.circle, color: Ups.white),
                                  child: UpsAvatar(url: p.avatarUrl, name: p.label, radius: 40, ring: false),
                                ),
                              ),
                            ),
                            const SizedBox(width: 18),
                            Expanded(
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceAround,
                                children: [
                                  _Count('${p.posts}', 'publicaciones'),
                                  _Count('${p.followers}', 'seguidores', onTap: () => _connections(p, true)),
                                  _Count('${p.following}', 'seguidos', onTap: () => _connections(p, false)),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(p.label, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                        if (p.bio != null && p.bio!.isNotEmpty)
                          Padding(padding: const EdgeInsets.only(top: 2), child: Text(p.bio!)),
                        if (p.level != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: GestureDetector(
                              onTap: me ? () => ref.read(tabProvider.notifier).state = 3 : null,
                              child: LevelChip(level: p.level!),
                            ),
                          ),
                        if (!me && p.followsMe)
                          const Padding(
                            padding: EdgeInsets.only(top: 4),
                            child: Text('Te sigue', style: TextStyle(color: Ups.grey, fontSize: 12.5)),
                          ),
                        const SizedBox(height: 12),
                        Row(
                          children: me
                              ? [
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: () => _edit(p),
                                      style: OutlinedButton.styleFrom(
                                          backgroundColor: Ups.surface, minimumSize: const Size.fromHeight(36)),
                                      child: const Text('Editar perfil'),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: () => Nav.create(context, story: true),
                                      style: OutlinedButton.styleFrom(
                                          backgroundColor: Ups.surface, minimumSize: const Size.fromHeight(36)),
                                      child: const Text('Nueva historia'),
                                    ),
                                  ),
                                ]
                              : [
                                  Expanded(child: FollowButton(userId: p.id, following: p.followedByMe)),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: () => Nav.chatWith(context, ref, p.id),
                                      style: OutlinedButton.styleFrom(
                                          backgroundColor: Ups.surface, minimumSize: const Size.fromHeight(36)),
                                      child: const Text('Mensaje'),
                                    ),
                                  ),
                                ],
                        ),
                        const SizedBox(height: 12),
                      ],
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Row(
                    children: [
                      _TabIcon(icon: Icons.grid_on, selected: _tab == 0, onTap: () => setState(() => _tab = 0)),
                      if (me)
                        _TabIcon(
                            icon: Icons.bookmark_border, selected: _tab == 1, onTap: () => setState(() => _tab = 1)),
                    ],
                  ),
                ),
                ...grid.when(
                  loading: () => [
                    const SliverToBoxAdapter(
                      child: Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
                    ),
                  ],
                  error: (e, _) => [SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.all(24), child: Text('$e')))],
                  data: (list) => list.isEmpty
                      ? [
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.all(40),
                              child: Column(
                                children: [
                                  Icon(_tab == 0 ? Icons.photo_camera_outlined : Icons.bookmark_border,
                                      size: 48, color: Ups.navy),
                                  const SizedBox(height: 8),
                                  Text(
                                    _tab == 1
                                        ? 'Guarda publicaciones para verlas aquí'
                                        : (me ? 'Comparte tu primera foto' : 'Aún no hay publicaciones'),
                                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: Ups.navy),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ]
                      : [
                          SliverGrid(
                            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              mainAxisSpacing: 2,
                              crossAxisSpacing: 2,
                            ),
                            delegate: SliverChildBuilderDelegate(
                              (_, i) => PostTile(post: list[i]),
                              childCount: list.length,
                            ),
                          ),
                        ],
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 96)),
              ],
            );
          },
        ),
      ),
    );
  }

  void _connections(UserProfile p, bool followers) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ConnectionsScreen(userId: p.id, username: p.handle, followers: followers),
    ));
  }
}

class _Count extends StatelessWidget {
  const _Count(this.value, this.label, {this.onTap});
  final String value;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Column(
          children: [
            Text(value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            Text(label, style: const TextStyle(fontSize: 12.5)),
          ],
        ),
      );
}

class _TabIcon extends StatelessWidget {
  const _TabIcon({required this.icon, required this.selected, required this.onTap});
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
        child: InkWell(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              border: Border(
                top: const BorderSide(color: Ups.line),
                bottom: BorderSide(color: selected ? Ups.navy : Ups.line, width: selected ? 1.6 : 0.8),
              ),
            ),
            child: Icon(icon, color: selected ? Ups.navy : Ups.grey),
          ),
        ),
      );
}
