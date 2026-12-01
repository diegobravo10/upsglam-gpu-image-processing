Map<String, dynamic> asMap(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

DateTime? asDate(dynamic value) =>
    value == null ? null : DateTime.tryParse(value.toString());

List<int>? asIntList(dynamic value) =>
    value is List ? value.map((e) => (e as num).toInt()).toList() : null;

/// Descripción de un parámetro del filtro (viene de `filters.params_schema`).
class ParamSpec {
  ParamSpec({
    required this.name,
    required this.type,
    required this.defaultValue,
    this.description = '',
    this.min,
    this.max,
    this.choices = const [],
    this.odd = false,
    this.autoValue,
  });

  factory ParamSpec.fromJson(dynamic json) {
    final m = asMap(json);
    return ParamSpec(
      name: m['name']?.toString() ?? '',
      type: m['type']?.toString() ?? 'float',
      defaultValue: m['default'],
      description: m['description']?.toString() ?? '',
      min: (m['min'] as num?)?.toDouble(),
      max: (m['max'] as num?)?.toDouble(),
      choices: (m['choices'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      odd: m['odd'] == true,
      autoValue: m['auto_value'] as num?,
    );
  }

  final String name;
  final String type; // int | float | choice | bool
  final dynamic defaultValue;
  final String description;
  final double? min;
  final double? max;
  final List<String> choices;
  final bool odd;
  final num? autoValue;

  bool get hasAuto => autoValue != null;
}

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
    final raw = m['params'];
    return FilterItem(
      code: m['code']?.toString() ?? '',
      name: m['name']?.toString() ?? m['code']?.toString() ?? '',
      category: m['category']?.toString() ?? '',
      description: m['description']?.toString() ?? '',
      official: m['official'] == true,
      params: raw is List ? raw.map(ParamSpec.fromJson).toList() : const [],
      sortOrder: (m['sortOrder'] as num?)?.toInt() ?? 0,
    );
  }

  final String code;
  final String name;
  final String category;
  final String description;
  final bool official;
  final List<ParamSpec> params;
  final int sortOrder;
}

/// Un lanzamiento de kernel CUDA.
class KernelLaunch {
  KernelLaunch({required this.kernel, this.timeMs, this.threads, this.grid, this.block});

  factory KernelLaunch.fromJson(dynamic json) {
    final m = asMap(json);
    return KernelLaunch(
      kernel: m['kernel']?.toString() ?? '?',
      timeMs: (m['time_ms'] as num?)?.toDouble() ?? (m['timeMs'] as num?)?.toDouble(),
      threads: (m['threads'] as num?)?.toInt(),
      grid: asIntList(m['grid']),
      block: asIntList(m['block']),
    );
  }

  final String kernel;
  final double? timeMs;
  final int? threads;
  final List<int>? grid;
  final List<int>? block;
}

/// "Huella GPU": cómo se procesó una imagen en la GPU.
class GpuTrace {
  GpuTrace({
    this.filter,
    this.filterName,
    this.width,
    this.height,
    this.block,
    this.grid,
    this.kernelLaunches,
    this.totalThreads,
    this.gpuTimeMs,
    this.h2dMs,
    this.d2hMs,
    this.launches = const [],
  });

  factory GpuTrace.fromJson(dynamic json, {String? filter, String? filterName}) {
    final m = asMap(json);
    final l = m['launches'];
    return GpuTrace(
      filter: m['filter']?.toString() ?? filter,
      filterName: m['filterName']?.toString() ?? filterName,
      width: (m['width'] as num?)?.toInt(),
      height: (m['height'] as num?)?.toInt(),
      block: asIntList(m['block']),
      grid: asIntList(m['grid']),
      kernelLaunches: (m['kernelLaunches'] as num?)?.toInt(),
      totalThreads: (m['totalThreads'] as num?)?.toInt(),
      gpuTimeMs: (m['gpuTimeMs'] as num?)?.toDouble(),
      h2dMs: (m['h2dMs'] as num?)?.toDouble(),
      d2hMs: (m['d2hMs'] as num?)?.toDouble(),
      launches: l is List ? l.map(KernelLaunch.fromJson).toList() : const [],
    );
  }

  final String? filter;
  final String? filterName;
  final int? width;
  final int? height;
  final List<int>? block;
  final List<int>? grid;
  final int? kernelLaunches;
  final int? totalThreads;
  final double? gpuTimeMs;
  final double? h2dMs;
  final double? d2hMs;
  final List<KernelLaunch> launches;

  bool get hasMetrics => gpuTimeMs != null;
  double? get aspect =>
      (width != null && height != null && height! > 0) ? width! / height! : null;
  int? get pixels => (width != null && height != null) ? width! * height! : null;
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
    this.gpu,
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
    final filter = m['filter']?.toString() ?? '';
    final filterName = m['filterName']?.toString();
    return Processing(
      id: m['id']?.toString() ?? '',
      requestId: m['requestId']?.toString() ?? '',
      filter: filter,
      status: m['status']?.toString() ?? 'QUEUED',
      filterName: filterName,
      params: m['params'],
      originalPath: m['originalPath']?.toString(),
      resultPath: m['resultPath']?.toString(),
      gpu: m['metrics'] == null
          ? null
          : GpuTrace.fromJson(m['metrics'], filter: filter, filterName: filterName),
      timings: asMap(m['timings']),
      extra: m['extra'],
      error: m['error'],
      originalUrl: _url(m['originalUrl']),
      resultUrl: _url(m['resultUrl']),
      createdAt: asDate(m['createdAt']),
      finishedAt: asDate(m['finishedAt']),
    );
  }

  static String? _url(dynamic v) {
    final s = v?.toString();
    return (s == null || s.isEmpty) ? null : s;
  }

  final String id;
  final String requestId;
  final String filter;
  final String status;
  final String? filterName;
  final dynamic params;
  final String? originalPath;
  final String? resultPath;
  final GpuTrace? gpu;
  final Map<String, dynamic>? timings;
  final dynamic extra;
  final dynamic error;
  final String? originalUrl;
  final String? resultUrl;
  final DateTime? createdAt;
  final DateTime? finishedAt;

  bool get isFinished => status == 'DONE';
  bool get isFailed => status == 'FAILED' || status == 'REJECTED';

  String get errorMessage {
    final e = asMap(error);
    return e['message']?.toString() ?? error?.toString() ?? 'Error desconocido';
  }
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
  String get handle => username ?? displayName ?? 'usuario';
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
    this.savedByMe = false,
    this.followingAuthor = false,
    this.createdAt,
    this.author,
    this.gpu,
    this.mission,
    this.reward,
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
      savedByMe: m['savedByMe'] == true,
      followingAuthor: m['followingAuthor'] == true,
      createdAt: asDate(m['createdAt']),
      author: m['author'] == null ? null : Author.fromJson(m['author']),
      gpu: m['gpu'] == null ? null : GpuTrace.fromJson(m['gpu']),
      mission: m['mission'] == null ? null : MissionTag.fromJson(m['mission']),
      reward: m['reward'] == null ? null : MissionReward.fromJson(m['reward']),
    );
  }

  Post copyWith({bool? likedByMe, int? likeCount, bool? savedByMe, bool? followingAuthor}) => Post(
        id: id,
        userId: userId,
        imageUrl: imageUrl,
        processingId: processingId,
        caption: caption,
        imagePath: imagePath,
        visibility: visibility,
        likeCount: likeCount ?? this.likeCount,
        commentCount: commentCount,
        likedByMe: likedByMe ?? this.likedByMe,
        savedByMe: savedByMe ?? this.savedByMe,
        followingAuthor: followingAuthor ?? this.followingAuthor,
        createdAt: createdAt,
        author: author,
        gpu: gpu,
        mission: mission,
      );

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
  final bool savedByMe;
  final bool followingAuthor;
  final DateTime? createdAt;
  final Author? author;
  final GpuTrace? gpu;
  final MissionTag? mission;

  /// Solo al publicar con una misión: XP ganado y nivel.
  final MissionReward? reward;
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

