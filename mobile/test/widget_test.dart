import 'package:flutter_test/flutter_test.dart';
import 'package:upsglam/config/app_config.dart';
import 'package:upsglam/core/models.dart';

void main() {
  test('configuración por defecto', () {
    expect(AppConfig.defaultApiUrl, 'https://upsglam.bravoserver.fun');
  });

  test('parseo de DTO de procesamiento', () {
    final item = Processing.fromJson({
      'id': '11111111-1111-1111-1111-111111111111',
      'requestId': 'req-1',
      'filter': 'salesiano',
      'status': 'DONE',
      'metrics': {'gpuTimeMs': 12.5, 'kernelLaunches': 4},
    });
    expect(item.status, 'DONE');
    expect(item.isFinished, isTrue);
    expect(item.gpu?.gpuTimeMs, 12.5);
    expect(item.gpu?.kernelLaunches, 4);
  });

  test('parseo de post', () {
    final post = Post.fromJson({
      'id': '22222222-2222-2222-2222-222222222222',
      'userId': '33333333-3333-3333-3333-333333333333',
      'imageUrl': 'https://example.com/image.png',
      'likeCount': 3,
      'likedByMe': true,
    });
    expect(post.likeCount, 3);
    expect(post.likedByMe, isTrue);
  });
}
