import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models.dart';
import '../core/state.dart';
import '../theme/ups_theme.dart';
import '../widgets/common.dart';
import '../widgets/nav.dart';

/// Buscar personas + cuadrícula de Explorar.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  String _q = '';
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => setState(() => _q = v.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final searching = _focus.hasFocus || _q.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 12,
        title: TextField(
          controller: _controller,
          focusNode: _focus,
          onChanged: _changed,
          onTap: () => setState(() {}),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Buscar personas',
            prefixIcon: const Icon(Icons.search),
            isDense: true,
            suffixIcon: searching
                ? IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      _controller.clear();
                      _focus.unfocus();
                      setState(() => _q = '');
                    },
                  )
                : null,
          ),
        ),
      ),
      body: searching ? _Results(query: _q) : const _ExploreGrid(),
    );
  }
}

class _Results extends ConsumerWidget {
  const _Results({required this.query});
  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final results = ref.watch(userSearchProvider(query));
    return results.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('$e')),
      data: (users) => users.isEmpty
          ? const Center(child: Text('Sin resultados', style: TextStyle(color: Ups.grey)))
          : ListView(
              padding: const EdgeInsets.only(bottom: 96),
              children: [
                if (query.isEmpty)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Text('Sugerencias para ti', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                for (final u in users)
                  ListTile(
                    onTap: () => Nav.user(context, u.id),
                    leading: UpsAvatar(url: u.avatarUrl, name: u.label, radius: 24, ring: false),
                    title: Text(u.handle, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(u.followedByMe ? '${u.label} · Siguiendo' : u.label),
                    trailing: FollowButton(userId: u.id, following: u.followedByMe, compact: true),
                  ),
              ],
            ),
    );
  }
}

class _ExploreGrid extends ConsumerWidget {
  const _ExploreGrid();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final explore = ref.watch(exploreProvider);
    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(exploreProvider),
      child: explore.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => EmptyState(icon: Icons.cloud_off, title: 'No se pudo cargar', subtitle: '$e'),
        data: (posts) => posts.isEmpty
            ? const EmptyState(
                icon: Icons.explore_outlined,
                title: 'Nada que explorar aún',
                subtitle: 'Las publicaciones de otras personas aparecerán aquí.',
              )
            : GridView.builder(
                padding: const EdgeInsets.only(bottom: 96),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 2,
                  crossAxisSpacing: 2,
                ),
                itemCount: posts.length,
                itemBuilder: (_, i) => PostTile(post: posts[i]),
              ),
      ),
    );
  }
}

/// Miniatura cuadrada de una publicación (explorar, perfil, guardados).
class PostTile extends StatelessWidget {
  const PostTile({required this.post, super.key});
  final Post post;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => Nav.post(context, post.id),
      child: Stack(
        fit: StackFit.expand,
        children: [
          CachedNetworkImage(
                  imageUrl: post.imageUrl,
                  cacheKey: stableImageKey(post.imageUrl),
                  useOldImageOnUrlChange: true,
                  fadeInDuration: const Duration(milliseconds: 120),
            fit: BoxFit.cover,
            placeholder: (_, __) => const ColoredBox(color: Ups.surface),
            errorWidget: (_, __, ___) => const ColoredBox(color: Ups.surface),
          ),
          if (post.mission != null)
            const Positioned(
              right: 5,
              top: 5,
              child: Icon(Icons.flag, color: Ups.gold, size: 18,
                  shadows: [Shadow(color: Colors.black54, blurRadius: 6)]),
            ),
        ],
      ),
    );
  }
}