// =============================================================================
// Social: personas, seguidores, actividad, historias y chats
// =============================================================================
class UserSummary {
  UserSummary({required this.id, this.username, this.displayName, this.avatarUrl, this.followedByMe = false});

  factory UserSummary.fromJson(dynamic json) {
    final m = asMap(json);
    return UserSummary(
      id: m['id']?.toString() ?? '',
      username: m['username']?.toString(),
      displayName: m['displayName']?.toString(),
      avatarUrl: m['avatarUrl']?.toString(),
      followedByMe: m['followedByMe'] == true,
    );
  }

  final String id;
  final String? username;
  final String? displayName;
  final String? avatarUrl;
  final bool followedByMe;

  String get handle => username ?? displayName ?? 'usuario';
  String get label => displayName ?? username ?? 'Usuario';
}

class UserProfile {
  UserProfile({
    required this.id,
    this.username,
    this.displayName,
    this.avatarUrl,
    this.bio,
    this.posts = 0,
    this.followers = 0,
    this.following = 0,
    this.followedByMe = false,
    this.followsMe = false,
    this.me = false,
    this.level,
  });

  factory UserProfile.fromJson(dynamic json) {
    final m = asMap(json);
    return UserProfile(
      id: m['id']?.toString() ?? '',
      username: m['username']?.toString(),
      displayName: m['displayName']?.toString(),
      avatarUrl: m['avatarUrl']?.toString(),
      bio: m['bio']?.toString(),
      posts: (m['posts'] as num?)?.toInt() ?? 0,
      followers: (m['followers'] as num?)?.toInt() ?? 0,
      following: (m['following'] as num?)?.toInt() ?? 0,
      followedByMe: m['followedByMe'] == true,
      followsMe: m['followsMe'] == true,
      me: m['me'] == true,
      level: m['level'] == null ? null : Level.fromJson(m['level']),
    );
  }

