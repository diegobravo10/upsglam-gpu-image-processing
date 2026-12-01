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

/// Publicaciones del usuario autenticado (cuadrícula del perfil).
final myPostsProvider = FutureProvider<List<Post>>((ref) {
  final id = ref.watch(authProvider)?.user.id;
  if (id == null) return Future.value(const <Post>[]);
  return ref.watch(apiProvider).postsByUser(id);
});

/// Pestaña activa: 0 inicio · 1 mensajes · 2 buscar · 3 misiones · 4 perfil.
final tabProvider = StateProvider<int>((ref) => 0);

/// Filtro preseleccionado al abrir "Crear" (reservado para accesos directos).
final selectedFilterProvider = StateProvider<String?>((ref) => null);

/// Id del usuario autenticado.
final myIdProvider = Provider<String?>((ref) => ref.watch(authProvider)?.user.id);

// ------------------------------------------------------------------ social
final missionsProvider = FutureProvider<MissionBoard>((ref) => ref.watch(apiProvider).missions());

final exploreProvider = FutureProvider<List<Post>>((ref) => ref.watch(apiProvider).explore());

final savedProvider = FutureProvider<List<Post>>((ref) => ref.watch(apiProvider).saved());

final storiesProvider = FutureProvider<List<StoryGroup>>((ref) => ref.watch(apiProvider).stories());

final activityProvider = FutureProvider<List<Activity>>((ref) => ref.watch(apiProvider).activity());

final chatsProvider = FutureProvider<List<Chat>>((ref) => ref.watch(apiProvider).chats());

final messagesProvider = FutureProvider.family<List<Message>, String>(
  (ref, chatId) => ref.watch(apiProvider).messages(chatId),
);

final userProfileProvider = FutureProvider.family<UserProfile, String>(
  (ref, id) => ref.watch(apiProvider).user(id),
);

final userPostsProvider = FutureProvider.family<List<Post>, String>(
  (ref, id) => ref.watch(apiProvider).postsByUser(id),
);

final userSearchProvider = FutureProvider.family<List<UserSummary>, String>(
  (ref, q) => ref.watch(apiProvider).searchUsers(q),
);

/// Cantidad de chats con mensajes sin leer (punto en el ícono de mensajes).
final unreadChatsProvider = Provider<int>((ref) {
  final chats = ref.watch(chatsProvider).valueOrNull ?? const <Chat>[];
  return chats.where((c) => c.unread).length;
});

/// Refresca todo lo relacionado con seguir/dejar de seguir.
void invalidateSocial(WidgetRef ref) {
  ref.invalidate(feedProvider);
  ref.invalidate(storiesProvider);
  ref.invalidate(userProfileProvider);
  ref.invalidate(userSearchProvider);
  ref.invalidate(exploreProvider);
}

/// Una sola suscripción Realtime mientras la app está abierta: publicaciones, likes,
/// comentarios, seguidores, historias y mensajes (RLS limita los mensajes a mis chats).
final realtimeProvider = Provider<bool>((ref) {
  final client = ref.watch(supabaseProvider);
  final channel = client.channel('upsglam-stream');
  void on(String table, void Function() action) => channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: table,
        callback: (_) => action(),
      );
  on('posts', () {
    ref.invalidate(feedProvider);
    ref.invalidate(exploreProvider);
  });
  on('comments', () {
    ref.invalidate(commentsProvider);
    ref.invalidate(feedProvider);
    ref.invalidate(postProvider);
    ref.invalidate(activityProvider);
  });
  on('likes', () {
    ref.invalidate(feedProvider);
    ref.invalidate(postProvider);
    ref.invalidate(myPostsProvider);
    ref.invalidate(activityProvider);
  });
  on('follows', () {
    ref.invalidate(userProfileProvider);
    ref.invalidate(activityProvider);
    ref.invalidate(feedProvider);
    ref.invalidate(storiesProvider);
  });
  on('stories', () => ref.invalidate(storiesProvider));
  on('messages', () {
    ref.invalidate(chatsProvider);
    ref.invalidate(messagesProvider);
  });
  channel.subscribe();
  ref.onDispose(() => client.removeChannel(channel));
  return true;
});
