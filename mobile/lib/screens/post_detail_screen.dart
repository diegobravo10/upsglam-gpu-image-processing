import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api_client.dart';
import '../core/state.dart';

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

  Future<void> _toggleLike(String postId, bool liked) async {
    try {
      final api = ref.read(apiProvider);
      if (liked) {
        await api.unlike(postId);
      } else {
        await api.like(postId);
      }
      ref.invalidate(postProvider(postId));
      ref.invalidate(feedProvider);
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _sendComment() async {
    final body = _comment.text.trim();
    if (body.isEmpty) return;
    setState(() => _sending = true);
    try {
      await ref.read(apiProvider).addComment(widget.postId, body);
      _comment.clear();
      ref.invalidate(commentsProvider(widget.postId));
      ref.invalidate(postProvider(widget.postId));
      ref.invalidate(feedProvider);
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final postAsync = ref.watch(postProvider(widget.postId));
    final commentsAsync = ref.watch(commentsProvider(widget.postId));
    final myId = ref.watch(authProvider)?.user.id;

    return Scaffold(
      appBar: AppBar(title: const Text('Publicación')),
      body: postAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('Error: $error')),
        data: (post) => Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  ListTile(
                    title: Text(post.author?.label ?? 'Usuario'),
                    subtitle: Text(post.createdAt?.toString().substring(0, 16) ?? ''),
                    trailing: post.userId == myId
                        ? IconButton(
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () async {
                              final confirmed = await showDialog<bool>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  title: const Text('Eliminar publicación'),
                                  content: const Text('¿Estás seguro?'),
                                  actions: [
                                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
                                    FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Eliminar')),
                                  ],
                                ),
                              );
                              if (confirmed != true) return;
                              try {
                                await ref.read(apiProvider).deletePost(post.id);
                                ref.invalidate(feedProvider);
                                ref.invalidate(historyProvider);
                                if (context.mounted) Navigator.of(context).pop();
                              } on ApiException catch (e) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
                                }
                              }
                            },
                          )
                        : null,
                  ),
                  Image.network(post.imageUrl, fit: BoxFit.cover),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            IconButton(
                              icon: Icon(post.likedByMe ? Icons.favorite : Icons.favorite_border),
                              color: post.likedByMe ? Colors.red : null,
                              onPressed: () => _toggleLike(post.id, post.likedByMe),
                            ),
                            Text('${post.likeCount}'),
                            const SizedBox(width: 16),
                            const Icon(Icons.comment_outlined),
                            const SizedBox(width: 4),
                            Text('${post.commentCount}'),
                          ],
                        ),
                        if (post.caption != null && post.caption!.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(post.caption!),
                          ),
                      ],
                    ),
                  ),
                  const Divider(),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text('Comentarios', style: Theme.of(context).textTheme.titleMedium),
                  ),
                  commentsAsync.when(
                    loading: () => const Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                    error: (error, _) => Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text('Error al cargar comentarios: $error'),
                    ),
                    data: (comments) => comments.isEmpty
                        ? const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text('Sin comentarios todavía'),
                          )
                        : Column(
                            children: [
                              for (final c in comments)
                                ListTile(
                                  title: Text(c.author?.label ?? 'Usuario'),
                                  subtitle: Text(c.body),
                                  trailing: c.userId == myId
                                      ? IconButton(
                                          icon: const Icon(Icons.delete_outline, size: 18),
                                          onPressed: () async {
                                            try {
                                              await ref.read(apiProvider).deleteComment(c.id);
                                              ref.invalidate(commentsProvider(widget.postId));
                                              ref.invalidate(postProvider(widget.postId));
                                              ref.invalidate(feedProvider);
                                            } on ApiException catch (e) {
                                              if (context.mounted) {
                                                ScaffoldMessenger.of(context).showSnackBar(
                                                  SnackBar(content: Text(e.message)),
                                                );
                                              }
                                            }
                                          },
                                        )
                                      : null,
                                ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _comment,
                        decoration: const InputDecoration(
                          labelText: 'Escribe un comentario',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed: _sending ? null : _sendComment,
                      icon: _sending
                          ? const SizedBox(
                              height: 18,
                              width: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.send),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