  final String id;
  final String? username;
  final String? displayName;
  final String? avatarUrl;
  final String? bio;
  final int posts;
  final int followers;
  final int following;
  final bool followedByMe;
  final bool followsMe;
  final bool me;
  final Level? level;

  String get handle => username ?? 'usuario';
  String get label => displayName ?? username ?? 'Usuario';
}

class Activity {
  Activity({required this.type, required this.actor, this.postId, this.postImageUrl, this.text, this.createdAt});

  factory Activity.fromJson(dynamic json) {
    final m = asMap(json);
    return Activity(
      type: m['type']?.toString() ?? '',
      actor: UserSummary.fromJson(m['actor']),
      postId: m['postId']?.toString(),
      postImageUrl: m['postImageUrl']?.toString(),
      text: m['text']?.toString(),
      createdAt: asDate(m['createdAt']),
    );
  }

  final String type; // like | comment | follow
  final UserSummary actor;
  final String? postId;
  final String? postImageUrl;
  final String? text;
  final DateTime? createdAt;
}

class Story {
  Story({required this.id, required this.imageUrl, this.createdAt, this.seen = false, this.views = 0, this.gpu});

  factory Story.fromJson(dynamic json) {
    final m = asMap(json);
    return Story(
      id: m['id']?.toString() ?? '',
      imageUrl: m['imageUrl']?.toString() ?? '',
      createdAt: asDate(m['createdAt']),
      seen: m['seen'] == true,
      views: (m['views'] as num?)?.toInt() ?? 0,
      gpu: m['gpu'] == null ? null : GpuTrace.fromJson(m['gpu']),
    );
  }

  final String id;
  final String imageUrl;
  final DateTime? createdAt;
  final bool seen;
  final int views;
  final GpuTrace? gpu;
}

class StoryGroup {
  StoryGroup({required this.user, required this.me, required this.allSeen, required this.stories});

  factory StoryGroup.fromJson(dynamic json) {
    final m = asMap(json);
    return StoryGroup(
      user: UserSummary.fromJson(m['user']),
      me: m['me'] == true,
      allSeen: m['allSeen'] == true,
      stories: (m['stories'] as List? ?? const []).map(Story.fromJson).toList(),
    );
  }

  final UserSummary user;
  final bool me;
  final bool allSeen;
  final List<Story> stories;
}

class Chat {
  Chat({required this.id, required this.other, this.lastMessage, this.lastSenderId, this.lastMessageAt, this.unread = false});

  factory Chat.fromJson(dynamic json) {
    final m = asMap(json);
    return Chat(
      id: m['id']?.toString() ?? '',
      other: UserSummary.fromJson(m['other']),
      lastMessage: m['lastMessage']?.toString(),
      lastSenderId: m['lastSenderId']?.toString(),
      lastMessageAt: asDate(m['lastMessageAt']),
      unread: m['unread'] == true,
    );
  }

  final String id;
  final UserSummary other;
  final String? lastMessage;
  final String? lastSenderId;
  final DateTime? lastMessageAt;
  final bool unread;
}

class SharedPost {
  SharedPost({required this.id, this.imageUrl, this.authorUsername, this.caption});

  factory SharedPost.fromJson(dynamic json) {
    final m = asMap(json);
    return SharedPost(
      id: m['id']?.toString() ?? '',
      imageUrl: m['imageUrl']?.toString(),
      authorUsername: m['authorUsername']?.toString(),
      caption: m['caption']?.toString(),
    );
  }

  final String id;
  final String? imageUrl;
  final String? authorUsername;
  final String? caption;
}

class Message {
  Message({required this.id, required this.senderId, this.body, this.post, this.createdAt});

