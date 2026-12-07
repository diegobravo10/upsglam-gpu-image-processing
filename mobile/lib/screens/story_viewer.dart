import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api_client.dart';
import '../core/models.dart';
import '../core/state.dart';
import '../theme/ups_theme.dart';
import '../widgets/common.dart';
import '../widgets/nav.dart';

/// Visor de historias a pantalla completa (estilo Instagram).
class StoryViewer extends ConsumerStatefulWidget {
  const StoryViewer({required this.groups, this.initial = 0, super.key});

  final List<StoryGroup> groups;
  final int initial;

  @override
  ConsumerState<StoryViewer> createState() => _StoryViewerState();
}

class _StoryViewerState extends ConsumerState<StoryViewer> with SingleTickerProviderStateMixin {
  late final PageController _pages = PageController(initialPage: widget.initial);
  late final AnimationController _progress =
      AnimationController(vsync: this, duration: const Duration(seconds: 5));
  late int _group = widget.initial;
  int _story = 0;
  double _drag = 0;
  final _reply = TextEditingController();
  final _replyFocus = FocusNode();

  StoryGroup get _g => widget.groups[_group];
  Story get _s => _g.stories[_story];

  @override
  void initState() {
    super.initState();
    _story = _firstUnseen(_g);
    _progress.addStatusListener((s) {
      if (s == AnimationStatus.completed) _next();
    });
    _replyFocus.addListener(() => _replyFocus.hasFocus ? _progress.stop() : _progress.forward());
    _start();
  }

  @override
  void dispose() {
    _progress.dispose();
    _pages.dispose();
    _reply.dispose();
    _replyFocus.dispose();
    super.dispose();
  }

  int _firstUnseen(StoryGroup g) {
    final i = g.stories.indexWhere((s) => !s.seen);
    return i < 0 ? 0 : i;
  }

  void _start() {
    _progress.forward(from: 0);
    if (!_g.me) {
      ref.read(apiProvider).viewStory(_s.id).catchError((_) {});
    }
    // precarga la siguiente imagen
    if (_story + 1 < _g.stories.length) {
      precacheImage(CachedNetworkImageProvider(_g.stories[_story + 1].imageUrl, cacheKey: stableImageKey(_g.stories[_story + 1].imageUrl)), context);
    }
  }

