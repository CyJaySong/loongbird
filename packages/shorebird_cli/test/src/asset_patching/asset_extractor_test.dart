import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;
import 'package:shorebird_cli/src/asset_patching/asset_extractor.dart';
import 'package:shorebird_cli/src/release_type.dart';
import 'package:test/test.dart';

void main() {
  group(AssetExtractor, () {
    const extractor = AssetExtractor();
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('asset_extractor_test_');
    });

    tearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    File writeZip(String name, Map<String, List<int>> entries) {
      final archive = Archive();
      for (final MapEntry(:key, :value) in entries.entries) {
        archive.addFile(ArchiveFile(key, value.length, value));
      }
      return File(p.join(tempDir.path, name))
        ..writeAsBytesSync(ZipEncoder().encode(archive));
    }

    File writeTarGz(String name, Map<String, List<int>> entries) {
      final archive = Archive();
      for (final MapEntry(:key, :value) in entries.entries) {
        archive.addFile(ArchiveFile(key, value.length, value));
      }
      final tarBytes = TarEncoder().encode(archive);
      final gzBytes = const GZipEncoder().encode(tarBytes);
      return File(p.join(tempDir.path, name))..writeAsBytesSync(gzBytes);
    }

    test('supports all full-app and OHOS release types', () {
      for (final type in [
        ReleaseType.android,
        ReleaseType.ios,
        ReleaseType.macos,
        ReleaseType.linux,
        ReleaseType.windows,
        ReleaseType.ohos,
        ReleaseType.ohosHar,
      ]) {
        expect(AssetExtractor.supportsReleaseType(type), isTrue);
      }
      expect(AssetExtractor.supportsReleaseType(ReleaseType.aar), isFalse);
      expect(
        AssetExtractor.supportsReleaseType(ReleaseType.iosFramework),
        isFalse,
      );
    });

    test('extracts flutter_assets from Android AAB and APK', () async {
      final aab = writeZip('app.aab', {
        'base/assets/flutter_assets/assets/banner.txt': utf8.encode('aab'),
        'base/lib/arm64-v8a/libapp.so': [1, 2, 3],
      });
      final apk = writeZip('app.apk', {
        'assets/flutter_assets/assets/banner.txt': utf8.encode('apk'),
        'lib/arm64-v8a/libapp.so': [1, 2, 3],
      });

      final aabAssets = await extractor.extractFlutterAssets(
        archive: aab,
        releaseType: ReleaseType.android,
      );
      final apkAssets = await extractor.extractFlutterAssets(
        archive: apk,
        releaseType: ReleaseType.android,
      );

      expect(utf8.decode(aabAssets['assets/banner.txt']!), equals('aab'));
      expect(utf8.decode(apkAssets['assets/banner.txt']!), equals('apk'));
    });

    test('extracts flutter_assets from iOS, macOS, Linux, and Windows', () async {
      final ios = writeZip('ios.zip', {
        'Products/Applications/Runner.app/Frameworks/'
            'App.framework/flutter_assets/assets/a.txt': utf8.encode('ios'),
      });
      final macos = writeZip('macos.zip', {
        'Runner.app/Contents/Frameworks/App.framework/'
            'Versions/A/Resources/flutter_assets/assets/a.txt': utf8.encode(
          'macos',
        ),
      });
      final linux = writeZip('linux.zip', {
        'bundle/data/flutter_assets/assets/a.txt': utf8.encode('linux'),
      });
      final windows = writeZip('windows.zip', {
        'data/flutter_assets/assets/a.txt': utf8.encode('windows'),
      });

      expect(
        utf8.decode(
          (await extractor.extractFlutterAssets(
            archive: ios,
            releaseType: ReleaseType.ios,
          ))['assets/a.txt']!,
        ),
        equals('ios'),
      );
      expect(
        utf8.decode(
          (await extractor.extractFlutterAssets(
            archive: macos,
            releaseType: ReleaseType.macos,
          ))['assets/a.txt']!,
        ),
        equals('macos'),
      );
      expect(
        utf8.decode(
          (await extractor.extractFlutterAssets(
            archive: linux,
            releaseType: ReleaseType.linux,
          ))['assets/a.txt']!,
        ),
        equals('linux'),
      );
      expect(
        utf8.decode(
          (await extractor.extractFlutterAssets(
            archive: windows,
            releaseType: ReleaseType.windows,
          ))['assets/a.txt']!,
        ),
        equals('windows'),
      );
    });

    test('extracts flutter_assets from OHOS HAP, APP, and HAR', () async {
      final hap = writeZip('entry-default-signed.hap', {
        'module.json': utf8.encode('{}'),
        'resources/rawfile/flutter_assets/assets/banner.txt': utf8.encode(
          'hap',
        ),
      });
      final appPack = writeZip('demo.app', {
        'pack.info': utf8.encode('{}'),
        'entry-default-signed.hap': hap.readAsBytesSync(),
      });
      final har = writeTarGz('flutter_module.har', {
        'package/src/main/resources/rawfile/flutter_assets/assets/banner.txt':
            utf8.encode('har'),
      });

      expect(
        utf8.decode(
          (await extractor.extractFlutterAssets(
            archive: hap,
            releaseType: ReleaseType.ohos,
          ))['assets/banner.txt']!,
        ),
        equals('hap'),
      );
      expect(
        utf8.decode(
          (await extractor.extractFlutterAssets(
            archive: appPack,
            releaseType: ReleaseType.ohos,
          ))['assets/banner.txt']!,
        ),
        equals('hap'),
      );
      expect(
        utf8.decode(
          (await extractor.extractFlutterAssets(
            archive: har,
            releaseType: ReleaseType.ohosHar,
          ))['assets/banner.txt']!,
        ),
        equals('har'),
      );
    });
  });
}
