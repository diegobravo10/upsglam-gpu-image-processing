import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api_client.dart';
import '../core/state.dart';
import '../screens/chat_screen.dart';
import '../screens/post_detail_screen.dart';
import '../core/models.dart';
import '../screens/camera_screen.dart';
import '../screens/user_profile_screen.dart';
import 'common.dart';

/// Navegación compartida entre pantallas.
class Nav {
  static Future<void> post(BuildContext context, String id) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => PostDetailScreen(postId: id)));

  static Future<void> user(BuildContext context, String id) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => UserProfileScreen(userId: id)));

  /// Abre la cámara (estilo Instagram); al tomar la foto pasa a los filtros.
  static Future<void> create(BuildContext context, {bool story = false, Mission? mission}) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => CameraScreen(storyMode: story, mission: mission),
      ));

  /// Abre (o crea) el chat 1:1 con [userId].
  static Future<void> chatWith(BuildContext context, WidgetRef ref, String userId) async {
    try {
      final chat = await ref.read(apiProvider).openChat(userId);
      ref.invalidate(chatsProvider);
      if (context.mounted) {
        await Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => ChatScreen(chat: chat)));
      }
    } on ApiException catch (e) {
      if (context.mounted) toast(context, e.message);
    }
  }
}

/// Botón Seguir / Siguiendo (con estado optimista).
class FollowButton extends ConsumerStatefulWidget {
  const FollowButton({required this.userId, required this.following, this.compact = false, super.key});

  final String userId;
  final bool following;
  final bool compact;

  @override
  ConsumerState<FollowButton> createState() => _FollowButtonState();
}

class _FollowButtonState extends ConsumerState<FollowButton> {
  late bool _following = widget.following;
  bool _busy = false;

  @override
  void didUpdateWidget(covariant FollowButton old) {
    super.didUpdateWidget(old);
    // Solo cuando el servidor cambia el valor; un redibujado con datos viejos no lo revierte.
    if (!_busy && old.following != widget.following) _following = widget.following;
  }

  Future<void> _toggle() async {
    setState(() {
      _busy = true;
      _following = !_following;
    });
    try {
      final api = ref.read(apiProvider);
      _following ? await api.follow(widget.userId) : await api.unfollow(widget.userId);
      invalidateSocial(ref);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _following = !_following);
        toast(context, e.message);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.compact ? 32.0 : 36.0;
    final style = _following
        ? OutlinedButton.styleFrom(
            minimumSize: Size(widget.compact ? 92 : 0, h),
            padding: const EdgeInsets.symmetric(horizontal: 14),
          )
        : FilledButton.styleFrom(
            minimumSize: Size(widget.compact ? 92 : 0, h),
            padding: const EdgeInsets.symmetric(horizontal: 14),
          );
    return _following
        ? OutlinedButton(onPressed: _busy ? null : _toggle, style: style, child: const Text('Siguiendo'))
        : FilledButton(onPressed: _busy ? null : _toggle, style: style, child: const Text('Seguir'));
  }
}