  void _next() {
    if (_story + 1 < _g.stories.length) {
      setState(() => _story++);
      _start();
    } else if (_group + 1 < widget.groups.length) {
      _pages.nextPage(duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    } else {
      Navigator.of(context).maybePop();
    }
  }

  void _prev() {
    if (_story > 0) {
      setState(() => _story--);
      _start();
    } else if (_group > 0) {
      _pages.previousPage(duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    } else {
      _start();
    }
  }

  Future<void> _sendReply() async {
    final text = _reply.text.trim();
    if (text.isEmpty) return;
    _replyFocus.unfocus();
    _reply.clear();
    try {
      final api = ref.read(apiProvider);
      final chat = await api.openChat(_g.user.id);
      await api.sendMessage(chat.id, body: 'Respondió a tu historia: $text');
      ref.invalidate(chatsProvider);
      if (mounted) toast(context, 'Mensaje enviado');
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  Future<void> _delete() async {
    _progress.stop();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Eliminar historia?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Eliminar', style: TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (ok != true) {
      _progress.forward();
      return;
    }
    try {
      await ref.read(apiProvider).deleteStory(_s.id);
      if (mounted) Navigator.of(context).pop();
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: false,
      body: GestureDetector(
        onVerticalDragUpdate: (d) => setState(() => _drag = (_drag + d.delta.dy).clamp(0, 400)),
        onVerticalDragEnd: (_) {
          if (_drag > 120) {
            Navigator.of(context).pop();
          } else {
            setState(() => _drag = 0);
          }
        },
        child: Transform.translate(
          offset: Offset(0, _drag),
          child: Opacity(
            opacity: (1 - _drag / 500).clamp(0.3, 1),
            child: PageView.builder(
              controller: _pages,
              itemCount: widget.groups.length,
              onPageChanged: (i) {
                setState(() {
                  _group = i;
                  _story = _firstUnseen(widget.groups[i]);
                });
                _start();
              },
              itemBuilder: (_, gi) => gi == _group ? _buildStory() : const ColoredBox(color: Colors.black),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStory() {
    final g = _g;
    final s = _s;
    return SafeArea(
      child: Stack(
        fit: StackFit.expand,
        children: [
          // imagen + zonas táctiles
          GestureDetector(
            onTapUp: (d) {
              final w = MediaQuery.of(context).size.width;
              d.localPosition.dx < w / 3 ? _prev() : _next();
            },
            onLongPressStart: (_) => _progress.stop(),
            onLongPressEnd: (_) => _progress.forward(),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: CachedNetworkImage(
                  imageUrl: s.imageUrl,
                  cacheKey: stableImageKey(s.imageUrl),
                  useOldImageOnUrlChange: true,
                  fadeInDuration: const Duration(milliseconds: 120),
                fit: BoxFit.contain,
                placeholder: (_, __) => const Center(child: CircularProgressIndicator(color: Ups.gold)),
                errorWidget: (_, __, ___) =>
                    const Center(child: Icon(Icons.broken_image_outlined, color: Colors.white54, size: 48)),
              ),
            ),
          ),
          // barras de progreso
          Positioned(
            top: 8,
            left: 8,
            right: 8,
            child: Row(
              children: [
                for (var i = 0; i < g.stories.length; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: AnimatedBuilder(
                          animation: _progress,
                          builder: (_, __) => LinearProgressIndicator(
                            value: i < _story ? 1 : (i == _story ? _progress.value : 0),
                            minHeight: 2.6,
                            color: Ups.white,
                            backgroundColor: Colors.white38,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          // encabezado
          Positioned(
            top: 18,
            left: 10,
            right: 4,
            child: Row(
              children: [
                GestureDetector(
                  onTap: () {
                    Navigator.of(context).pop();
                    Nav.user(context, g.user.id);
                  },
                  child: Row(
                    children: [
                      UpsAvatar(url: g.user.avatarUrl, name: g.user.label, radius: 16, ring: false),
                      const SizedBox(width: 8),
                      Text(g.me ? 'Tu historia' : g.user.handle,
                          style: const TextStyle(
                              color: Ups.white, fontWeight: FontWeight.w700, fontSize: 14,
                              shadows: [Shadow(color: Colors.black54, blurRadius: 6)])),
                      const SizedBox(width: 8),
                      Text(timeAgo(s.createdAt).replaceFirst('hace ', ''),
                          style: const TextStyle(color: Colors.white70, fontSize: 13)),
                    ],
                  ),
                ),
                const Spacer(),
                if (g.me)
                  IconButton(
                    icon: const Icon(Icons.more_horiz, color: Ups.white),
                    onPressed: _delete,
                  ),
                IconButton(
                  icon: const Icon(Icons.close, color: Ups.white, size: 28),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          // pie: vistas (propia) o respuesta
          Positioned(
            left: 12,
            right: 12,
            bottom: 12 + MediaQuery.of(context).viewInsets.bottom,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (g.me)
                  Row(
                    children: [
                      const Icon(Icons.visibility_outlined, color: Ups.white, size: 20),
                      const SizedBox(width: 6),
                      Text('${s.views} ${s.views == 1 ? 'vista' : 'vistas'}',
                          style: const TextStyle(color: Ups.white, fontWeight: FontWeight.w600)),
                    ],
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _reply,
                          focusNode: _replyFocus,
                          style: const TextStyle(color: Ups.white),
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _sendReply(),
                          decoration: InputDecoration(
                            hintText: 'Enviar mensaje',
                            hintStyle: const TextStyle(color: Colors.white70),
                            filled: true,
                            fillColor: Colors.transparent,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(28),
                              borderSide: const BorderSide(color: Colors.white70),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(28),
                              borderSide: const BorderSide(color: Ups.gold),
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.send_outlined, color: Ups.white),
                        onPressed: _sendReply,
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
