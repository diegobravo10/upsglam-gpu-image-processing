import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api_client.dart';
import '../core/models.dart';
import '../core/state.dart';
import '../theme/ups_theme.dart';
import 'common.dart';
import 'mission_widgets.dart';
import 'nav.dart';
import 'share_sheet.dart';

/// Publicación estilo Instagram con doble toque para "me gusta" y etiqueta de misión.
class PostCard extends ConsumerStatefulWidget {
  const PostCard({required this.post, this.onOpen, this.onDeleted, super.key});

  final Post post;
  final VoidCallback? onOpen;
  final VoidCallback? onDeleted;

  @override
  ConsumerState<PostCard> createState() => _PostCardState();
}

class _PostCardState extends ConsumerState<PostCard> with SingleTickerProviderStateMixin {
  late Post _post = widget.post;
  bool _busy = false;
  late final AnimationController _heart = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  @override
  void didUpdateWidget(covariant PostCard old) {
    super.didUpdateWidget(old);
    // Solo se adopta el post cuando llegan datos NUEVOS del servidor. Mientras el feed se
    // recarga, la lista se redibuja con el objeto anterior (idéntico) y no debe pisar el
    // estado optimista del like (antes se veía 1 → 0 → 1).
    if (!_busy && !identical(old.post, widget.post)) _post = widget.post;
  }

  @override
  void dispose() {
    _heart.dispose();
    super.dispose();
  }

