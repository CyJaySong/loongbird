import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;
import 'package:shorebird_cli/src/archive_analysis/ohos_archive_differ.dart';
import 'package:shorebird_cli/src/platform/ohos/ohos_archive.dart';
import 'package:test/test.dart';

void main() {
  group('OhosArchiveUtils & OhosArchiveDiffer', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('ohos_archive_test_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    List<int> buildHapBytes({
      String bundleName = 'fun.cyjay.demo_app',
      String versionName = '8.2.0',
      int versionCode = 12,
      List<int> libappBytes = const [0x7f, 0x45, 0x4c, 0x46, 1],
      String bannerText = 'v1',
      List<int> modulesAbc = const [1, 2, 3],
    }) {
      final archive = Archive()
        ..addFile(
          ArchiveFile.string(
            'module.json',
            jsonEncode({
              'app': {
                'bundleName': bundleName,
                'versionName': versionName,
                'versionCode': versionCode,
              },
            }),
          ),
        )
        ..addFile(
          ArchiveFile('libs/arm64-v8a/libapp.so', libappBytes.length, libappBytes),
        )
        ..addFile(
          ArchiveFile.string(
            'resources/rawfile/flutter_assets/assets/banner.txt',
            bannerText,
          ),
        )
        ..addFile(
          ArchiveFile('ets/modules.abc', modulesAbc.length, modulesAbc),
        );
      return ZipEncoder().encode(archive);
    }

    test('extracts metadata and libapp.so from .hap', () {
      final hapFile = File(p.join(tempDir.path, 'entry-default-signed.hap'))
        ..writeAsBytesSync(buildHapBytes());

      final meta = OhosArchiveUtils.extractModuleMetadata(hapFile);
      expect(meta.bundleName, 'fun.cyjay.demo_app');
      expect(meta.releaseVersion, '8.2.0+12');

      final outDir = Directory(p.join(tempDir.path, 'out'))..createSync();
      final libapp = OhosArchiveUtils.extractLibappFromArchive(
        hapFile,
        into: outDir,
      );
      expect(libapp.existsSync(), isTrue);
      expect(libapp.readAsBytesSync(), [0x7f, 0x45, 0x4c, 0x46, 1]);
    });

    test('unwraps inner .hap from .app App Pack', () {
      final hapBytes = buildHapBytes(versionName: '9.0.1', versionCode: 42);
      final appArchive = Archive()
        ..addFile(ArchiveFile.string('pack.info', '{}'))
        ..addFile(
          ArchiveFile('entry-default-signed.hap', hapBytes.length, hapBytes),
        );
      final appFile = File(p.join(tempDir.path, 'app-default-signed.app'))
        ..writeAsBytesSync(ZipEncoder().encode(appArchive));

      final meta = OhosArchiveUtils.extractModuleMetadata(appFile);
      expect(meta.releaseVersion, '9.0.1+42');

      final installDir = Directory(p.join(tempDir.path, 'install'))
        ..createSync();
      final extractedHap = OhosArchiveUtils.extractHapForInstall(
        appFile,
        into: installDir,
      );
      expect(p.basename(extractedHap.path), 'entry-default-signed.hap');
      expect(
        OhosArchiveUtils.extractModuleMetadata(extractedHap).releaseVersion,
        '9.0.1+42',
      );
    });

    test('extracts libapp.so from gzip tar .har', () {
      final tarArchive = Archive()
        ..addFile(
          ArchiveFile('package/libs/arm64-v8a/libapp.so', 5, [0x7f, 0x45, 0x4c, 0x46, 9]),
        )
        ..addFile(
          ArchiveFile.string(
            'package/src/main/resources/rawfile/flutter_assets/assets/banner.txt',
            'har-banner',
          ),
        );
      final tarBytes = TarEncoder().encode(tarArchive);
      final harBytes = const GZipEncoder().encode(tarBytes);
      final harFile = File(p.join(tempDir.path, 'flutter_module.har'))
        ..writeAsBytesSync(harBytes);

      final outDir = Directory(p.join(tempDir.path, 'har_out'))..createSync();
      final libapp = OhosArchiveUtils.extractLibappFromArchive(
        harFile,
        into: outDir,
      );
      expect(libapp.readAsBytesSync(), [0x7f, 0x45, 0x4c, 0x46, 9]);
    });

    test('OhosArchiveDiffer classifies dart, asset, and native (.abc/.so) diffs', () async {
      final oldHap = File(p.join(tempDir.path, 'old.hap'))
        ..writeAsBytesSync(buildHapBytes());
      final newHap = File(p.join(tempDir.path, 'new.hap'))
        ..writeAsBytesSync(
          buildHapBytes(
            libappBytes: [0x7f, 0x45, 0x4c, 0x46, 2],
            bannerText: 'v2',
          ),
        );

      const differ = OhosArchiveDiffer();
      final diff = await differ.changedFiles(oldHap.path, newHap.path);
      expect(differ.containsPotentiallyBreakingNativeDiffs(diff), isFalse);
      expect(differ.containsPotentiallyBreakingAssetDiffs(diff), isTrue);

      final nativeChangedHap = File(p.join(tempDir.path, 'native.hap'))
        ..writeAsBytesSync(buildHapBytes(modulesAbc: [9, 9, 9]));
      final nativeDiff = await differ.changedFiles(
        oldHap.path,
        nativeChangedHap.path,
      );
      expect(differ.containsPotentiallyBreakingNativeDiffs(nativeDiff), isTrue);
    });
  });
}