  factory Message.fromJson(dynamic json) {
    final m = asMap(json);
    return Message(
      id: m['id']?.toString() ?? '',
      senderId: m['senderId']?.toString() ?? '',
      body: m['body']?.toString(),
      post: m['post'] == null ? null : SharedPost.fromJson(m['post']),
      createdAt: asDate(m['createdAt']),
    );
  }

  final String id;
  final String senderId;
  final String? body;
  final SharedPost? post;
  final DateTime? createdAt;
}

// =============================================================================
// Misiones Universitarias
// =============================================================================
class Level {
  Level({required this.level, required this.name, required this.xp, required this.levelXp, this.nextLevelXp, this.nextName});

  factory Level.fromJson(dynamic json) {
    final m = asMap(json);
    return Level(
      level: (m['level'] as num?)?.toInt() ?? 1,
      name: m['name']?.toString() ?? 'Principiante',
      xp: (m['xp'] as num?)?.toInt() ?? 0,
      levelXp: (m['levelXp'] as num?)?.toInt() ?? 0,
      nextLevelXp: (m['nextLevelXp'] as num?)?.toInt(),
      nextName: m['nextName']?.toString(),
    );
  }

  final int level;
  final String name;
  final int xp;
  final int levelXp;
  final int? nextLevelXp;
  final String? nextName;

  /// Progreso 0..1 hacia el siguiente nivel.
  double get progress => nextLevelXp == null
      ? 1
      : ((xp - levelXp) / (nextLevelXp! - levelXp)).clamp(0, 1).toDouble();
}

class Mission {
  Mission({
    required this.id,
    required this.code,
    required this.title,
    required this.description,
    required this.xp,
    required this.kind,
    required this.icon,
    required this.status,
    this.requiredFilter,
    this.requiredFilterName,
    this.place,
    this.endsAt,
    this.postId,
    this.completedAt,
  });

  factory Mission.fromJson(dynamic json) {
    final m = asMap(json);
    return Mission(
      id: m['id']?.toString() ?? '',
      code: m['code']?.toString() ?? '',
      title: m['title']?.toString() ?? '',
      description: m['description']?.toString() ?? '',
      xp: (m['xp'] as num?)?.toInt() ?? 0,
      kind: m['kind']?.toString() ?? 'special',
      icon: m['icon']?.toString() ?? 'flag',
      status: m['status']?.toString() ?? 'AVAILABLE',
      requiredFilter: m['requiredFilter']?.toString(),
      requiredFilterName: m['requiredFilterName']?.toString(),
      place: m['place']?.toString(),
      endsAt: asDate(m['endsAt']),
      postId: m['postId']?.toString(),
      completedAt: asDate(m['completedAt']),
    );
  }

  final String id;
  final String code;
  final String title;
  final String description;
  final int xp;
  final String kind; // daily | weekly | special
  final String icon;
  final String status; // AVAILABLE | IN_PROGRESS | COMPLETED
  final String? requiredFilter;
  final String? requiredFilterName;
  final String? place;
  final DateTime? endsAt;
  final String? postId;
  final DateTime? completedAt;

  bool get available => status == 'AVAILABLE';
  bool get inProgress => status == 'IN_PROGRESS';
  bool get completed => status == 'COMPLETED';
}

class MissionBoard {
  MissionBoard({required this.level, required this.completed, required this.missions});

  factory MissionBoard.fromJson(dynamic json) {
    final m = asMap(json);
    return MissionBoard(
      level: Level.fromJson(m['level']),
      completed: (m['completed'] as num?)?.toInt() ?? 0,
      missions: (m['missions'] as List? ?? const []).map(Mission.fromJson).toList(),
    );
  }

  final Level level;
  final int completed;
  final List<Mission> missions;
}

class MissionReward {
  MissionReward({required this.missionTitle, required this.xpGained, required this.level, required this.leveledUp});

  factory MissionReward.fromJson(dynamic json) {
    final m = asMap(json);
    return MissionReward(
      missionTitle: m['missionTitle']?.toString() ?? '',
      xpGained: (m['xpGained'] as num?)?.toInt() ?? 0,
      level: Level.fromJson(m['level']),
      leveledUp: m['leveledUp'] == true,
    );
  }

  final String missionTitle;
  final int xpGained;
  final Level level;
  final bool leveledUp;
}

class MissionTag {
  MissionTag({required this.id, required this.title, required this.icon});

  factory MissionTag.fromJson(dynamic json) {
    final m = asMap(json);
    return MissionTag(
      id: m['id']?.toString() ?? '',
      title: m['title']?.toString() ?? '',
      icon: m['icon']?.toString() ?? 'flag',
    );
  }

  final String id;
  final String title;
  final String icon;
}
