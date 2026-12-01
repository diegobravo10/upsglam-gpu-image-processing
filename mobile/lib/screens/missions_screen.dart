import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api_client.dart';
import '../core/models.dart';
import '../core/state.dart';
import '../theme/ups_theme.dart';
import '../widgets/common.dart';
import '../widgets/mission_widgets.dart';
import '../widgets/nav.dart';

/// Misiones Universitarias: nivel, XP y misiones por estado.
class MissionsScreen extends ConsumerStatefulWidget {
  const MissionsScreen({super.key});

  @override
  ConsumerState<MissionsScreen> createState() => _MissionsScreenState();
}

class _MissionsScreenState extends ConsumerState<MissionsScreen> {
  String? _joining;

  Future<void> _participate(Mission m) async {
    setState(() => _joining = m.id);
    try {
      final updated = await ref.read(apiProvider).participate(m.id);
      ref.invalidate(missionsProvider);
      if (mounted) await _go(updated);
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _joining = null);
    }
  }

  /// Abre la cámara con la misión: la foto publicada completa la misión.
  Future<void> _go(Mission m) async {
    await Nav.create(context, mission: m);
    ref.invalidate(missionsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final board = ref.watch(missionsProvider);
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          toolbarHeight: 64,
          title: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Misiones', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 22)),
              Text('Explora, participa y gana recompensas',
                  style: TextStyle(color: Ups.grey, fontSize: 13, fontWeight: FontWeight.w400)),
            ],
          ),
        ),
        body: board.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => EmptyState(
            icon: Icons.cloud_off,
            title: 'No se pudieron cargar las misiones',
            subtitle: '$e',
            action: FilledButton(
              onPressed: () => ref.invalidate(missionsProvider),
              child: const Text('Reintentar'),
            ),
          ),
          data: (b) {
            final available = b.missions.where((m) => m.available).toList();
            final progress = b.missions.where((m) => m.inProgress).toList();
            final done = b.missions.where((m) => m.completed).toList();
            return NestedScrollView(
              headerSliverBuilder: (_, __) => [
                SliverToBoxAdapter(child: _LevelCard(level: b.level, completed: b.completed)),
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _TabsHeader(
                    TabBar(
                      labelColor: Ups.navy,
                      unselectedLabelColor: Ups.grey,
                      indicatorColor: Ups.gold,
                      indicatorWeight: 3,
                      labelStyle: const TextStyle(fontWeight: FontWeight.w800),
                      tabs: [
                        Tab(text: 'Disponibles (${available.length})'),
                        Tab(text: 'En progreso (${progress.length})'),
                        Tab(text: 'Completadas (${done.length})'),
                      ],
                    ),
                  ),
                ),
              ],
              body: TabBarView(
                children: [
                  _MissionList(
                    missions: available,
                    empty: '¡Ya participas en todas las misiones vigentes!',
                    joining: _joining,
                    onAction: _participate,
                  ),
                  _MissionList(
                    missions: progress,
                    empty: 'Elige una misión disponible y presiona "Participar".',
                    onAction: _go,
                  ),
                  _MissionList(
                    missions: done,
                    empty: 'Aún no completas misiones en este período.',
                    onAction: (_) async {},
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _TabsHeader extends SliverPersistentHeaderDelegate {
  _TabsHeader(this.tabs);
  final TabBar tabs;

  @override
  double get minExtent => tabs.preferredSize.height + 1; // + línea divisoria
  @override
  double get maxExtent => tabs.preferredSize.height + 1;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => Container(
        color: Ups.white,
        child: Column(children: [tabs, const Divider(height: 1)]),
      );

  @override
  bool shouldRebuild(covariant _TabsHeader old) => old.tabs != tabs;
}

class _LevelCard extends StatelessWidget {
  const _LevelCard({required this.level, required this.completed});
  final Level level;
  final int completed;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Ups.navy,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Ups.gold,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text('${level.level}',
                    style: const TextStyle(color: Ups.navy, fontSize: 24, fontWeight: FontWeight.w900)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Nivel ${level.level} · ${level.name}',
                        style: const TextStyle(color: Ups.white, fontWeight: FontWeight.w800, fontSize: 17)),
                    const SizedBox(height: 2),
                    Text('${level.xp} XP acumulados',
                        style: const TextStyle(color: Colors.white70, fontSize: 13)),
                  ],
                ),
              ),
              Column(
                children: [
                  Text('$completed',
                      style: const TextStyle(color: Ups.gold, fontSize: 22, fontWeight: FontWeight.w900)),
                  const Text('completadas', style: TextStyle(color: Colors.white70, fontSize: 11.5)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: level.progress,
              minHeight: 8,
              color: Ups.gold,
              backgroundColor: Colors.white24,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            level.nextLevelXp == null
                ? '¡Nivel máximo alcanzado!'
                : 'Te faltan ${level.nextLevelXp! - level.xp} XP para ${level.nextName}',
            style: const TextStyle(color: Colors.white70, fontSize: 12.5),
          ),
        ],
      ),
    );
  }
}

