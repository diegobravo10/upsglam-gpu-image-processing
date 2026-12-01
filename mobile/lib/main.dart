import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config/app_config.dart';
import 'core/state.dart';
import 'screens/auth_screen.dart';
import 'screens/home_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final config = await AppConfig.load();

  await Supabase.initialize(
    url: config.supabaseUrl.isEmpty
        ? 'https://placeholder.supabase.co'
        : config.supabaseUrl,
    publishableKey:
        config.supabaseAnonKey.isEmpty ? 'placeholder' : config.supabaseAnonKey,
    authOptions: const FlutterAuthClientOptions(
      authFlowType: AuthFlowType.pkce,
      autoRefreshToken: true,
    ),
  );

  runApp(
    ProviderScope(
      overrides: [
        configProvider.overrideWith((ref) => ConfigController(config)),
      ],
      child: const UpsGlamApp(),
    ),
  );
}

class UpsGlamApp extends ConsumerWidget {
  const UpsGlamApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(authProvider);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'UPSGlam',
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.deepPurple,
        brightness: Brightness.light,
      ),
      home: session == null ? const AuthScreen() : const HomeShell(),
    );
  }
}
