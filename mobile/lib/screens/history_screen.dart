import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api_client.dart';
import '../core/models.dart';
import '../core/state.dart';
import '../theme/ups_theme.dart';
import '../widgets/common.dart';
import '../widgets/gpu_trace.dart';
import '../widgets/nav.dart';

/// "Actividad GPU": historial de procesamientos con estado, métricas y comparación.
class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  Future<void> _details(BuildContext context, WidgetRef ref, Processing item) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Ups.white,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.85,
        maxChildSize: 0.95,
        builder: (_, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(item.filterName ?? item.filter,
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w800, color: Ups.navy)),
                  ),
                  _Status(item.status),
                ],
              ),
            ),
            if (item.resultUrl != null)
              BeforeAfter(
                after: item.resultUrl!,
                beforeUrl: item.originalUrl,
                aspect: item.gpu?.aspect,
              ),
            if (item.isFailed)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(item.errorMessage, style: const TextStyle(color: Colors.red)),
              ),
            if (item.gpu?.hasMetrics == true)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: GpuTracePanel(gpu: item.gpu!),
              )
            else if (item.isFailed)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'Sin métricas GPU: la solicitud falló antes de lanzar kernels (no se inventan valores).',
                  style: TextStyle(color: Ups.grey, fontSize: 12.5),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text('Solicitud ${item.requestId} · ${timeAgo(item.createdAt)}',
                  style: const TextStyle(color: Ups.grey, fontSize: 11.5)),
            ),
            if (item.isFinished)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: FilledButton.icon(
                  icon: const Icon(Icons.send),
                  label: const Text('Publicar en el feed'),
                  onPressed: () async {
                    final navigator = Navigator.of(ctx);
                    try {
                      final post = await ref.read(apiProvider).createPost(processingId: item.id);
                      ref.invalidate(feedProvider);
                      ref.invalidate(myPostsProvider);
                      ref.invalidate(userPostsProvider);
                      navigator.pop();
                      if (context.mounted) Nav.post(context, post.id);
                    } on ApiException catch (e) {
                      if (ctx.mounted) toast(ctx, e.message);
                    }
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(historyProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Mis procesamientos')),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(historyProvider),
        child: history.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => EmptyState(
            icon: Icons.cloud_off,
            title: 'No se pudo cargar la actividad',
            subtitle: '$error',
            action: FilledButton(
              onPressed: () => ref.invalidate(historyProvider),
              child: const Text('Reintentar'),
            ),
          ),
          data: (items) {
            if (items.isEmpty) {
              return const EmptyState(
                icon: Icons.bolt,
                title: 'Sin actividad todavía',
                subtitle: 'Aquí verás cada imagen que procese la GPU, con su estado y métricas.',
              );
            }
            final done = items.where((i) => i.isFinished && i.gpu?.gpuTimeMs != null).toList();
            final avg = done.isEmpty
                ? null
                : done.map((e) => e.gpu!.gpuTimeMs!).reduce((a, b) => a + b) / done.length;
            final threads = done.fold<int>(0, (a, e) => a + (e.gpu?.totalThreads ?? 0));
            return ListView.separated(
              padding: const EdgeInsets.only(bottom: 96),
              itemCount: items.length + 1,
              separatorBuilder: (_, i) => i == 0 ? const SizedBox.shrink() : const Divider(indent: 84),
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Container(
                    margin: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(colors: [Ups.navy, Ups.lightBlue]),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _Big('${items.length}', 'solicitudes'),
                        _Big('${done.length}', 'completadas'),
                        _Big(avg == null ? '-' : '${avg.toStringAsFixed(1)} ms', 'GPU promedio'),
                        _Big(compactNumber(threads), 'hilos'),
                      ],
                    ),
                  );
                }
                final item = items[i - 1];
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      width: 56,
                      height: 56,
                      child: item.resultUrl != null
                          ? CachedNetworkImage(
                  imageUrl: item.resultUrl!,
                  cacheKey: stableImageKey(item.resultUrl!),
                  useOldImageOnUrlChange: true,
                  fadeInDuration: const Duration(milliseconds: 120), fit: BoxFit.cover)
                          : ColoredBox(
                              color: Ups.surface,
                              child: Icon(filterIcon(item.filter), color: Ups.navy),
                            ),
                    ),
                  ),
                  title: Text(item.filterName ?? item.filter,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                    [
                      if (item.gpu?.gpuTimeMs != null) '⚡ ${item.gpu!.gpuTimeMs!.toStringAsFixed(2)} ms',
                      timeAgo(item.createdAt),
                    ].join(' · '),
                  ),
                  trailing: _Status(item.status),
                  onTap: () => _details(context, ref, item),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _Big extends StatelessWidget {
  const _Big(this.value, this.label);
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Text(value,
              style: const TextStyle(color: Ups.gold, fontWeight: FontWeight.w900, fontSize: 17)),
          Text(label, style: const TextStyle(color: Ups.white, fontSize: 11)),
        ],
      );
}

class _Status extends StatelessWidget {
  const _Status(this.status);
  final String status;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, text) = switch (status) {
      'DONE' => (Ups.gold, Ups.navy, 'LISTO'),
      'FAILED' => (const Color(0xFFFFE4E1), const Color(0xFFA8071A), 'FALLÓ'),
      'REJECTED' => (const Color(0xFFFFF4D6), const Color(0xFF8A5A00), 'RECHAZADO'),
      'PROCESSING' => (Ups.lightBlue, Ups.white, 'EN GPU'),
      _ => (Ups.line, Ups.navy, 'EN COLA'),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Text(text,
          style: TextStyle(color: fg, fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: .5)),
    );
  }
}
