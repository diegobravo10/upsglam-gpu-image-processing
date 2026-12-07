import 'package:cached_network_image/cached_network_image.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image_picker/image_picker.dart';

import '../core/api_client.dart';
import '../core/models.dart';
import '../core/state.dart';
import '../theme/ups_theme.dart';
import '../widgets/common.dart';
import '../widgets/mission_widgets.dart';

class ProcessScreen extends ConsumerStatefulWidget {
  const ProcessScreen({this.storyMode = false, this.initialImage, this.mission, super.key});

  /// Abierta desde "Tu historia": resalta el botón de historia.
  final bool storyMode;

  /// Foto tomada con la cámara (o elegida de la galería).
  final XFile? initialImage;

  /// Misión en la que participa esta foto (preselecciona su filtro).
  final Mission? mission;

  @override
  ConsumerState<ProcessScreen> createState() => _ProcessScreenState();
}

class _ProcessScreenState extends ConsumerState<ProcessScreen> {
  XFile? _image;
  String? _filter;
  final Map<String, dynamic> _values = {};
  bool _busy = false;
  bool _saving = false;
  bool _sharingStory = false;
  bool _showParams = false;
  Processing? _result;
  String? _error;

  /// Resultados ya procesados de esta foto (filtro + parámetros): volver a un filtro es instantáneo.
  final Map<String, Processing> _cache = {};

  /// Rostro detectado en el celular (ML Kit) por ruta de imagen, en coordenadas 0..1.
  final Map<String, Future<Map<String, double>?>> _faces = {};

  /// Solo se muestra el resultado de la última solicitud (si tocas varios filtros seguidos).
  int _seq = 0;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _image = widget.initialImage;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Map<String, dynamic> _paramsFor(FilterItem f) => {
        for (final p in f.params)
          p.name: p.type == 'int' && _values[p.name] is num
              ? (_values[p.name] as num).round()
              : _values[p.name],
      };

  String _keyFor(FilterItem f) => '${f.code}|${jsonEncode(_paramsFor(f))}';

  /// Aplica el filtro (como Instagram: al tocarlo). Usa el resultado guardado si ya existe.
  void _apply(FilterItem f) {
    if (_image == null) return;
    final cached = _cache[_keyFor(f)];
    if (cached != null) {
      _seq++;
      setState(() {
        _result = cached;
        _busy = false;
        _error = null;
      });
      return;
    }
    _submit(f);
  }

