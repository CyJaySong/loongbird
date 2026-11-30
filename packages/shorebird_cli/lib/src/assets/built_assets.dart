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
      final archiveRoot = Directory(p.join('build', 'ios', 'archive'));
      if (archiveRoot.existsSync()) {
        final archives = archiveRoot
            .listSync()
            .whereType<Directory>()
            .where((d) => d.path.endsWith('.xcarchive'))
            .toList()
          ..sort(
            (a, b) =>
                b.statSync().modified.compareTo(a.statSync().modified),
          );
        for (final archive in archives) {
          final appsDir = Directory(
            p.join(archive.path, 'Products', 'Applications'),
          );
          if (!appsDir.existsSync()) continue;
          for (final app in appsDir.listSync().whereType<Directory>()) {
            if (!app.path.endsWith('.app')) continue;
            yield p.join(
              app.path,
              'Frameworks',
              'App.framework',
              'flutter_assets',
            );
          }
        }
      }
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
    case 'ohos':
      yield p.join(
        'ohos',
        'entry',
        'src',
        'main',
        'resources',
        'rawfile',
        'flutter_assets',
      );
      yield p.join('build', 'ohos', 'flutter_assets');
      yield p.join(
        '.ohos',
        'flutter_module',
        'src',
        'main',
        'resources',
        'rawfile',
        'flutter_assets',
      );
      yield p.join(
        'ohos',
        'flutter_module',
        'src',
        'main',
        'resources',
        'rawfile',
        'flutter_assets',
      );
    case 'linux':
      for (final arch in const ['x64', 'arm64']) {
        yield p.join(
          'build',
          'linux',
          arch,
          'release',
          'bundle',
          'data',
          'flutter_assets',
        );
      }
    case 'windows':
      for (final arch in const ['x64', 'arm64']) {
        yield p.join(
          'build',
          'windows',
          arch,
          'runner',
          'Release',
          'data',
          'flutter_assets',
        );
      }
  }
}
