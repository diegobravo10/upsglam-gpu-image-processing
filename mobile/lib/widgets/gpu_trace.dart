import 'package:flutter/material.dart';

import '../core/models.dart';
import '../theme/ups_theme.dart';

/// Insignia sobre la foto: "⚡ 5.69 ms GPU".
class GpuBadge extends StatelessWidget {
  const GpuBadge({required this.gpu, this.onTap, super.key});

  final GpuTrace gpu;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Ups.navy.withValues(alpha: 0.82),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Ups.gold.withValues(alpha: 0.9), width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.bolt, color: Ups.gold, size: 16),
            const SizedBox(width: 3),
            Text(
              '${gpu.gpuTimeMs!.toStringAsFixed(2)} ms GPU',
              style: const TextStyle(
                  color: Ups.white, fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

/// Abre la "Huella GPU": el detalle de cómo la GPU procesó la imagen.
Future<void> showGpuTrace(BuildContext context, GpuTrace gpu) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Ups.white,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      maxChildSize: 0.95,
      builder: (_, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        children: [GpuTracePanel(gpu: gpu)],
      ),
    ),
  );
}

/// Panel reutilizable (hoja inferior, resultado de Crear, historial).
class GpuTracePanel extends StatelessWidget {
  const GpuTracePanel({required this.gpu, this.compact = false, super.key});

  final GpuTrace gpu;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final block = gpu.block;
    final grid = gpu.grid;
    final blocks = (grid != null && grid.length >= 2) ? grid[0] * grid[1] : null;
    final threadsPerBlock =
        (block != null && block.length >= 2) ? block[0] * block[1] : null;
    final maxKernel = gpu.launches
        .map((l) => l.timeMs ?? 0)
        .fold<double>(0, (a, b) => b > a ? b : a);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [Ups.navy, Ups.lightBlue]),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.memory, color: Ups.gold),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Huella GPU',
                      style: TextStyle(
                          fontSize: 18, fontWeight: FontWeight.w800, color: Ups.navy)),
                  Text(
                    'Filtro ${gpu.filterName ?? gpu.filter ?? ''} · procesado con CUDA',
                    style: const TextStyle(color: Ups.grey, fontSize: 13),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (!compact && gpu.pixels != null && gpu.totalThreads != null)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Ups.gold.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              'Cada píxel fue procesado por su propio hilo CUDA en paralelo: '
              '${compactNumber(gpu.pixels)} píxeles → ${compactNumber(gpu.totalThreads)} hilos '
              'en ${gpu.kernelLaunches ?? gpu.launches.length} kernels'
              '${blocks != null && threadsPerBlock != null ? ', $blocks bloques de $threadsPerBlock hilos' : ''}.',
              style: const TextStyle(color: Ups.navy, height: 1.35),
            ),
          ),
        const SizedBox(height: 12),
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 1.25,
          children: [
            _Stat('Tiempo kernels', '${gpu.gpuTimeMs?.toStringAsFixed(2) ?? '-'} ms', Icons.bolt),
            _Stat('Hilos', compactNumber(gpu.totalThreads), Icons.grain),
            _Stat('Kernels', '${gpu.kernelLaunches ?? gpu.launches.length}', Icons.layers),
            _Stat('Bloque', block == null ? '-' : '${block[0]}×${block[1]}', Icons.grid_4x4),
            _Stat('Grid', grid == null ? '-' : '${grid[0]}×${grid[1]}', Icons.apps),
            _Stat('Imagen', gpu.width == null ? '-' : '${gpu.width}×${gpu.height}', Icons.photo_size_select_large),
          ],
        ),
        if (gpu.h2dMs != null || gpu.d2hMs != null) ...[
          const SizedBox(height: 10),
          Text(
            'Transferencias: CPU→GPU ${gpu.h2dMs?.toStringAsFixed(2) ?? '-'} ms · '
            'GPU→CPU ${gpu.d2hMs?.toStringAsFixed(2) ?? '-'} ms',
            style: const TextStyle(color: Ups.grey, fontSize: 12.5),
          ),
        ],
        if (gpu.launches.isNotEmpty && !compact) ...[
          const SizedBox(height: 18),
          const Text('Kernels ejecutados',
              style: TextStyle(fontWeight: FontWeight.w800, color: Ups.navy)),
          const SizedBox(height: 8),
          for (final l in gpu.launches)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(l.kernel,
                            style: const TextStyle(
                                fontFamily: 'monospace', fontWeight: FontWeight.w600)),
                      ),
                      Text('${l.timeMs?.toStringAsFixed(3) ?? '-'} ms',
                          style: const TextStyle(color: Ups.grey, fontSize: 12)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: maxKernel > 0 ? (l.timeMs ?? 0) / maxKernel : 0,
                      minHeight: 6,
                      color: Ups.gold,
                      backgroundColor: Ups.line,
                    ),
                  ),
                  if (l.grid != null && l.threads != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        'grid ${l.grid![0]}×${l.grid![1]} · ${compactNumber(l.threads)} hilos',
                        style: const TextStyle(color: Ups.grey, fontSize: 11),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, this.icon);

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Ups.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Ups.line),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 18, color: Ups.goldDark),
          const SizedBox(height: 4),
          FittedBox(
            child: Text(value,
                style: const TextStyle(
                    fontWeight: FontWeight.w800, color: Ups.navy, fontSize: 15)),
          ),
          Text(label, style: const TextStyle(fontSize: 11, color: Ups.grey)),
        ],
      ),
    );
  }
}
