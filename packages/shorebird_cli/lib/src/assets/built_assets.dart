import 'dart:io';

import 'package:path/path.dart' as p;

/// 返回构建产物里的 `flutter_assets` 目录；找不到时返回 null。
///
/// 资源清单必须来自真实构建产物，才能包含依赖包资源、字体与着色器。
Directory? findBuiltAssetsDirectory(String platform) {
  for (final candidate in _candidates(platform)) {
    final dir = Directory(candidate);
    if (dir.existsSync()) return dir;
  }
  return null;
}

Iterable<String> _candidates(String platform) sync* {
  switch (platform) {
    case 'android':
      yield p.join(
        'build',
        'app',
        'intermediates',
        'flutter',
        'release',
        'flutter_assets',
      );
      yield p.join(
        'build',
        'app',
        'intermediates',
        'assets',
        'release',
        'mergeReleaseAssets',
        'flutter_assets',
      );
      yield p.join(
        'build',
        'app',
        'intermediates',
        'flutter',
        'profile',
        'flutter_assets',
      );
    case 'ios':
      yield p.join(
        'build',
        'ios',
        'iphoneos',
        'Runner.app',
        'Frameworks',
        'App.framework',
        'flutter_assets',
      );
      yield p.join(
        'build',
        'ios',
        'Release-iphoneos',
        'Runner.app',
        'Frameworks',
        'App.framework',
        'flutter_assets',
      );
    case 'macos':
      final products = Directory(
        p.join('build', 'macos', 'Build', 'Products', 'Release'),
      );
      if (products.existsSync()) {
        for (final app in products.listSync().whereType<Directory>()) {
          if (!app.path.endsWith('.app')) continue;
          yield p.join(
            app.path,
            'Contents',
            'Frameworks',
            'App.framework',
            'Resources',
            'flutter_assets',
          );
        }
      }
    case 'linux':
      yield p.join(
        'build',
        'linux',
        'x64',
        'release',
        'bundle',
        'data',
        'flutter_assets',
      );
    case 'windows':
      yield p.join(
        'build',
        'windows',
        'x64',
        'runner',
        'Release',
        'data',
        'flutter_assets',
      );
  }
}
