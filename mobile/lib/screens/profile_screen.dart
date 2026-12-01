import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api_client.dart';
import '../core/models.dart';
import '../core/state.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  Future<void> _edit(BuildContext context, WidgetRef ref, Profile profile) async {
    final displayName = TextEditingController(text: profile.displayName ?? '');
    final bio = TextEditingController(text: profile.bio ?? '');
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Editar perfil'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: displayName,
              decoration: const InputDecoration(labelText: 'Nombre visible'),
            ),
            TextField(
              controller: bio,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Biografía'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Guardar')),
        ],
      ),
    );
    if (saved != true) return;
    try {
      await ref.read(apiProvider).updateMe({
        'displayName': displayName.text.trim(),
        'bio': bio.text.trim(),
      });
      ref.invalidate(profileProvider);
      ref.invalidate(feedProvider);
    } on ApiException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileAsync = ref.watch(profileProvider);
    final email = ref.watch(authProvider)?.user.email ?? '';

    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(profileProvider),
      child: profileAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('No se pudo cargar el perfil: $error', textAlign: TextAlign.center),
              FilledButton(
                onPressed: () => ref.invalidate(profileProvider),
                child: const Text('Reintentar'),
              ),
            ],
          ),
        ),
        data: (profile) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Center(
              child: CircleAvatar(
                radius: 48,
                backgroundImage:
                    profile.avatarUrl != null ? NetworkImage(profile.avatarUrl!) : null,
                child: profile.avatarUrl == null
                    ? const Icon(Icons.person, size: 48)
                    : null,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              profile.displayName ?? profile.username ?? 'Usuario',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            Text('@${profile.username ?? '-'}', textAlign: TextAlign.center),
            Text(email, textAlign: TextAlign.center, style: TextStyle(color: Colors.grey[600])),
            const SizedBox(height: 20),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Biografía', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Text(profile.bio ?? 'Sin biografía'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.tonalIcon(
              onPressed: () => _edit(context, ref, profile),
              icon: const Icon(Icons.edit),
              label: const Text('Editar perfil'),
            ),
          ],
        ),
      ),
    );
  }
}