  Future<void> _toggleLike({bool onlyLike = false}) async {
    if (_busy) return;
    final liked = _post.likedByMe;
    if (onlyLike && liked) return;
    setState(() {
      _busy = true;
      _post = _post.copyWith(likedByMe: !liked, likeCount: _post.likeCount + (liked ? -1 : 1));
    });
    try {
      final api = ref.read(apiProvider);
      liked ? await api.unlike(_post.id) : await api.like(_post.id);
      ref.invalidate(feedProvider);
      ref.invalidate(postProvider(_post.id));
      ref.invalidate(myPostsProvider);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _post = _post.copyWith(
            likedByMe: liked, likeCount: _post.likeCount + (liked ? 1 : -1)));
        toast(context, e.message);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleSave() async {
    final saved = _post.savedByMe;
    setState(() => _post = _post.copyWith(savedByMe: !saved));
    try {
      final api = ref.read(apiProvider);
      saved ? await api.unsave(_post.id) : await api.save(_post.id);
      ref.invalidate(savedProvider);
      if (mounted && !saved) toast(context, 'Guardado en tu colección');
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _post = _post.copyWith(savedByMe: saved));
        toast(context, e.message);
      }
    }
  }

  void _doubleTap() {
    _heart.forward(from: 0);
    _toggleLike(onlyLike: true);
  }

  Future<void> _menu() async {
    final myId = ref.read(authProvider)?.user.id;
    final mine = _post.userId == myId;
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: Ups.white,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.send_outlined, color: Ups.navy),
              title: const Text('Enviar a...'),
              onTap: () => Navigator.pop(ctx, 'share'),
            ),
            if (mine)
              ListTile(
                leading: const Icon(Icons.delete_outline, color: Colors.red),
                title: const Text('Eliminar publicación', style: TextStyle(color: Colors.red)),
                onTap: () => Navigator.pop(ctx, 'delete'),
              ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'share') showShareSheet(context, _post);
    if (action == 'delete') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('¿Eliminar publicación?'),
          content: const Text('Se quitará del feed para todos.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Eliminar', style: TextStyle(color: Colors.red))),
          ],
        ),
      );
      if (ok != true) return;
      try {
        await ref.read(apiProvider).deletePost(_post.id);
        ref.invalidate(feedProvider);
        ref.invalidate(myPostsProvider);
        widget.onDeleted?.call();
      } on ApiException catch (e) {
        if (mounted) toast(context, e.message);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final post = _post;
    final author = post.author;
    final gpu = post.gpu;
    final aspect = (gpu?.aspect ?? 1).clamp(0.8, 1.91);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ---- encabezado
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
          child: Row(
            children: [
              GestureDetector(
                onTap: () => Nav.user(context, post.userId),
                child: UpsAvatar(url: author?.avatarUrl, name: author?.label, radius: 16),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GestureDetector(
                      onTap: () => Nav.user(context, post.userId),
                      child: Text(author?.handle ?? 'usuario',
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                    ),
                    if (gpu?.filterName != null)
                      Row(
                        children: [
                          Icon(filterIcon(gpu!.filter ?? ''), size: 12, color: Ups.goldDark),
                          const SizedBox(width: 3),
                          Text(gpu.filterName!,
                              style: const TextStyle(fontSize: 12, color: Ups.grey)),
                        ],
                      ),
                  ],
                ),
              ),
              if (!post.followingAuthor && post.userId != ref.watch(myIdProvider))
                Padding(
                  padding: const EdgeInsets.only(right: 2),
                  child: FollowButton(userId: post.userId, following: false, compact: true),
                ),
              IconButton(icon: const Icon(Icons.more_horiz), onPressed: _menu),
            ],
          ),
        ),
        // ---- imagen con doble toque
        GestureDetector(
          onDoubleTap: _doubleTap,
          onTap: widget.onOpen,
          child: AspectRatio(
            aspectRatio: aspect,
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
                  errorWidget: (_, __, ___) => const ColoredBox(
                    color: Ups.surface,
                    child: Icon(Icons.broken_image_outlined, color: Ups.grey, size: 40),
                  ),
                ),
                Center(
                  child: AnimatedBuilder(
                    animation: _heart,
                    builder: (_, __) {
                      final t = _heart.value;
                      if (t == 0 || t == 1) return const SizedBox.shrink();
                      final scale = t < 0.3 ? t / 0.3 * 1.2 : (t < 0.45 ? 1.2 - (t - 0.3) : 1.05);
                      final opacity = t < 0.75 ? 1.0 : (1 - (t - 0.75) / 0.25);
                      return Opacity(
                        opacity: opacity.clamp(0, 1),
                        child: Transform.scale(
                          scale: scale,
                          child: const Icon(Icons.favorite, color: Ups.gold, size: 110,
                              shadows: [Shadow(color: Colors.black38, blurRadius: 18)]),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        // ---- acciones
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              IconButton(
                icon: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                  child: Icon(
                    post.likedByMe ? Icons.favorite : Icons.favorite_border,
                    key: ValueKey(post.likedByMe),
                    color: post.likedByMe ? Ups.goldDark : Ups.navy,
                    size: 28,
                  ),
                ),
                onPressed: _toggleLike,
              ),
              IconButton(
                icon: const Icon(Icons.chat_bubble_outline, color: Ups.navy, size: 25),
                onPressed: widget.onOpen,
              ),
              IconButton(
                tooltip: 'Enviar',
                icon: const Icon(Icons.send_outlined, color: Ups.navy, size: 25),
                onPressed: () => showShareSheet(context, post),
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Guardar',
                icon: Icon(post.savedByMe ? Icons.bookmark : Icons.bookmark_border,
                    color: Ups.navy, size: 27),
                onPressed: _toggleSave,
              ),
            ],
          ),
        ),
        // ---- textos
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (post.mission != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: Ups.gold.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Ups.gold.withValues(alpha: 0.7)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(missionIcon(post.mission!.icon), size: 14, color: Ups.navy),
                        const SizedBox(width: 5),
                        Text('Misión: ${post.mission!.title}',
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Ups.navy)),
                      ],
                    ),
                  ),
                ),
              Text(
                post.likeCount == 1 ? '1 Me gusta' : '${post.likeCount} Me gusta',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              if (post.caption != null && post.caption!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: RichText(
                    text: TextSpan(
                      style: const TextStyle(color: Colors.black87, fontSize: 14, height: 1.3),
                      children: [
                        TextSpan(
                            text: '${author?.handle ?? 'usuario'} ',
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        TextSpan(text: post.caption),
                      ],
                    ),
                  ),
                ),
              if (post.commentCount > 0)
                GestureDetector(
                  onTap: widget.onOpen,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      post.commentCount == 1
                          ? 'Ver 1 comentario'
                          : 'Ver los ${post.commentCount} comentarios',
                      style: const TextStyle(color: Ups.grey),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 14),
                child: Text(timeAgo(post.createdAt),
                    style: const TextStyle(color: Ups.grey, fontSize: 12)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
