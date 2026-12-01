import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api_client.dart';
import '../core/models.dart';
import '../core/state.dart';
import '../theme/ups_theme.dart';
import 'common.dart';

/// "Enviar a": comparte una publicación por mensaje directo (como el avión de papel de Instagram).
Future<void> showShareSheet(BuildContext context, Post post) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Ups.white,
    builder: (_) => _ShareSheet(post: post),
  );
}

class _ShareSheet extends ConsumerStatefulWidget {
  const _ShareSheet({required this.post});
  final Post post;

  @override
  ConsumerState<_ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends ConsumerState<_ShareSheet> {
  String _q = '';
  final Set<String> _sent = {};
  final Set<String> _sending = {};

  Future<void> _send(UserSummary u) async {
    setState(() => _sending.add(u.id));
    try {
      final api = ref.read(apiProvider);
      final chat = await api.openChat(u.id);
      await api.sendMessage(chat.id, postId: widget.post.id);
      ref.invalidate(chatsProvider);
      if (mounted) setState(() => _sent.add(u.id));
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _sending.remove(u.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final chats = ref.watch(chatsProvider).valueOrNull ?? const <Chat>[];
    final results = ref.watch(userSearchProvider(_q)).valueOrNull ?? const <UserSummary>[];
    final seen = <String>{};
    final people = <UserSummary>[
      if (_q.isEmpty) ...chats.map((c) => c.other),
      ...results,
    ].where((u) => seen.add(u.id)).toList();

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.92,
      builder: (_, controller) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: TextField(
              onChanged: (v) => setState(() => _q = v.trim()),
              decoration: const InputDecoration(
                hintText: 'Buscar',
                prefixIcon: Icon(Icons.search),
                isDense: true,
              ),
            ),
          ),
          Expanded(
            child: people.isEmpty
                ? const Center(child: Text('Busca a alguien para enviarle la publicación',
                    style: TextStyle(color: Ups.grey)))
                : ListView.builder(
                    controller: controller,
                    itemCount: people.length,
                    itemBuilder: (_, i) {
                      final u = people[i];
                      final sent = _sent.contains(u.id);
                      return ListTile(
                        leading: UpsAvatar(url: u.avatarUrl, name: u.label, radius: 22, ring: false),
                        title: Text(u.handle, style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(u.label),
                        trailing: SizedBox(
                          width: 96,
                          child: sent
                              ? OutlinedButton(onPressed: null, child: const Text('Enviado'))
                              : FilledButton(
                                  style: FilledButton.styleFrom(minimumSize: const Size(0, 34)),
                                  onPressed: _sending.contains(u.id) ? null : () => _send(u),
                                  child: const Text('Enviar'),
                                ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
