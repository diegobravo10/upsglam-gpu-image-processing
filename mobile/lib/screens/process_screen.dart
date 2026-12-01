import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../core/api_client.dart';
import '../core/models.dart';
import '../core/state.dart';

class ProcessScreen extends ConsumerStatefulWidget {
  const ProcessScreen({super.key});

  @override
  ConsumerState<ProcessScreen> createState() => _ProcessScreenState();
}

class _ProcessScreenState extends ConsumerState<ProcessScreen> {
  XFile? _image;
  String? _filter;
  final _params = TextEditingController();
  String _format = 'png';
  bool _busy = false;
  Processing? _result;
  String? _error;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _params.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
      maxWidth: 2048,
      maxHeight: 2048,
    );
    if (file != null && mounted) {
      setState(() {
        _image = file;
        _result = null;
        _error = null;
      });
    }
  }

  void _poll(String requestId) {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 2), (timer) async {
      try {
        final processing = await ref.read(apiProvider).request(requestId);
        if (!mounted) return;
        setState(() => _result = processing);
        if (processing.isFinished || processing.isFailed) {
          timer.cancel();
          setState(() => _busy = false);
        }
      } on ApiException catch (e) {
        timer.cancel();
        if (mounted) {
          setState(() {
            _busy = false;
            _error = e.message;
          });
        }
      }
    });
  }

  Future<void> _submit() async {
    if (_image == null || _filter == null) {
      setState(() => _error = 'Selecciona una imagen y un filtro');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _result = null;
    });
    try {
      final processing = await ref.read(apiProvider).process(
            image: _image!,
            filter: _filter!,
            params: _params.text,
            outputFormat: _format,
          );
      if (!mounted) return;
      setState(() => _result = processing);
      if (processing.isFinished || processing.isFailed) {
        setState(() => _busy = false);
      } else {
        _poll(processing.requestId);
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  Future<void> _publish() async {
    final processing = _result;
    if (processing == null || !processing.isFinished) return;
    final caption = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Publicar resultado'),
        content: TextField(
          controller: caption,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Descripción (opcional)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Publicar'),
          ),
        ],
      ),
    );
    if (result != true || !mounted) return;
    try {
      await ref.read(apiProvider).createPost(
            processingId: processing.id,
            caption: caption.text.trim().isEmpty ? null : caption.text.trim(),
          );
      ref.invalidate(feedProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Publicado en el feed')),
        );
      }
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final filters = ref.watch(filtersProvider);
    final metrics = _result?.metrics;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.image_outlined),
              title: Text(_image == null ? 'Sin imagen seleccionada' : _image!.name),
              subtitle: const Text('Selecciona una imagen de la galería'),
              trailing: TextButton(onPressed: _pick, child: const Text('Elegir')),
            ),
          ),
          if (_image != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.file(
                _imageFile(),
                height: 180,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox(
                  height: 180,
                  child: Center(child: Icon(Icons.broken_image)),
                ),
              ),
            ),
          const SizedBox(height: 16),
          filters.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => Text('Error al cargar filtros: $error'),
            data: (list) => DropdownButtonFormField<String>(
              value: _filter,
              decoration: const InputDecoration(
                labelText: 'Filtro',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final f in list)
                  DropdownMenuItem<String>(
                    value: f.code,
                    child: Text('${f.name}${f.official ? '' : ' (extra)'}'),
                  ),
              ],
              onChanged: (value) => setState(() => _filter = value),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _params,
            decoration: const InputDecoration(
              labelText: 'Parámetros (JSON opcional)',
              hintText: '{}',
              border: OutlineInputBorder(),
            ),
            maxLines: 2,
          ),
          const SizedBox(height: 16),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'png', label: Text('PNG')),
              ButtonSegment(value: 'jpg', label: Text('JPG')),
            ],
            selected: {_format},
            onSelectionChanged: (values) => setState(() => _format = values.first),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _busy ? null : _submit,
            icon: _busy
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.auto_fix_high),
            label: Text(_busy ? 'Procesando...' : 'Procesar imagen'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          if (_result != null) ...[
            const SizedBox(height: 20),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        _StatusChip(status: _result!.status),
                        const Spacer(),
                        Text(_result!.filterName ?? _result!.filter),
                      ],
                    ),
                    if (metrics != null && metrics.gpuTimeMs != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'GPU ${metrics.gpuTimeMs!.toStringAsFixed(2)} ms · '
                          '${metrics.kernelLaunches ?? '-'} kernels · '
                          '${metrics.totalThreads ?? '-'} hilos',
                        ),
                      ),
                    if (_result!.resultUrl != null) ...[
                      const SizedBox(height: 12),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: CachedNetworkImage(
                          imageUrl: _result!.resultUrl!,
                          placeholder: (_, __) => const SizedBox(
                            height: 180,
                            child: Center(child: CircularProgressIndicator()),
                          ),
                          errorWidget: (_, __, ___) => const Icon(Icons.broken_image),
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.tonalIcon(
                        onPressed: _publish,
                        icon: const Icon(Icons.send),
                        label: const Text('Publicar en el feed'),
                      ),
                    ],
                    if (_result!.error != null)
                      Text(
                        'Error: ${_result!.error}',
                        style: TextStyle(color: Theme.of(context).colorScheme.error),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  File _imageFile() => File(_image!.path);
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      'DONE' => Colors.green,
      'FAILED' => Colors.red,
      'REJECTED' => Colors.orange,
      _ => Colors.blue,
    };
    return Chip(
      label: Text(status, style: const TextStyle(color: Colors.white)),
      backgroundColor: color,
    );
  }
}
