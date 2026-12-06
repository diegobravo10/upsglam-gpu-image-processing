import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/state.dart';
import '../theme/ups_theme.dart';
import 'history_screen.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late final TextEditingController _apiUrl;

  @override
  void initState() {
    super.initState();
    _apiUrl = TextEditingController(text: ref.read(configProvider).apiBaseUrl);
  }

  @override
  void dispose() {
    _apiUrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    await ref.read(configProvider.notifier).setApiUrl(_apiUrl.text);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('URL de la API guardada')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(configProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Ajustes')),
      body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Servidor backend', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
                TextField(
                  controller: _apiUrl,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'URL de la API',
                    hintText: 'http://192.168.1.10:8080',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Por defecto: https://upsglam.bravoserver.fun (funciona desde cualquier red). '
                  'Para pruebas locales: http://10.0.2.2:8080 en el emulador.',
                  style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                ),
                const SizedBox(height: 12),
                FilledButton(onPressed: _save, child: const Text('Guardar')),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Supabase', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                Text('URL: ${config.supabaseUrl.isEmpty ? '(no configurada)' : config.supabaseUrl}'),
                const SizedBox(height: 4),
                Text(
                  'SUPABASE_URL y SUPABASE_ANON_KEY se fijan al compilar con '
                  '--dart-define; para cambiarlas hay que recompilar la APK.',
                  style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: const Icon(Icons.history, color: Ups.navy),
            title: const Text('Mis procesamientos'),
            subtitle: const Text('Estado de cada foto procesada y detalles técnicos'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => const HistoryScreen())),
          ),
        ),
        const SizedBox(height: 20),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.red,
            minimumSize: const Size.fromHeight(48),
          ),
          onPressed: () {
            Navigator.of(context).popUntil((r) => r.isFirst);
            ref.read(tabProvider.notifier).state = 0;
            Supabase.instance.client.auth.signOut();
          },
          icon: const Icon(Icons.logout),
          label: const Text('Cerrar sesión'),
        ),
        const SizedBox(height: 24),
        const Center(child: UpsLogo(size: 20)),
        const SizedBox(height: 4),
        const Center(
          child: Text('Computación Paralela · UPS',
              style: TextStyle(color: Ups.grey, fontSize: 12)),
        ),
      ],
    ),
    );
  }
}
