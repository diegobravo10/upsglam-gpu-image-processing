import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models.dart';
import '../core/state.dart';
import '../theme/ups_theme.dart';
import '../widgets/common.dart';
import '../widgets/nav.dart';
import 'chat_screen.dart';

/// Bandeja de mensajes directos.
class ChatsScreen extends ConsumerWidget {
  const ChatsScreen({super.key});

  Future<void> _newChat(BuildContext context, WidgetRef ref) async {
    final user = await showModalBottomSheet<UserSummary>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Ups.white,
      builder: (_) => const _PickUser(),
    );
    if (user != null && context.mounted) await Nav.chatWith(context, ref, user.id);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chats = ref.watch(chatsProvider);
    final me = ref.watch(profileProvider).valueOrNull;
    final myId = ref.watch(myIdProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(me?.username ?? 'Mensajes', style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(
            tooltip: 'Nuevo mensaje',
            icon: const Icon(Icons.edit_square),
            onPressed: () => _newChat(context, ref),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(chatsProvider),
        child: chats.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => EmptyState(icon: Icons.cloud_off, title: 'No se pudo cargar', subtitle: '$e'),
          data: (list) => list.isEmpty
              ? EmptyState(
                  icon: Icons.send_outlined,
                  title: 'Tus mensajes',
                  subtitle: 'Envía fotos y mensajes privados a tus amigos.',
                  action: FilledButton(
                    onPressed: () => _newChat(context, ref),
                    child: const Text('Enviar mensaje'),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.only(bottom: 96),
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 8, 16, 6),
                      child: Text('Mensajes', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                    ),
                    for (final c in list)
                      ListTile(
                        onTap: () async {
                          await Navigator.of(context)
                              .push(MaterialPageRoute<void>(builder: (_) => ChatScreen(chat: c)));
                          ref.invalidate(chatsProvider);
                        },
                        leading: UpsAvatar(url: c.other.avatarUrl, name: c.other.label, radius: 27, ring: false),
                        title: Text(c.other.handle,
                            style: TextStyle(fontWeight: c.unread ? FontWeight.w800 : FontWeight.w600)),
                        subtitle: Text(
                          [
                            if (c.lastMessage != null)
                              '${c.lastSenderId == myId ? 'Tú: ' : ''}${c.lastMessage}'
                            else
                              'Inicia la conversación',
                            timeAgo(c.lastMessageAt).replaceFirst('hace ', ''),
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: c.unread ? Colors.black87 : Ups.grey,
                            fontWeight: c.unread ? FontWeight.w700 : FontWeight.normal,
                          ),
                        ),
                        trailing: c.unread
                            ? Container(
                                width: 10,
                                height: 10,
                                decoration: const BoxDecoration(color: Ups.goldDark, shape: BoxShape.circle),
                              )
                            : const Icon(Icons.photo_camera_outlined, color: Ups.grey),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _PickUser extends ConsumerStatefulWidget {
  const _PickUser();

  @override
  ConsumerState<_PickUser> createState() => _PickUserState();
}

class _PickUserState extends ConsumerState<_PickUser> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final users = ref.watch(userSearchProvider(_q)).valueOrNull ?? const <UserSummary>[];
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.92,
      builder: (_, controller) => Column(
        children: [
          const Text('Nuevo mensaje', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: TextField(
              autofocus: true,
              onChanged: (v) => setState(() => _q = v.trim()),
              decoration: const InputDecoration(hintText: 'Para: buscar', prefixIcon: Icon(Icons.search), isDense: true),
            ),
          ),
          Expanded(
            child: ListView(
              controller: controller,
              children: [
                for (final u in users)
                  ListTile(
                    onTap: () => Navigator.pop(context, u),
                    leading: UpsAvatar(url: u.avatarUrl, name: u.label, radius: 22, ring: false),
                    title: Text(u.handle, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(u.label),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
