import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api_client.dart';
import '../core/state.dart';
import '../theme/ups_theme.dart';
import '../widgets/common.dart';
import '../widgets/post_card.dart';

class PostDetailScreen extends ConsumerStatefulWidget {
  const PostDetailScreen({required this.postId, super.key});

  final String postId;

  @override
  ConsumerState<PostDetailScreen> createState() => _PostDetailScreenState();
}

class _PostDetailScreenState extends ConsumerState<PostDetailScreen> {
  final _comment = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  void _refresh() {
    ref.invalidate(commentsProvider(widget.postId));
    ref.invalidate(postProvider(widget.postId));
    ref.invalidate(feedProvider);
    ref.invalidate(myPostsProvider);
  }

  Future<void> _sendComment() async {
    final body = _comment.text.trim();
    if (body.isEmpty) return;
    setState(() => _sending = true);
    try {
      await ref.read(apiProvider).addComment(widget.postId, body);
      _comment.clear();
      if (mounted) FocusScope.of(context).unfocus();
      _refresh();
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _deleteComment(String id) async {
    try {
      await ref.read(apiProvider).deleteComment(id);
      _refresh();
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final postAsync = ref.watch(postProvider(widget.postId));
    final commentsAsync = ref.watch(commentsProvider(widget.postId));
    final myId = ref.watch(authProvider)?.user.id;
    final me = ref.watch(profileProvider).valueOrNull;

    return Scaffold(
      appBar: AppBar(title: const Text('Publicación')),
      body: postAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => EmptyState(
          icon: Icons.hide_image_outlined,
          title: 'Publicación no disponible',
          subtitle: '$error',
        ),
        data: (post) => Column(
          children: [
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async => _refresh(),
                child: ListView(
                  children: [
                    PostCard(
                      post: post,
                      onDeleted: () => Navigator.of(context).pop(),
                    ),
                    const Divider(),
                    commentsAsync.when(
                      loading: () => const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                      error: (error, _) => Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text('Error al cargar comentarios: $error'),
                      ),
                      data: (comments) => comments.isEmpty
                          ? const Padding(
                              padding: EdgeInsets.all(28),
                              child: Column(
                                children: [
                                  Text('Aún no hay comentarios',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w800, fontSize: 16, color: Ups.navy)),
                                  SizedBox(height: 4),
                                  Text('Inicia la conversación.', style: TextStyle(color: Ups.grey)),
                                ],
                              ),
                            )
                          : Column(
                              children: [
                                for (final c in comments)
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(14, 10, 4, 4),
                                    child: Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        UpsAvatar(
                                            url: c.author?.avatarUrl,
                                            name: c.author?.label,
                                            radius: 16,
                                            ring: false),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              RichText(
                                                text: TextSpan(
                                                  style: const TextStyle(
                                                      color: Colors.black87, fontSize: 14, height: 1.3),
                                                  children: [
                                                    TextSpan(
                                                        text: '${c.author?.handle ?? 'usuario'}  ',
                                                        style: const TextStyle(fontWeight: FontWeight.w700)),
                                                    TextSpan(text: c.body),
                                                  ],
                                                ),
                                              ),
                                              const SizedBox(height: 3),
                                              Text(timeAgo(c.createdAt),
                                                  style: const TextStyle(color: Ups.grey, fontSize: 12)),
                                            ],
                                          ),
                                        ),
                                        if (c.userId == myId)
                                          IconButton(
                                            icon: const Icon(Icons.delete_outline, size: 18, color: Ups.grey),
                                            onPressed: () => _deleteComment(c.id),
                                          ),
                                      ],
                                    ),
                                  ),
                                const SizedBox(height: 12),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            ),
            // ---- caja de comentario estilo Instagram
            Container(
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: Ups.line)),
                color: Ups.white,
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                  child: Row(
                    children: [
                      UpsAvatar(
                          url: me?.avatarUrl,
                          name: me?.displayName ?? me?.username,
                          radius: 17,
                          ring: false),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _comment,
                          minLines: 1,
                          maxLines: 4,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _sendComment(),
                          decoration: InputDecoration(
                            hintText: 'Agrega un comentario...',
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            hintStyle: TextStyle(color: Ups.grey.withValues(alpha: 0.9)),
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _sending ? null : _sendComment,
                        child: _sending
                            ? const SizedBox(
                                width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Text('Publicar',
                                style: TextStyle(color: Ups.goldDark, fontWeight: FontWeight.w800)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
