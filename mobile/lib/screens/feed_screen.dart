import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api_client.dart';
import '../core/models.dart';
import '../core/state.dart';

class FeedScreen extends ConsumerWidget {
  const FeedScreen({required this.onOpenPost, super.key});

  final void Function(String id) onOpenPost;

  Future<void> _toggleLike(WidgetRef ref, BuildContext context, Post post) async {
    try {
      final api = ref.read(apiProvider);
      if (post.likedByMe) {
        await api.unlike(post.id);
      } else {
        await api.like(post.id);
      }
      ref.invalidate(feedProvider);
      ref.invalidate(postProvider);
    } on ApiException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const FeedQuery query = (limit: 30, offset: 0);
    final feed = ref.watch(feedProvider(query));

    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(feedProvider),
      child: feed.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cloud_off, size: 48),
                const SizedBox(height: 12),
                Text('No se pudo cargar el feed: $error', textAlign: TextAlign.center),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () => ref.invalidate(feedProvider),
                  child: const Text('Reintentar'),
                ),
              ],
            ),
          ),
        ),
        data: (posts) {
          if (posts.isEmpty) {
            return ListView(
              children: const [
                SizedBox(height: 80),
                Icon(Icons.photo_library_outlined, size: 64, color: Colors.grey),
                SizedBox(height: 12),
                Text('Aún no hay publicaciones', textAlign: TextAlign.center),
              ],
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: posts.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, i) {
              final post = posts[i];
              return Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ListTile(
                      leading: CircleAvatar(
                        backgroundImage: post.author?.avatarUrl != null
                            ? NetworkImage(post.author!.avatarUrl!)
                            : null,
                        child: post.author?.avatarUrl == null
                            ? const Icon(Icons.person)
                            : null,
                      ),
                      title: Text(post.author?.label ?? 'Usuario'),
                      subtitle: Text(post.createdAt?.toString().substring(0, 16) ?? ''),
                      trailing: IconButton(
                        icon: Icon(post.likedByMe ? Icons.favorite : Icons.favorite_border),
                        color: post.likedByMe ? Colors.red : null,
                        onPressed: () => _toggleLike(ref, context, post),
                      ),
                    ),
                    GestureDetector(
                      onTap: () => onOpenPost(post.id),
                      child: CachedNetworkImage(
                        imageUrl: post.imageUrl,
                        height: 260,
                        fit: BoxFit.cover,
                        placeholder: (_, __) => const SizedBox(
                          height: 260,
                          child: Center(child: CircularProgressIndicator()),
                        ),
                        errorWidget: (_, __, ___) => const SizedBox(
                          height: 260,
                          child: Center(child: Icon(Icons.broken_image, size: 48)),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (post.caption != null && post.caption!.isNotEmpty)
                            Text(post.caption!),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Icon(Icons.favorite_border, size: 16, color: Colors.grey[600]),
                              const SizedBox(width: 4),
                              Text('${post.likeCount}'),
                              const SizedBox(width: 16),
                              Icon(Icons.comment_outlined, size: 16, color: Colors.grey[600]),
                              const SizedBox(width: 4),
                              Text('${post.commentCount}'),
                              const Spacer(),
                              TextButton(
                                onPressed: () => onOpenPost(post.id),
                                child: const Text('Ver'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