  /// Al mover un parámetro se vuelve a aplicar cuando el usuario deja de moverlo.
  void _scheduleApply(FilterItem f) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 650), () {
      if (mounted) _apply(f);
    });
  }

  /// Detecta el rostro más grande con ML Kit (en el dispositivo) y lo devuelve
  /// normalizado: centro (rostro_x, rostro_y) y ancho (rostro_ancho) en 0..1.
  /// La imagen y la caja se usan ya enderezadas (EXIF), igual que en el servidor.
  Future<Map<String, double>?> _detectFace(XFile image) =>
      _faces.putIfAbsent(image.path, () async {
        final detector = FaceDetector(
          options: FaceDetectorOptions(performanceMode: FaceDetectorMode.accurate, minFaceSize: 0.05),
        );
        try {
          final faces = await detector.processImage(InputImage.fromFilePath(image.path));
          if (faces.isEmpty) return null;
          final face = faces.reduce((a, b) =>
              a.boundingBox.width * a.boundingBox.height >= b.boundingBox.width * b.boundingBox.height
                  ? a
                  : b);
          final decoded = await decodeImageFromList(await image.readAsBytes());
          final w = decoded.width.toDouble(), h = decoded.height.toDouble();
          decoded.dispose();
          final box = face.boundingBox;
          return {
            'rostro_x': (box.center.dx / w).clamp(0.0, 1.0),
            'rostro_y': (box.center.dy / h).clamp(0.0, 1.0),
            'rostro_ancho': (box.width / w).clamp(0.02, 1.0),
          };
        } catch (_) {
          return null; // sin rostro o ML Kit no disponible: el servidor lo estima en GPU
        } finally {
          detector.close();
        }
      });

  // ------------------------------------------------------------------ acciones
  Future<void> _pick(ImageSource source) async {
    try {
      final file = await ImagePicker().pickImage(
        source: source,
        imageQuality: 90,
        maxWidth: 2048,
        maxHeight: 2048,
      );
      if (file != null && mounted) {
        _cache.clear();
        setState(() {
          _image = file;
          _result = null;
          _error = null;
        });
        final f = ref.read(filtersProvider).valueOrNull?.where((x) => x.code == _filter).firstOrNull;
        if (f != null) _apply(f);
      }
    } catch (e) {
      if (mounted) toast(context, 'No se pudo abrir la imagen: $e');
    }
  }

  void _chooseSource() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Ups.white,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined, color: Ups.navy),
              title: const Text('Elegir de la galería'),
              onTap: () {
                Navigator.pop(ctx);
                _pick(ImageSource.gallery);
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined, color: Ups.navy),
              title: const Text('Tomar foto'),
              onTap: () {
                Navigator.pop(ctx);
                _pick(ImageSource.camera);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _selectFilter(FilterItem f) {
    _debounce?.cancel();
    setState(() {
      _filter = f.code;
      _error = null;
      _values
        ..clear()
        ..addEntries(f.params.map((p) => MapEntry(p.name, p.defaultValue)));
    });
    _apply(f);
  }

  Future<void> _submit(FilterItem filter) async {
    if (_image == null) {
      _chooseSource();
      return;
    }
    final seq = ++_seq;
    final key = _keyFor(filter);
    final params = _paramsFor(filter);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // Montaje: si el usuario no fijó el rostro a mano, se envía la caja de ML Kit.
      if (filter.code == 'montaje_don_bosco' && (params['rostro_x'] ?? -1) == -1) {
        final face = await _detectFace(_image!);
        if (face != null) params.addAll(face);
      }
      final processing = await ref.read(apiProvider).process(
            image: _image!,
            filter: filter.code,
            params: jsonEncode(params),
            outputFormat: 'jpeg',
          );
      if (!mounted) return;
      if (processing.isFinished) _cache[key] = processing;
      if (seq == _seq) setState(() => _result = processing);
      ref.invalidate(historyProvider);
    } on ApiException catch (e) {
      if (mounted && seq == _seq) setState(() => _error = e.message);
    } finally {
      if (mounted && seq == _seq) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final url = _result?.resultUrl;
    if (url == null) return;
    setState(() => _saving = true);
    try {
      if (!await Gal.hasPermission()) await Gal.requestPermission();
      final bytes = await ref.read(apiProvider).downloadBytes(url);
      await Gal.putImageBytes(Uint8List.fromList(bytes),
          name: 'upsglam_${DateTime.now().millisecondsSinceEpoch}');
      if (mounted) toast(context, 'Guardada en tu galería');
    } on GalException catch (e) {
      if (mounted) toast(context, 'No se pudo guardar: ${e.type.message}');
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Comparte el resultado como historia (24 h).
  Future<void> _shareStory() async {
    final processing = _result;
    if (processing == null || !processing.isFinished) return;
    setState(() => _sharingStory = true);
    try {
      await ref.read(apiProvider).createStory(processing.id);
      ref.invalidate(storiesProvider);
      if (!mounted) return;
      toast(context, 'Compartido en tu historia');
      ref.read(tabProvider.notifier).state = 0;
      Navigator.of(context).pop();
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    } finally {
      if (mounted) setState(() => _sharingStory = false);
    }
  }

  Future<void> _publish() async {
    final processing = _result;
    if (processing == null || !processing.isFinished) return;
    final caption = TextEditingController();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Ups.white,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Nueva publicación',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Ups.navy)),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: CachedNetworkImage(
                      imageUrl: processing.resultUrl!,
                      cacheKey: stableImageKey(processing.resultUrl!),
                      width: 72, height: 72, fit: BoxFit.cover),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: caption,
                    autofocus: true,
                    maxLines: 3,
                    maxLength: 500,
                    decoration: const InputDecoration(hintText: 'Escribe una descripción...'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Compartir')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final text = caption.text.trim();
      final post = await ref.read(apiProvider).createPost(
            processingId: processing.id,
            caption: text.isEmpty ? null : text,
            missionId: widget.mission?.id,
          );
      ref.invalidate(feedProvider);
      ref.invalidate(myPostsProvider);
      ref.invalidate(userPostsProvider);
      ref.invalidate(userProfileProvider);
      ref.invalidate(missionsProvider);
      if (!mounted) return;
      if (post.reward != null) {
        await showMissionReward(context, post.reward!);
        if (!mounted) return;
      } else {
        toast(context, 'Publicado en el feed');
      }
      if (widget.mission == null) ref.read(tabProvider.notifier).state = 0;
      if (post.id.isNotEmpty && mounted) Navigator.of(context).pop();
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  // ------------------------------------------------------------------ UI
  @override
  Widget build(BuildContext context) {
    final filtersAsync = ref.watch(filtersProvider);
    final filters = filtersAsync.valueOrNull ?? const <FilterItem>[];

    // filtro elegido desde los círculos del feed
    ref.listen<String?>(selectedFilterProvider, (_, code) {
      if (code == null) return;
      final f = filters.where((x) => x.code == code).firstOrNull;
      if (f != null) _selectFilter(f);
      ref.read(selectedFilterProvider.notifier).state = null;
    });
    final pending = ref.read(selectedFilterProvider);
    if (pending != null && filters.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final f = filters.where((x) => x.code == pending).firstOrNull;
        if (f != null && mounted) _selectFilter(f);
        ref.read(selectedFilterProvider.notifier).state = null;
      });
    }

    if (_filter == null && filters.isNotEmpty) {
      final wanted = widget.mission?.requiredFilter;
      final first = filters.where((f) => f.code == wanted).firstOrNull ?? filters.first;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _filter == null) _selectFilter(first);
      });
    }
    final selected = filters.where((f) => f.code == _filter).firstOrNull;
    final result = _result;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.mission != null
            ? 'Misión'
            : (widget.storyMode ? 'Nueva historia' : 'Nueva publicación')),
        actions: [
          if (_image != null)
            IconButton(
              tooltip: 'Cambiar foto',
              icon: const Icon(Icons.add_photo_alternate_outlined),
              onPressed: _busy ? null : _chooseSource,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (widget.mission != null)
            MissionBanner(mission: widget.mission!, selectedFilter: _filter),
          // ---- vista principal
          if (result != null && result.isFinished && result.resultUrl != null && !_busy)
            BeforeAfter(
              key: ValueKey(result.id),
              initial: 0,
              after: result.resultUrl!,
              beforeFile: _image == null ? null : File(_image!.path),
              aspect: result.gpu?.aspect,
            )
          else
            _Preview(image: _image, busy: _busy, onTap: _busy ? null : _chooseSource),
          if (result != null && result.isFinished && !_busy)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('Desliza desde la izquierda para ver la foto original',
                  textAlign: TextAlign.center, style: TextStyle(color: Ups.grey, fontSize: 12)),
            ),

          // ---- carrusel de filtros
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Text('Filtros',
                style: TextStyle(fontWeight: FontWeight.w800, color: Ups.navy, fontSize: 15)),
          ),
          SizedBox(
            height: 104,
            child: filtersAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('No se cargaron los filtros: $e')),
              data: (list) => ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: list.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (_, i) => _FilterChip(
                  filter: list[i],
                  selected: list[i].code == _filter,
                  onTap: () => _selectFilter(list[i]),
                ),
              ),
            ),
          ),
          if (selected != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(selected.description,
                  style: const TextStyle(color: Ups.grey, fontSize: 12.5)),
            ),

          // ---- parámetros
          if (selected != null && selected.params.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
              child: Theme(
                data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  initiallyExpanded: _showParams,
                  onExpansionChanged: (v) => _showParams = v,
                  tilePadding: const EdgeInsets.symmetric(horizontal: 8),
                  leading: const Icon(Icons.tune, color: Ups.navy),
                  title: const Text('Ajustar parámetros',
                      style: TextStyle(fontWeight: FontWeight.w700, color: Ups.navy)),
                  children: [
                    for (final p in selected.params)
                      _ParamControl(
                        spec: p,
                        value: _values[p.name],
                        enabled: !_busy,
                        onChanged: (v) {
                          setState(() => _values[p.name] = v);
                          _scheduleApply(selected);
                        },
                      ),
                  ],
                ),
              ),
            ),

          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: _ErrorBox(
                message: _error!,
                onRetry: selected == null ? null : () => _submit(selected),
              ),
            ),
          if (result != null && result.isFailed)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: _ErrorBox(message: '${result.status}: ${result.errorMessage}'),
            ),

          // ---- resultado
          if (result != null && result.isFinished) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _saving ? null : _save,
                      icon: _saving
                          ? const SizedBox(
                              width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.download),
                      label: const Text('Guardar'),
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    ),
                  ),
                  if (widget.mission == null) const SizedBox(width: 8),
                  if (widget.mission == null)
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _sharingStory ? null : _shareStory,
                      icon: const Icon(Icons.add_circle_outline),
                      label: const Text('Historia'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        backgroundColor: widget.storyMode ? Ups.gold : null,
                        foregroundColor: Ups.navy,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _publish,
                      icon: Icon(widget.mission != null ? Icons.flag : Icons.send),
                      label: Text(widget.mission != null ? 'Completar misión' : 'Publicar'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({required this.image, required this.busy, this.onTap});

  final XFile? image;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AspectRatio(
        aspectRatio: 1,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (image == null)
              Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Ups.navy, Ups.lightBlue],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: const Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.add_a_photo_outlined, color: Ups.gold, size: 56),
                    SizedBox(height: 10),
                    Text('Toca para elegir una foto',
                        style: TextStyle(color: Ups.white, fontSize: 16, fontWeight: FontWeight.w700)),
                    SizedBox(height: 4),
                    Text('Galería o cámara',
                        style: TextStyle(color: Colors.white70, fontSize: 13)),
                  ],
                ),
              )
            else
              Image.file(File(image!.path), fit: BoxFit.cover),
            if (busy)
              Container(
                color: Ups.navy.withValues(alpha: 0.55),
                child: const Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircularProgressIndicator(color: Ups.gold),
                    SizedBox(height: 12),
                    Text('Aplicando tu filtro...',
                        style: TextStyle(color: Ups.white, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.filter, required this.selected, this.onTap});

  final FilterItem filter;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 74,
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: selected ? Ups.ring : null,
                color: selected ? null : Ups.line,
              ),
              child: CircleAvatar(
                radius: 28,
                backgroundColor: selected ? Ups.navy : Ups.surface,
                child: Icon(filterIcon(filter.code),
                    color: selected ? Ups.gold : Ups.navy, size: 26),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              filter.name.split(' (').first,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                color: Ups.navy,
              ),
            ),
            if (!filter.official)
              const Text('extra', style: TextStyle(fontSize: 9.5, color: Ups.grey)),
          ],
        ),
      ),
    );
  }
}

