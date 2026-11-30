import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:shorebird_cli/src/assets/built_assets.dart';
import 'package:test/test.dart';

void main() {
  group('findBuiltAssetsDirectory', () {
    late Directory tempDir;
    late Directory originalCwd;

    setUp(() {
      originalCwd = Directory.current;
      tempDir = Directory.systemTemp.createTempSync('built_assets_test_');
      Directory.current = tempDir;
    });

    tearDown(() {
      Directory.current = originalCwd;
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('ios prefers build/ios/archive/*.xcarchive over stale iphoneos', () {
      final stale = Directory(
        p.join(
          tempDir.path,
          'build',
          'ios',
          'iphoneos',
          'Runner.app',
          'Frameworks',
          'App.framework',
          'flutter_assets',
        ),
      )..createSync(recursive: true);
      final archived = Directory(
        p.join(
          tempDir.path,
          'build',
          'ios',
          'archive',
          'Runner.xcarchive',
          'Products',
          'Applications',
          'Runner.app',
          'Frameworks',
          'App.framework',
          'flutter_assets',
        ),
      )..createSync(recursive: true);

      final resolved = findBuiltAssetsDirectory('ios');
      expect(resolved, isNotNull);
      expect(
        resolved!.resolveSymbolicLinksSync(),
        equals(archived.resolveSymbolicLinksSync()),
      );
      expect(
        resolved.resolveSymbolicLinksSync(),
        isNot(equals(stale.resolveSymbolicLinksSync())),
      );
    });

    test('ios falls back to iphoneos when no xcarchive exists', () {
      final fallback = Directory(
        p.join(
          tempDir.path,
          'build',
          'ios',
          'iphoneos',
          'Runner.app',
          'Frameworks',
          'App.framework',
          'flutter_assets',
        ),
      )..createSync(recursive: true);

      final resolved = findBuiltAssetsDirectory('ios');
      expect(resolved, isNotNull);
      expect(
        resolved!.resolveSymbolicLinksSync(),
        equals(fallback.resolveSymbolicLinksSync()),
      );
    });

    test('linux and windows support arm64 build directories', () {
      final linuxArm64 = Directory(
        p.join(
          tempDir.path,
          'build',
          'linux',
          'arm64',
          'release',
          'bundle',
          'data',
          'flutter_assets',
        ),
      )..createSync(recursive: true);
      final winArm64 = Directory(
        p.join(
          tempDir.path,
          'build',
          'windows',
          'arm64',
          'runner',
          'Release',
          'data',
          'flutter_assets',
        ),
      )..createSync(recursive: true);

      expect(
        findBuiltAssetsDirectory('linux')!.resolveSymbolicLinksSync(),
        equals(linuxArm64.resolveSymbolicLinksSync()),
      );
      expect(
        findBuiltAssetsDirectory('windows')!.resolveSymbolicLinksSync(),
        equals(winArm64.resolveSymbolicLinksSync()),
      );
    });
  });
}
