import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/models.dart';
import '../theme/ups_theme.dart';
import 'process_screen.dart';

/// Cámara a pantalla completa (estilo Instagram). Al tomar o elegir la foto
/// pasa a la edición con el carrusel de filtros GPU abajo.
class CameraScreen extends StatefulWidget {
  const CameraScreen({this.storyMode = false, this.mission, super.key});

  final bool storyMode;
  final Mission? mission;

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> with WidgetsBindingObserver {
  List<CameraDescription> _cameras = const [];
  CameraController? _controller;
  int _index = 0;
  FlashMode _flash = FlashMode.off;
  bool _busy = false;
  String? _error;
  late bool _story = widget.storyMode;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    if (state == AppLifecycleState.inactive) {
      c.dispose();
      _controller = null;
    } else if (state == AppLifecycleState.resumed) {
      _start(_index);
    }
  }

  Future<void> _init() async {
    try {
      _cameras = await availableCameras();
      if (_cameras.isEmpty) {
        setState(() => _error = 'No se encontró ninguna cámara');
        return;
      }
      final back = _cameras.indexWhere((c) => c.lensDirection == CameraLensDirection.back);
      await _start(back < 0 ? 0 : back);
    } catch (e) {
      if (mounted) setState(() => _error = 'No se pudo abrir la cámara');
    }
  }

  Future<void> _start(int index) async {
    final old = _controller;
    _controller = null;
    if (mounted) setState(() {});
    await old?.dispose();
    final c = CameraController(_cameras[index], ResolutionPreset.high, enableAudio: false);
    try {
      await c.initialize();
      await c.setFlashMode(_flash);
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() {
        _index = index;
        _controller = c;
        _error = null;
      });
    } on CameraException catch (e) {
      await c.dispose();
      if (mounted) {
        setState(() => _error = e.code == 'CameraAccessDenied'
            ? 'Permite el acceso a la cámara para tomar fotos'
            : 'No se pudo abrir la cámara');
      }
    }
  }

  Future<void> _flip() async {
    if (_cameras.length < 2 || _busy) return;
    await _start((_index + 1) % _cameras.length);
  }

  Future<void> _toggleFlash() async {
    final next = switch (_flash) {
      FlashMode.off => FlashMode.auto,
      FlashMode.auto => FlashMode.always,
      _ => FlashMode.off,
    };
    try {
      await _controller?.setFlashMode(next);
      setState(() => _flash = next);
    } catch (_) {}
  }

  Future<void> _shoot() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized || _busy) return;
    setState(() => _busy = true);
    try {
      final file = await c.takePicture();
      _edit(file);
    } catch (_) {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _gallery() async {
    final file = await ImagePicker()
        .pickImage(source: ImageSource.gallery, imageQuality: 90, maxWidth: 2048, maxHeight: 2048);
    if (file != null) _edit(file);
  }

  void _edit(XFile file) {
    if (!mounted) return;
    Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
      builder: (_) => ProcessScreen(initialImage: file, storyMode: _story, mission: widget.mission),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    final ready = c != null && c.value.isInitialized;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            // ---- vista de cámara
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: ready
                        ? FittedBox(
                            fit: BoxFit.cover,
                            child: SizedBox(
                              width: c.value.previewSize?.height ?? 1080,
                              height: c.value.previewSize?.width ?? 1920,
                              child: CameraPreview(c),
                            ),
                          )
                        : Container(
                            color: const Color(0xFF111418),
                            alignment: Alignment.center,
                            child: _error == null
                                ? const CircularProgressIndicator(color: Ups.gold)
                                : Padding(
                                    padding: const EdgeInsets.all(32),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(Icons.no_photography_outlined, color: Colors.white54, size: 56),
                                        const SizedBox(height: 12),
                                        Text(_error!,
                                            textAlign: TextAlign.center,
                                            style: const TextStyle(color: Colors.white70)),
                                        const SizedBox(height: 16),
                                        FilledButton.icon(
                                          style: FilledButton.styleFrom(
                                              backgroundColor: Ups.gold, foregroundColor: Ups.navy),
                                          onPressed: _gallery,
                                          icon: const Icon(Icons.photo_library_outlined),
                                          label: const Text('Elegir de la galería'),
                                        ),
                                      ],
                                    ),
                                  ),
                          ),
                  ),
                  // barra superior
                  Positioned(
                    top: 6,
                    left: 6,
                    right: 6,
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.close, color: Colors.white, size: 30),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        const Spacer(),
                        if (ready)
                          IconButton(
                            icon: Icon(
                              switch (_flash) {
                                FlashMode.auto => Icons.flash_auto,
                                FlashMode.always => Icons.flash_on,
                                _ => Icons.flash_off,
                              },
                              color: Colors.white,
                              size: 28,
                            ),
                            onPressed: _toggleFlash,
                          ),
                      ],
                    ),
                  ),
                  if (widget.mission != null)
                    Positioned(
                      top: 60,
                      left: 16,
                      right: 16,
                      child: _MissionHint(mission: widget.mission!),
                    ),
                ],
              ),
            ),
            // ---- controles
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 18, 24, 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _RoundButton(icon: Icons.photo_library_outlined, onTap: _gallery),
                  GestureDetector(
                    onTap: _shoot,
                    child: Container(
                      width: 82,
                      height: 82,
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 4.5),
                      ),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 120),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _busy ? Ups.gold : Colors.white,
                        ),
                      ),
                    ),
                  ),
                  _RoundButton(
                    icon: Icons.flip_camera_ios_outlined,
                    onTap: _cameras.length > 1 ? _flip : null,
                  ),
                ],
              ),
            ),
            // ---- modo: publicación / historia
            Padding(
              padding: const EdgeInsets.only(bottom: 12, top: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _ModeLabel(text: 'PUBLICACIÓN', selected: !_story, onTap: () => setState(() => _story = false)),
                  const SizedBox(width: 22),
                  _ModeLabel(text: 'HISTORIA', selected: _story, onTap: () => setState(() => _story = true)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, this.onTap});
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: 50,
          height: 50,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white38),
          ),
          child: Icon(icon, color: onTap == null ? Colors.white24 : Colors.white, size: 26),
        ),
      );
}

class _ModeLabel extends StatelessWidget {
  const _ModeLabel({required this.text, required this.selected, required this.onTap});
  final String text;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Text(
          text,
          style: TextStyle(
            color: selected ? Ups.gold : Colors.white60,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.2,
            fontSize: 13,
          ),
        ),
      );
}

/// Recordatorio de la misión sobre la cámara: lugar y filtro.
class _MissionHint extends StatelessWidget {
  const _MissionHint({required this.mission});
  final Mission mission;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Ups.navy.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Ups.gold.withValues(alpha: 0.8)),
        ),
        child: Row(
          children: [
            const Icon(Icons.flag, color: Ups.gold, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${mission.title}'
                '${mission.place != null ? ' · ${mission.place}' : ''}'
                '${mission.requiredFilterName != null ? ' · filtro ${mission.requiredFilterName}' : ''}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13),
              ),
            ),
          ],
        ),
      );
}