/// Control generado a partir del esquema del parámetro (slider, opciones o interruptor).
class _ParamControl extends StatelessWidget {
  const _ParamControl({
    required this.spec,
    required this.value,
    required this.onChanged,
    required this.enabled,
  });

  final ParamSpec spec;
  final dynamic value;
  final ValueChanged<dynamic> onChanged;
  final bool enabled;

  String get _label {
    final d = spec.description.isEmpty ? spec.name : spec.description;
    return d[0].toUpperCase() + d.substring(1);
  }

  @override
  Widget build(BuildContext context) {
    switch (spec.type) {
      case 'bool':
        return SwitchListTile(
          dense: true,
          title: Text(_label),
          value: value == true,
          onChanged: enabled ? onChanged : null,
        );
      case 'choice':
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_label, style: const TextStyle(fontSize: 13.5)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [
                  for (final c in spec.choices)
                    ChoiceChip(
                      label: Text(c),
                      selected: value?.toString() == c,
                      labelStyle: TextStyle(
                        color: value?.toString() == c ? Ups.white : Ups.navy,
                        fontWeight: FontWeight.w600,
                      ),
                      onSelected: enabled ? (_) => onChanged(c) : null,
                    ),
                ],
              ),
            ],
          ),
        );
      default:
        final min = spec.min ?? 0;
        final max = spec.max ?? 1;
        final isAuto = spec.hasAuto && value is num && value == spec.autoValue;
        final current = (value is num && !isAuto) ? value.toDouble().clamp(min, max) : min;
        final isInt = spec.type == 'int';
        final step = spec.odd ? 2 : 1;
        final divisions = isInt ? ((max - min) / step).round() : 100;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(_label, style: const TextStyle(fontSize: 13.5))),
                  if (spec.hasAuto) ...[
                    const Text('Auto', style: TextStyle(fontSize: 12, color: Ups.grey)),
                    Switch(
                      value: isAuto,
                      onChanged: enabled
                          ? (on) => onChanged(on ? spec.autoValue : (isInt ? min.round() : min))
                          : null,
                    ),
                  ] else
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Text(
                        isInt ? current.round().toString() : current.toStringAsFixed(2),
                        style: const TextStyle(fontWeight: FontWeight.w800, color: Ups.navy),
                      ),
                    ),
                ],
              ),
              if (!isAuto)
                Row(
                  children: [
                    Expanded(
                      child: Slider(
                        min: min,
                        max: max,
                        divisions: divisions > 0 ? divisions : null,
                        value: current.toDouble(),
                        onChanged: enabled
                            ? (v) => onChanged(isInt ? (v.round()) : double.parse(v.toStringAsFixed(2)))
                            : null,
                      ),
                    ),
                    if (spec.hasAuto)
                      SizedBox(
                        width: 44,
                        child: Text(
                          isInt ? current.round().toString() : current.toStringAsFixed(2),
                          style: const TextStyle(fontWeight: FontWeight.w800, color: Ups.navy),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        );
    }
  }
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox({required this.message, this.onRetry});
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF1F0),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFFFCCC7)),
        ),
        child: Row(
          children: [
            const Icon(Icons.error_outline, color: Colors.red),
            const SizedBox(width: 8),
            Expanded(child: Text(message, style: const TextStyle(color: Color(0xFFA8071A)))),
            if (onRetry != null) TextButton(onPressed: onRetry, child: const Text('Reintentar')),
          ],
        ),
      );
}
