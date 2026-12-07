import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/api_client.dart';
import '../core/models.dart';
import '../core/state.dart';
import '../theme/ups_theme.dart';
import '../widgets/common.dart';
import '../widgets/nav.dart';

/// Conversación 1:1 con mensajes en tiempo real (Supabase Realtime + RLS).
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({required this.chat, super.key});

  final Chat chat;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _text = TextEditingController();
  bool _sending = false;
  RealtimeChannel? _channel;
  late final SupabaseClient _client = ref.read(supabaseProvider);
  late final ApiClient _api = ref.read(apiProvider);

  @override
  void initState() {
    super.initState();
    _api.markChatRead(widget.chat.id).catchError((_) {});
    // Solo los mensajes de esta conversación; RLS garantiza que únicamente los miembros los reciban.
    _channel = _client
        .channel('chat-${widget.chat.id}')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'messages',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'conversation_id',
            value: widget.chat.id,
          ),
          callback: (_) {
            if (!mounted) return;
            ref.invalidate(messagesProvider(widget.chat.id));
            _api.markChatRead(widget.chat.id).catchError((_) {});
          },
        )
        .subscribe();
  }

  @override
  void dispose() {
    if (_channel != null) _client.removeChannel(_channel!);
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty) return;
    setState(() => _sending = true);
    try {
      await _api.sendMessage(widget.chat.id, body: body);
      _text.clear();
      ref.invalidate(messagesProvider(widget.chat.id));
      ref.invalidate(chatsProvider);
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages = ref.watch(messagesProvider(widget.chat.id));
    final myId = ref.watch(myIdProvider);
    final other = widget.chat.other;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: GestureDetector(
          onTap: () => Nav.user(context, other.id),
          child: Row(
            children: [
              UpsAvatar(url: other.avatarUrl, name: other.label, radius: 17, ring: false),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(other.label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  Text(other.handle, style: const TextStyle(fontSize: 12, color: Ups.grey)),
                ],
              ),
            ],
          ),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: messages.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('$e')),
              data: (list) {
                if (list.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        UpsAvatar(url: other.avatarUrl, name: other.label, radius: 44),
                        const SizedBox(height: 10),
                        Text(other.label, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                        Text('${other.handle} · UPSGlam', style: const TextStyle(color: Ups.grey)),
                        const SizedBox(height: 10),
                        OutlinedButton(
                          onPressed: () => Nav.user(context, other.id),
                          child: const Text('Ver perfil'),
                        ),
                      ],
                    ),
                  );
                }
                final reversed = list.reversed.toList();
                return ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                  itemCount: reversed.length,
                  itemBuilder: (_, i) {
                    final m = reversed[i];
                    final mine = m.senderId == myId;
                    final older = i + 1 < reversed.length ? reversed[i + 1] : null;
                    final showTime = older == null ||
                        (m.createdAt != null &&
                            older.createdAt != null &&
                            m.createdAt!.difference(older.createdAt!).inMinutes > 30);
                    return Column(
                      children: [
                        if (showTime)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Text(timeAgo(m.createdAt),
                                style: const TextStyle(color: Ups.grey, fontSize: 12)),
                          ),
                        _Bubble(message: m, mine: mine),
                      ],
                    );
                  },
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
              child: Container(
                padding: const EdgeInsets.only(left: 6),
                decoration: BoxDecoration(
                  color: Ups.surface,
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: Ups.line),
                ),
                child: Row(
                  children: [
                    const CircleAvatar(
                      radius: 17,
                      backgroundColor: Ups.navy,
                      child: Icon(Icons.bolt, color: Ups.gold, size: 20),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _text,
                        minLines: 1,
                        maxLines: 4,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _send(),
                        decoration: const InputDecoration(
                          hintText: 'Mensaje...',
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _sending ? null : _send,
                      child: _sending
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Text('Enviar',
                              style: TextStyle(color: Ups.navy, fontWeight: FontWeight.w800)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message, required this.mine});
  final Message message;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    final post = message.post;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.72),
        child: Column(
          crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            if (post != null)
              GestureDetector(
                onTap: () => Nav.post(context, post.id),
                child: Container(
                  width: 220,
                  margin: const EdgeInsets.only(bottom: 3),
                  decoration: BoxDecoration(
                    color: Ups.surface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: Ups.line),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(10),
                        child: Text(post.authorUsername ?? 'publicación',
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                      ),
                      if (post.imageUrl != null)
                        AspectRatio(
                          aspectRatio: 1,
                          child: CachedNetworkImage(
                  imageUrl: post.imageUrl!,
                  cacheKey: stableImageKey(post.imageUrl!),
                  useOldImageOnUrlChange: true,
                  fadeInDuration: const Duration(milliseconds: 120), fit: BoxFit.cover),
                        ),
                      if (post.caption != null && post.caption!.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.all(10),
                          child: Text(post.caption!, maxLines: 2, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                  ),
                ),
              ),
            if (message.body != null && message.body!.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                decoration: BoxDecoration(
                  color: mine ? Ups.navy : const Color(0xFFEFEFF3),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(message.body!,
                    style: TextStyle(color: mine ? Ups.white : Colors.black87, fontSize: 15, height: 1.25)),
              ),
          ],
        ),
      ),
    );
  }
}
