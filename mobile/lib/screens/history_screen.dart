import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api_client.dart';
import '../core/models.dart';
import '../core/state.dart';

class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({required this.onOpenPost, super.key});

  final void Function(String id) onOpenPost;

  Future<void> _details(BuildContext context, WidgetRef ref, Processing item) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(item.filterName ?? item.filter),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Estado: ${item.status}'),
              Text('Solicitud: ${item.requestId}'),
              if (item.metrics?.gpuTimeMs != null)
                Text('Tiempo GPU: ${item.metrics!.gpuTimeMs!.toStringAsFixed(2)} ms'),
              if (item.metrics?.kernelLaunches != null)
                Text('Kernels: ${item.metrics!.kernelLaunches}'),
              if (item.resultUrl != null) ...[
                const SizedBox(height: 12),
                SizedBox(
                  height: 220,
                  child: CachedNetworkImage(
                    imageUrl: item.resultUrl!,
                    placeholder: (_, __) => const Center(child: CircularProgressIndicator()),
                    errorWidget: (_, __, ___) => const Icon(Icons.broken_image),
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cerrar'),
          ),
          if (item.isFinished)
            FilledButton(
              onPressed: () async {
                final navigator = Navigator.of(dialogContext);
                try {
                  final post = await ref.read(apiProvider).createPost(
                        processingId: item.id,
                      );
                  ref.invalidate(feedProvider);
                  navigator.pop();
                  if (context.mounted) {
                    onOpenPost(post.id);
                  }
                } on ApiException catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(e.message)),
                    );
                  }
                }
              },
              child: const Text('Publicar'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(historyProvider);

    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(historyProvider),
      child: history.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('No se pudo cargar el historial: $error', textAlign: TextAlign.center),
              FilledButton(
                onPressed: () => ref.invalidate(historyProvider),
                child: const Text('Reintentar'),
              ),
            ],
          ),
        ),
        data: (items) {
          if (items.isEmpty) {
            return const Center(child: Text('Todavía no has procesado imágenes'));
          }
          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: items.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final item = items[i];
              final color = switch (item.status) {
                'DONE' => Colors.green,
                'FAILED' => Colors.red,
                'REJECTED' => Colors.orange,
                _ => Colors.blue,
              };
              return ListTile(
                leading: CircleAvatar(backgroundColor: color, child: const Icon(Icons.image, color: Colors.white)),
                title: Text(item.filterName ?? item.filter),
                subtitle: Text(
                  '${item.status} · ${item.createdAt?.toString().substring(0, 16) ?? ''}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _details(context, ref, item),
              );
            },
          );
        },
      ),
    );
  }
}