class _MissionList extends StatelessWidget {
  const _MissionList({required this.missions, required this.empty, required this.onAction, this.joining});

  final List<Mission> missions;
  final String empty;
  final String? joining;
  final Future<void> Function(Mission) onAction;

  @override
  Widget build(BuildContext context) {
    if (missions.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(40),
        children: [
          const Icon(Icons.flag_outlined, size: 48, color: Ups.navy),
          const SizedBox(height: 10),
          Text(empty, textAlign: TextAlign.center, style: const TextStyle(color: Ups.grey)),
        ],
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 110),
      itemCount: missions.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (_, i) => _MissionCard(
        mission: missions[i],
        busy: joining == missions[i].id,
        onAction: () => onAction(missions[i]),
      ),
    );
  }
}

class _MissionCard extends StatelessWidget {
  const _MissionCard({required this.mission, required this.onAction, this.busy = false});

  final Mission mission;
  final VoidCallback onAction;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final m = mission;
    final (statusText, statusColor) = switch (m.status) {
      'IN_PROGRESS' => ('En progreso', Ups.lightBlue),
      'COMPLETED' => ('Completada', const Color(0xFF2E9E5B)),
      _ => ('Disponible', Ups.grey),
    };
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Ups.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: m.completed ? Ups.gold : Ups.line, width: m.completed ? 1.4 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: m.completed ? Ups.gold : Ups.navy,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(m.completed ? Icons.check : missionIcon(m.icon),
                    color: m.completed ? Ups.navy : Ups.gold),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(m.title,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: Ups.navy)),
                    const SizedBox(height: 3),
                    Text(m.description, style: const TextStyle(fontSize: 13.5, height: 1.3)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: Ups.gold.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text('+${m.xp} XP',
                    style: const TextStyle(color: Ups.goldDark, fontWeight: FontWeight.w900, fontSize: 12.5)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _Tag(icon: Icons.schedule, text: missionKind(m.kind)),
              if (m.place != null) _Tag(icon: Icons.place_outlined, text: m.place!),
              if (m.requiredFilterName != null) _Tag(icon: Icons.auto_fix_high, text: m.requiredFilterName!),
              if (m.endsAt != null) _Tag(icon: Icons.event, text: 'Hasta ${_date(m.endsAt!)}'),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(Icons.circle, size: 9, color: statusColor),
              const SizedBox(width: 6),
              Text(statusText, style: TextStyle(color: statusColor, fontWeight: FontWeight.w700, fontSize: 13)),
              const Spacer(),
              if (m.available)
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(130, 38)),
                  onPressed: busy ? null : onAction,
                  child: busy
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Participar'),
                )
              else if (m.inProgress)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(130, 38),
                    backgroundColor: Ups.gold,
                    foregroundColor: Ups.navy,
                  ),
                  onPressed: onAction,
                  icon: const Icon(Icons.photo_camera_outlined, size: 18),
                  label: const Text('Tomar foto'),
                )
              else
                const Row(
                  children: [
                    Icon(Icons.verified, color: Ups.goldDark, size: 20),
                    SizedBox(width: 4),
                    Text('XP recibido', style: TextStyle(color: Ups.goldDark, fontWeight: FontWeight.w700)),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }

  static String _date(DateTime d) {
    const months = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
    final l = d.toLocal();
    return '${l.day} ${months[l.month - 1]} ${l.year}';
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(color: Ups.surface, borderRadius: BorderRadius.circular(8)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: Ups.navy),
            const SizedBox(width: 4),
            Text(text, style: const TextStyle(fontSize: 12, color: Ups.navy)),
          ],
        ),
      );
}
