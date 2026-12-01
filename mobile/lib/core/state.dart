import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import 'api_client.dart';
import 'models.dart';

class ConfigController extends StateNotifier<AppConfig> {
  ConfigController(super.state);

  Future<void> setApiUrl(String url) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('api_url', trimmed);
    state = state.copyWith(apiBaseUrl: trimmed);
  }
}

final configProvider = StateNotifierProvider<ConfigController, AppConfig>(
  (ref) => ConfigController(
    const AppConfig(
      apiBaseUrl: AppConfig.defaultApiUrl,
      supabaseUrl: '',
      supabaseAnonKey: '',
    ),
  ),
);

final supabaseProvider = Provider<SupabaseClient>(
  (ref) => Supabase.instance.client,
);

final apiProvider = Provider<ApiClient>((ref) {
  return ApiClient(DioFactory.create(), ref.watch(configProvider), ref.watch(supabaseProvider));
});

class DioFactory {
  static Dio create() => Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 90),
          sendTimeout: const Duration(seconds: 60),
        ),
      );
}

class AuthController extends StateNotifier<Session?> {
  AuthController(this._client) : super(_client.auth.currentSession) {
    _subscription = _client.auth.onAuthStateChange.listen(
      (data) => state = data.session,
    );
  }

  final SupabaseClient _client;
  late final StreamSubscription<AuthState> _subscription;

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}

final authProvider =
    StateNotifierProvider<AuthController, Session?>((ref) => AuthController(ref.watch(supabaseProvider)));

typedef FeedQuery = ({int limit, int offset});

final feedProvider = FutureProvider.family<List<Post>, FeedQuery>((ref, query) {
  return ref.watch(apiProvider).feed(limit: query.limit, offset: query.offset);
});

final postProvider = FutureProvider.family<Post, String>(
  (ref, id) => ref.watch(apiProvider).post(id),
);

final commentsProvider = FutureProvider.family<List<Comment>, String>(
  (ref, postId) => ref.watch(apiProvider).comments(postId),
);

final filtersProvider = FutureProvider<List<FilterItem>>(
  (ref) => ref.watch(apiProvider).filters(),
);

final historyProvider = FutureProvider<List<Processing>>(
  (ref) => ref.watch(apiProvider).history(limit: 50),
);

final profileProvider = FutureProvider<Profile>(
  (ref) => ref.watch(apiProvider).me(),
);

/// Suscripción única a los cambios de `posts`, `comments` y `likes`.
/// Se observa desde [HomeShell] para que permanecemos activa mientras la app esté abierta.
final realtimeProvider = Provider<bool>((ref) {
  final client = ref.watch(supabaseProvider);
  final channel = client.channel('upsglam-stream');
  channel
    ..onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: 'posts',
      callback: (_) => ref.invalidate(feedProvider),
    )
    ..onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: 'comments',
      callback: (_) {
        ref.invalidate(commentsProvider);
        ref.invalidate(feedProvider);
      },
    )
    ..onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: 'likes',
      callback: (_) => ref.invalidate(feedProvider),
    )
    ..subscribe();
  ref.onDispose(() => client.removeChannel(channel));
  return true;
});
