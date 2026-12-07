import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../theme/ups_theme.dart';

/// Clave de caché estable para imágenes de Supabase Storage.
/// Las URLs firmadas cambian su `?token=` en cada consulta al backend; sin esto la app
/// creía que era otra imagen y la volvía a descargar (parpadeo en blanco tras un like).
String stableImageKey(String url) => url.split('?').first;

/// Avatar con anillo dorado/azul tipo "historia". Sin foto muestra la inicial.
class UpsAvatar extends StatelessWidget {
  const UpsAvatar({this.url, this.name, this.radius = 18, this.ring = true, super.key});

  final String? url;
  final String? name;
  final double radius;
  final bool ring;

  @override
  Widget build(BuildContext context) {
    final initial = (name == null || name!.isEmpty) ? '?' : name![0].toUpperCase();
    final avatar = CircleAvatar(
      radius: radius,
      backgroundColor: Ups.navy,
      backgroundImage: (url != null && url!.isNotEmpty) ? CachedNetworkImageProvider(url!, cacheKey: stableImageKey(url!)) : null,
      child: (url == null || url!.isEmpty)
          ? Text(initial,
              style: TextStyle(
                  color: Ups.gold, fontWeight: FontWeight.w800, fontSize: radius * 0.85))
          : null,
    );
    if (!ring) return avatar;
    return Container(
      padding: const EdgeInsets.all(2.2),
      decoration: const BoxDecoration(shape: BoxShape.circle, gradient: Ups.ring),
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: const BoxDecoration(shape: BoxShape.circle, color: Ups.white),
        child: avatar,
      ),
    );
  }
}

/// Comparador antes/después: se arrastra la línea dorada para ver la foto original.
class BeforeAfter extends StatefulWidget {
  const BeforeAfter(
      {required this.after, this.beforeFile, this.beforeUrl, this.aspect, this.initial = 0.5, super.key});

  final String after;
  final File? beforeFile;
  final String? beforeUrl;
  final double? aspect;

  /// Posición inicial de la línea (0 = todo con filtro, 1 = todo original).
  final double initial;

  @override
  State<BeforeAfter> createState() => _BeforeAfterState();
}

class _BeforeAfterState extends State<BeforeAfter> {
  late double _pos = widget.initial;

  Widget _before() {
    if (widget.beforeFile != null) {
      return Image.file(widget.beforeFile!, fit: BoxFit.cover);
    }
    return CachedNetworkImage(
                  imageUrl: widget.beforeUrl!,
                  cacheKey: stableImageKey(widget.beforeUrl!),
                  useOldImageOnUrlChange: true,
                  fadeInDuration: const Duration(milliseconds: 120), fit: BoxFit.cover);
  }

  @override
  Widget build(BuildContext context) {
    final hasBefore = widget.beforeFile != null || widget.beforeUrl != null;
    return AspectRatio(
      aspectRatio: (widget.aspect ?? 1).clamp(0.8, 1.91),
      child: LayoutBuilder(builder: (context, c) {
        final x = c.maxWidth * _pos;
        return GestureDetector(
          onHorizontalDragUpdate: hasBefore
              ? (d) => setState(
                  () => _pos = (d.localPosition.dx / c.maxWidth).clamp(0.0, 1.0))
              : null,
          child: Stack(
            fit: StackFit.expand,
            children: [
              CachedNetworkImage(
                  imageUrl: widget.after,
                  cacheKey: stableImageKey(widget.after),
                  useOldImageOnUrlChange: true,
                  fadeInDuration: const Duration(milliseconds: 120),
                fit: BoxFit.cover,
                placeholder: (_, __) => const ColoredBox(
                    color: Ups.surface, child: Center(child: CircularProgressIndicator())),
              ),
              if (hasBefore)
                ClipRect(
                  clipper: _LeftClipper(x),
                  child: _before(),
                ),
              if (hasBefore) ...[
                Positioned(
                  left: x - 1.5,
                  top: 0,
                  bottom: 0,
                  child: Container(width: 3, color: Ups.gold),
                ),
                Positioned(
                  left: x - 18,
                  top: c.maxHeight / 2 - 18,
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: Ups.gold,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 6)
                      ],
                    ),
                    child: const Icon(Icons.compare_arrows, color: Ups.navy, size: 20),
                  ),
                ),
                const Positioned(left: 10, top: 10, child: _Tag('ORIGINAL')),
                const Positioned(right: 10, top: 10, child: _Tag('FILTRO')),
              ],
            ],
          ),
        );
      }),
    );
  }
}

class _LeftClipper extends CustomClipper<Rect> {
  _LeftClipper(this.x);
  final double x;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, x, size.height);

  @override
  bool shouldReclip(_LeftClipper old) => old.x != x;
}

class _Tag extends StatelessWidget {
  const _Tag(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: Ups.navy.withValues(alpha: 0.75),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(text,
            style: const TextStyle(
                color: Ups.white, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1)),
      );
}

/// Mensaje vacío / error con estilo coherente.
class EmptyState extends StatelessWidget {
  const EmptyState({required this.icon, required this.title, this.subtitle, this.action, super.key});

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(32),
      children: [
        const SizedBox(height: 60),
        Center(
          child: Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Ups.navy, width: 2),
            ),
            child: Icon(icon, size: 44, color: Ups.navy),
          ),
        ),
        const SizedBox(height: 18),
        Text(title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Ups.navy)),
        if (subtitle != null) ...[
          const SizedBox(height: 6),
          Text(subtitle!, textAlign: TextAlign.center, style: const TextStyle(color: Ups.grey)),
        ],
        if (action != null) ...[const SizedBox(height: 18), Center(child: action!)],
      ],
    );
  }
}

void toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
