import 'package:dio/dio.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide MultipartFile;

import '../config/app_config.dart';
import 'models.dart';

class ApiException implements Exception {
  const ApiException(this.statusCode, this.code, this.message);

  final int? statusCode;
  final String code;
  final String message;

  @override
  String toString() => message;
}

class ApiClient {
  ApiClient(this._dio, this._config, this._supabase);

  final Dio _dio;
  final AppConfig _config;
  final SupabaseClient _supabase;

  Map<String, String> _headers() {
    final token = _supabase.auth.currentSession?.accessToken;
    return <String, String>{
      'Accept': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  Future<dynamic> _send(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? query,
    Object? body,
  }) async {
    _dio.options.baseUrl = _config.apiBaseUrl;
    try {
      final response = await _dio.request<dynamic>(
        path,
        queryParameters: query,
        data: body,
        options: Options(method: method, headers: _headers()),
      );
      return response.data;
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  ApiException _mapError(DioException e) {
    final data = e.response?.data;
    if (data is Map) {
      return ApiException(
        e.response?.statusCode,
        data['error']?.toString() ?? 'ERROR',
        data['message']?.toString() ?? e.message ?? 'Error del servidor',
      );
    }
    return ApiException(
      e.response?.statusCode,
      'NETWORK_ERROR',
      e.message ?? 'No se pudo conectar con el servidor',
    );
  }

  Future<List<FilterItem>> filters() async {
    final data = await _send('/api/filters');
    return (data as List<dynamic>? ?? const <dynamic>[])
        .map((e) => FilterItem.fromJson(e))
        .toList();
  }

  Future<Processing> process({
    required XFile image,
    required String filter,
    String? params,
    String? outputFormat,
  }) async {
    // fromFile es asíncrono: sin await se enviaba un Future en lugar del archivo.
    final lower = image.name.toLowerCase();
    final subtype = lower.endsWith('.png')
        ? 'png'
        : lower.endsWith('.webp')
            ? 'webp'
            : 'jpeg';
    final file = await MultipartFile.fromFile(
      image.path,
      filename: image.name,
      contentType: DioMediaType('image', subtype),
    );
    final form = FormData.fromMap(<String, dynamic>{
      'image': file,
      'filter': filter,
      if (params != null && params.trim().isNotEmpty) 'params': params,
      // el backend solo acepta 'png' o 'jpeg'
      if (outputFormat != null) 'output_format': outputFormat == 'jpg' ? 'jpeg' : outputFormat,
    });
    return Processing.fromJson(await _send('/api/process', method: 'POST', body: form));
  }

  /// Descarga una imagen (URL firmada de Supabase Storage) para guardarla en la galería.
  Future<List<int>> downloadBytes(String url) async {
    try {
      final r = await Dio().get<List<int>>(url,
          options: Options(responseType: ResponseType.bytes));
      return r.data ?? const <int>[];
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  Future<Processing> request(String id) async =>
      Processing.fromJson(await _send('/api/requests/$id'));

  Future<List<Processing>> history({int limit = 20, int offset = 0}) async {
    final data = await _send(
      '/api/me/history',
      query: <String, dynamic>{'limit': limit, 'offset': offset},
    );
    return (data as List<dynamic>? ?? const <dynamic>[])
        .map((e) => Processing.fromJson(e))
        .toList();
  }

  Future<Profile> me() async => Profile.fromJson(await _send('/api/me'));

  Future<Profile> updateMe(Map<String, dynamic> body) async =>
      Profile.fromJson(await _send('/api/me', method: 'PATCH', body: body));

  Future<List<Post>> feed({int limit = 20, int offset = 0}) async {
    final data = await _send(
      '/api/feed',
      query: <String, dynamic>{'limit': limit, 'offset': offset},
    );
    return (data as List<dynamic>? ?? const <dynamic>[])
        .map((e) => Post.fromJson(e))
        .toList();
  }

  Future<Post> post(String id) async =>
      Post.fromJson(await _send('/api/posts/$id'));

  Future<List<Post>> postsByUser(String id) async {
    final data = await _send('/api/users/$id/posts');
    return (data as List<dynamic>? ?? const <dynamic>[])
        .map((e) => Post.fromJson(e))
        .toList();
  }

  Future<Post> createPost({
    required String processingId,
    String? caption,
    String visibility = 'public',
    String? missionId,
  }) async {
    return Post.fromJson(await _send(
      '/api/posts',
      method: 'POST',
      body: <String, dynamic>{
        'processingId': processingId,
        if (caption != null) 'caption': caption,
        'visibility': visibility,
        if (missionId != null) 'missionId': missionId,
      },
    ));
  }

  Future<void> deletePost(String id) =>
      _send('/api/posts/$id', method: 'DELETE');

  Future<void> like(String id) =>
      _send('/api/posts/$id/likes', method: 'POST');

  Future<void> unlike(String id) =>
      _send('/api/posts/$id/likes', method: 'DELETE');

  Future<List<Comment>> comments(String postId) async {
    final data = await _send('/api/posts/$postId/comments');
    return (data as List<dynamic>? ?? const <dynamic>[])
        .map((e) => Comment.fromJson(e))
        .toList();
  }

  Future<Comment> addComment(String postId, String body) async =>
      Comment.fromJson(await _send(
        '/api/posts/$postId/comments',
        method: 'POST',
        body: <String, dynamic>{'body': body},
      ));

  Future<void> deleteComment(String id) =>
      _send('/api/comments/$id', method: 'DELETE');

  // ------------------------------------------------------------------ social
  List<T> _list<T>(dynamic data, T Function(dynamic) f) =>
      (data as List<dynamic>? ?? const <dynamic>[]).map(f).toList();

  Future<List<Post>> explore({int limit = 30}) async =>
      _list(await _send('/api/explore', query: {'limit': limit}), Post.fromJson);

  Future<List<Post>> saved() async => _list(await _send('/api/me/saved'), Post.fromJson);

  Future<void> save(String postId) => _send('/api/posts/$postId/save', method: 'POST');

  Future<void> unsave(String postId) => _send('/api/posts/$postId/save', method: 'DELETE');

  Future<List<UserSummary>> searchUsers(String q) async =>
      _list(await _send('/api/users/search', query: {'q': q}), UserSummary.fromJson);

  Future<UserProfile> user(String id) async => UserProfile.fromJson(await _send('/api/users/$id'));

  Future<UserProfile> follow(String id) async =>
      UserProfile.fromJson(await _send('/api/users/$id/follow', method: 'POST'));

  Future<UserProfile> unfollow(String id) async =>
      UserProfile.fromJson(await _send('/api/users/$id/follow', method: 'DELETE'));

  Future<List<UserSummary>> followers(String id) async =>
      _list(await _send('/api/users/$id/followers'), UserSummary.fromJson);

  Future<List<UserSummary>> following(String id) async =>
      _list(await _send('/api/users/$id/following'), UserSummary.fromJson);

  Future<List<Activity>> activity() async => _list(await _send('/api/me/activity'), Activity.fromJson);

  Future<List<StoryGroup>> stories() async => _list(await _send('/api/stories'), StoryGroup.fromJson);

  Future<void> createStory(String processingId) =>
      _send('/api/stories', method: 'POST', body: {'processingId': processingId});

  Future<void> viewStory(String id) => _send('/api/stories/$id/view', method: 'POST');

  Future<void> deleteStory(String id) => _send('/api/stories/$id', method: 'DELETE');

  Future<List<Chat>> chats() async => _list(await _send('/api/chats'), Chat.fromJson);

  Future<Chat> openChat(String userId) async =>
      Chat.fromJson(await _send('/api/chats', method: 'POST', body: {'userId': userId}));

  Future<List<Message>> messages(String chatId) async =>
      _list(await _send('/api/chats/$chatId/messages'), Message.fromJson);

  Future<Message> sendMessage(String chatId, {String? body, String? postId}) async =>
      Message.fromJson(await _send('/api/chats/$chatId/messages', method: 'POST', body: {
        if (body != null) 'body': body,
        if (postId != null) 'postId': postId,
      }));

  Future<void> markChatRead(String chatId) => _send('/api/chats/$chatId/read', method: 'POST');

  // ------------------------------------------------------------------ misiones
  Future<MissionBoard> missions() async => MissionBoard.fromJson(await _send('/api/missions'));

  Future<Mission> participate(String missionId) async =>
      Mission.fromJson(await _send('/api/missions/$missionId/participate', method: 'POST'));
}
