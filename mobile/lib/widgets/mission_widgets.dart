import 'package:flutter/material.dart';

import '../core/models.dart';
import '../theme/ups_theme.dart';

/// Ícono de cada misión (nombre guardado en la BD).
IconData missionIcon(String name) => switch (name) {
      'explore' => Icons.explore_outlined,
      'menu_book' => Icons.menu_book_outlined,
      'groups' => Icons.groups_outlined,
      'face' => Icons.face_retouching_natural,
      'diversity' => Icons.diversity_3_outlined,
      'star' => Icons.star_outline,
      'celebration' => Icons.celebration_outlined,
      _ => Icons.flag_outlined,
    };

String missionKind(String kind) => switch (kind) {
      'daily' => 'Diaria',
      'weekly' => 'Semanal',
      _ => 'Especial',
    };

/// Banner sobre la edición: qué pide la misión y si el filtro elegido es el correcto.
class MissionBanner extends StatelessWidget {
  const MissionBanner({required this.mission, this.selectedFilter, super.key});

  final Mission mission;
  final String? selectedFilter;

  @override
  Widget build(BuildContext context) {
    final needs = mission.requiredFilter;
    final ok = needs == null || needs == selectedFilter;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Ups.navy,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(color: Ups.gold, borderRadius: BorderRadius.circular(12)),
            child: Icon(missionIcon(mission.icon), color: Ups.navy),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(mission.title,
                    style: const TextStyle(color: Ups.white, fontWeight: FontWeight.w800, fontSize: 15)),
                if (mission.place != null)
                  Text('📍 ${mission.place}', style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                if (needs != null)
                  Row(
                    children: [
                      Icon(ok ? Icons.check_circle : Icons.info_outline,
                          size: 14, color: ok ? Ups.gold : Colors.white70),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          ok
                              ? 'Filtro ${mission.requiredFilterName ?? needs} elegido'
                              : 'Usa el filtro ${mission.requiredFilterName ?? needs}',
                          style: TextStyle(color: ok ? Ups.gold : Colors.white70, fontSize: 12.5),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: Ups.gold.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text('+${mission.xp} XP',
                style: const TextStyle(color: Ups.gold, fontWeight: FontWeight.w900)),
          ),
        ],
      ),
    );
  }
}

/// Celebración al completar una misión: XP ganado, progreso y nivel desbloqueado.
Future<void> showMissionReward(BuildContext context, MissionReward reward) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Misión completada',
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 420),
    pageBuilder: (_, __, ___) => _RewardDialog(reward: reward),
    transitionBuilder: (_, a, __, child) => ScaleTransition(
      scale: CurvedAnimation(parent: a, curve: Curves.elasticOut),
      child: FadeTransition(opacity: a, child: child),
    ),
  );
}

class _RewardDialog extends StatelessWidget {
  const _RewardDialog({required this.reward});
  final MissionReward reward;

  @override
  Widget build(BuildContext context) {
    final level = reward.level;
    return Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: 310,
          padding: const EdgeInsets.fromLTRB(22, 26, 22, 18),
          decoration: BoxDecoration(
            color: Ups.white,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 78,
                height: 78,
                decoration: const BoxDecoration(shape: BoxShape.circle, color: Ups.navy),
                child: Icon(reward.leveledUp ? Icons.workspace_premium : Icons.emoji_events,
                    color: Ups.gold, size: 44),
              ),
              const SizedBox(height: 14),
              Text(reward.leveledUp ? '¡Subiste de nivel!' : '¡Misión completada!',
                  style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: Ups.navy)),
              const SizedBox(height: 4),
              Text(reward.missionTitle, style: const TextStyle(color: Ups.grey)),
              const SizedBox(height: 14),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: reward.xpGained.toDouble()),
                duration: const Duration(milliseconds: 900),
                builder: (_, v, __) => Text('+${v.round()} XP',
                    style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900, color: Ups.goldDark)),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Text('Nivel ${level.level} · ${level.name}',
                      style: const TextStyle(fontWeight: FontWeight.w800, color: Ups.navy)),
                  const Spacer(),
                  Text(level.nextLevelXp == null ? '${level.xp} XP' : '${level.xp}/${level.nextLevelXp} XP',
                      style: const TextStyle(color: Ups.grey, fontSize: 12.5)),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: level.progress),
                  duration: const Duration(milliseconds: 1000),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, __) => LinearProgressIndicator(
                    value: v,
                    minHeight: 9,
                    color: Ups.gold,
                    backgroundColor: Ups.line,
                  ),
                ),
              ),
              if (reward.leveledUp) ...[
                const SizedBox(height: 10),
                Text('Desbloqueaste el nivel ${level.name}',
                    style: const TextStyle(color: Ups.navy, fontWeight: FontWeight.w600)),
              ],
              const SizedBox(height: 18),
              FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('¡Genial!')),
            ],
          ),
        ),
      ),
    );
  }
}

/// Insignia de nivel para el perfil: "Nv. 2 · Explorador".
class LevelChip extends StatelessWidget {
  const LevelChip({required this.level, super.key});
  final Level level;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: Ups.gold.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Ups.gold),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.military_tech, size: 16, color: Ups.goldDark),
            const SizedBox(width: 4),
            Text('Nv. ${level.level} · ${level.name} · ${level.xp} XP',
                style: const TextStyle(color: Ups.navy, fontWeight: FontWeight.w700, fontSize: 12.5)),
          ],
        ),
      );
}
