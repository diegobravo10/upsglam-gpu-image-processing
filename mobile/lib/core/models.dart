Map<String, dynamic> asMap(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

DateTime? asDate(dynamic value) =>
    value == null ? null : DateTime.tryParse(value.toString());

class FilterItem {
  FilterItem({
    required this.code,
    required this.name,
    required this.category,
    required this.description,
    required this.official,
    required this.params,
    required this.sortOrder,
  });

  factory FilterItem.fromJson(dynamic json) {
    final m = asMap(json);
    return FilterItem(
      code: m['code']?.toString() ?? '',
      name: m['name']?.toString() ?? m['code']?.toString() ?? '',
      category: m['category']?.toString() ?? '',
      description: m['description']?.toString() ?? '',
      official: m['official'] == true,
      params: asMap(m['params']),
      sortOrder: (m['sortOrder'] as num?)?.toInt() ?? 0,
    );
  }

  final String code;
  final String name;
  final String category;
  final String description;
  final bool official;
  final Map<String, dynamic> params;
  final int sortOrder;
}

class Metrics {
  Metrics({
    this.width,
    this.height,
    this.block,
    this.grid,
    this.kernelLaunches,
    this.totalThreads,
    this.gpuTimeMs,
    this.h2dMs,
    this.d2hMs,
    this.launches,
    this.status,
  });

  factory Metrics.fromJson(dynamic json) {
    final m = asMap(json);
    return Metrics(
      width: (m['width'] as num?)?.toInt(),
      height: (m['height'] as num?)?.toInt(),
      block: m['block'],
      grid: m['grid'],
      kernelLaunches: (m['kernelLaunches'] as num?)?.toInt(),
      totalThreads: (m['totalThreads'] as num?)?.toInt(),
      gpuTimeMs: (m['gpuTimeMs'] as num?)?.toDouble(),
      h2dMs: (m['h2dMs'] as num?)?.toDouble(),
      d2hMs: (m['d2hMs'] as num?)?.toDouble(),
      launches: m['launches'],
      status: m['status']?.toString(),
    );
  }

  final int? width;
  final int? height;
  final dynamic block;
  final dynamic grid;
  final int? kernelLaunches;
  final int? totalThreads;
  final double? gpuTimeMs;
  final double? h2dMs;
  final double? d2hMs;
  final dynamic launches;
  final String? status;
}

class Processing {
  Processing({
    required this.id,
    required this.requestId,
    required this.filter,
    required this.status,
    this.filterName,
    this.params,
    this.originalPath,
    this.resultPath,
    this.metrics,
    this.timings,
    this.extra,
    this.error,
    this.originalUrl,
    this.resultUrl,
    this.createdAt,
    this.finishedAt,
  });

  factory Processing.fromJson(dynamic json) {
    final m = asMap(json);
    return Processing(
      id: m['id']?.toString() ?? '',
      requestId: m['requestId']?.toString() ?? '',
      filter: m['filter']?.toString() ?? '',
      status: m['status']?.toString() ?? 'QUEUED',
      filterName: m['filterName']?.toString(),
      params: m['params'],
      originalPath: m['originalPath']?.toString(),
      resultPath: m['resultPath']?.toString(),
      metrics: m['metrics'] == null ? null : Metrics.fromJson(m['metrics']),
      timings: m['timings'],
      extra: m['extra'],
      error: m['error'],
      originalUrl: m['originalUrl']?.toString(),
      resultUrl: m['resultUrl']?.toString(),
      createdAt: asDate(m['createdAt']),
      finishedAt: asDate(m['finishedAt']),
    );
  }

  final String id;
  final String requestId;
  final String filter;
  final String status;
  final String? filterName;
  final dynamic params;
  final String? originalPath;
  final String? resultPath;
  final Metrics? metrics;
  final dynamic timings;
  final dynamic extra;
  final dynamic error;
  final String? originalUrl;
  final String? resultUrl;
  final DateTime? createdAt;
  final DateTime? finishedAt;

  bool get isFinished => status == 'DONE';
  bool get isFailed => status == 'FAILED' || status == 'REJECTED';
}

class Author {
  Author({this.username, this.displayName, this.avatarUrl});

  factory Author.fromJson(dynamic json) {
    final m = asMap(json);
    return Author(
      username: m['username']?.toString(),
      displayName: m['displayName']?.toString(),
      avatarUrl: m['avatarUrl']?.toString(),
    );
  }

  final String? username;
  final String? displayName;
  final String? avatarUrl;

  String get label => displayName ?? username ?? 'Usuario';
}

class Post {
  Post({
    required this.id,
    required this.userId,
    required this.imageUrl,
    this.processingId,
    this.caption,
    this.imagePath,
    this.visibility,
    this.likeCount = 0,
    this.commentCount = 0,
    this.likedByMe = false,
    this.createdAt,
    this.author,
  });

  factory Post.fromJson(dynamic json) {
    final m = asMap(json);
    return Post(
      id: m['id']?.toString() ?? '',
      userId: m['userId']?.toString() ?? '',
      imageUrl: m['imageUrl']?.toString() ?? '',
      processingId: m['processingId']?.toString(),
      caption: m['caption']?.toString(),
      imagePath: m['imagePath']?.toString(),
      visibility: m['visibility']?.toString(),
      likeCount: (m['likeCount'] as num?)?.toInt() ?? 0,
      commentCount: (m['commentCount'] as num?)?.toInt() ?? 0,
      likedByMe: m['likedByMe'] == true,
      createdAt: asDate(m['createdAt']),
      author: m['author'] == null ? null : Author.fromJson(m['author']),
    );
  }

  final String id;
  final String userId;
  final String imageUrl;
  final String? processingId;
  final String? caption;
  final String? imagePath;
  final String? visibility;
  final int likeCount;
  final int commentCount;
  final bool likedByMe;
  final DateTime? createdAt;
  final Author? author;
}

class Comment {
  Comment({
    required this.id,
    required this.postId,
    required this.userId,
    required this.body,
    this.createdAt,
    this.author,
  });

  factory Comment.fromJson(dynamic json) {
    final m = asMap(json);
    return Comment(
      id: m['id']?.toString() ?? '',
      postId: m['postId']?.toString() ?? '',
      userId: m['userId']?.toString() ?? '',
      body: m['body']?.toString() ?? '',
      createdAt: asDate(m['createdAt']),
      author: m['author'] == null ? null : Author.fromJson(m['author']),
    );
  }

  final String id;
  final String postId;
  final String userId;
  final String body;
  final DateTime? createdAt;
  final Author? author;
}

class Profile {
  Profile({
    required this.id,
    this.username,
    this.displayName,
    this.avatarUrl,
    this.bio,
    this.createdAt,
  });

  factory Profile.fromJson(dynamic json) {
    final m = asMap(json);
    return Profile(
      id: m['id']?.toString() ?? '',
      username: m['username']?.toString(),
      displayName: m['displayName']?.toString(),
      avatarUrl: m['avatarUrl']?.toString(),
      bio: m['bio']?.toString(),
      createdAt: asDate(m['createdAt']),
    );
  }

  final String id;
  final String? username;
  final String? displayName;
  final String? avatarUrl;
  final String? bio;
  final DateTime? createdAt;
}
