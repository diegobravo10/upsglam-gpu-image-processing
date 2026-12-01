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
    final form = FormData.fromMap(<String, dynamic>{
      'image': MultipartFile.fromFile(image.path, filename: image.name),
      'filter': filter,
      if (params != null && params.trim().isNotEmpty) 'params': params,
      if (outputFormat != null) 'output_format': outputFormat,
    });
    return Processing.fromJson(await _send('/api/process', method: 'POST', body: form));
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
  }) async {
    return Post.fromJson(await _send(
      '/api/posts',
      method: 'POST',
      body: <String, dynamic>{
        'processingId': processingId,
        if (caption != null) 'caption': caption,
        'visibility': visibility,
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
}
