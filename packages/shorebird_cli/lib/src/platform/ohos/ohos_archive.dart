import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;

/// Metadata extracted from a HarmonyOS HAP/APP `module.json`.
class OhosModuleMetadata {
  /// Creates an [OhosModuleMetadata].
  const OhosModuleMetadata({
    required this.bundleName,
    required this.versionName,
    required this.versionCode,
  });

  /// The `app.bundleName` (e.g. `fun.cyjay.demo_app`).
  final String bundleName;

  /// The `app.versionName` (e.g. `1.0.0`).
  final String versionName;

  /// The `app.versionCode` (e.g. `1000000`).
  final String versionCode;

  /// The Shorebird release version string (`$versionName+$versionCode`).
  String get releaseVersion => '$versionName+$versionCode';
}

/// Utilities for locating and inspecting HarmonyOS `.hap`, `.app`, and `.har`
/// build artifacts.
abstract final class OhosArchiveUtils {
  /// Returns true if [bytes] begin with the gzip magic header (`0x1F 0x8B`).
  static bool isGzip(List<int> bytes) =>
      bytes.length >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b;

  /// Decodes a zip archive, falling back to the system `unzip` tool when
  /// HarmonyOS `hap-sign-tool` signing blocks / 4KB-aligned extra fields trip
  /// `package:archive`'s strict Zip parser.
  static Archive _decodeZip(List<int> bytes, {File? sourceFile}) {
    try {
      return ZipDecoder().decodeBytes(bytes);
    } on Object {
      // HarmonyOS `hap-sign-tool` inserts a HAP Signature Block and 4KB-aligned
      // padding that causes `package:archive` to throw RangeError. Fall back to
      // standard `unzip`, which handles signed `.hap` and `.app` archives.
      final tempDir = Directory.systemTemp.createTempSync('loongbird_ohos_zip_');
      try {
        final File zipFile;
        if (sourceFile != null) {
          zipFile = sourceFile;
        } else {
          zipFile = File(p.join(tempDir.path, 'inner.zip'))
            ..writeAsBytesSync(bytes);
        }
        final outDir = Directory(p.join(tempDir.path, 'out'))..createSync();
        final result = Process.runSync('unzip', [
          '-qq',
          '-o',
          zipFile.path,
          '-d',
          outDir.path,
        ]);
        // `unzip` returns 0 on success and 1 on non-fatal warnings (such as
        // extra bytes at beginning/end of zipfile from signing blocks).
        if (result.exitCode != 0 && result.exitCode != 1) {
          throw FormatException(
            'Failed to extract OHOS archive ${zipFile.path}: ${result.stderr}',
          );
        }
        final archive = Archive();
        for (final entity in outDir.listSync(recursive: true)) {
          if (entity is! File) continue;
          final relPath = p
              .relative(entity.path, from: outDir.path)
              .replaceAll(r'\', '/');
          final content = entity.readAsBytesSync();
          archive.addFile(ArchiveFile(relPath, content.length, content));
        }
        return archive;
      } finally {
        tempDir.deleteSync(recursive: true);
      }
    }
  }

  /// Decodes a `.hap`, `.app` (unwrapping its inner `.hap`), or `.har`
  /// (gzip-compressed tar or zip) into an [Archive].
  static Archive decodePrimaryArchive(File file) {
    final bytes = file.readAsBytesSync();
    if (isGzip(bytes)) {
      final tarBytes = const GZipDecoder().decodeBytes(bytes);
      return TarDecoder().decodeBytes(tarBytes);
    }
    final zip = _decodeZip(bytes, sourceFile: file);
    // An OHOS `.app` bundle wraps one or more `.hap` archives (plus pack.info).
    // If there is no top-level `libapp.so` or `module.json`, unwrap the inner
    // entry `.hap` so downstream logic handles `.hap` and `.app` identically.
    final hasDirectPayload = zip.files.any(
      (f) =>
          f.isFile &&
          (f.name == 'module.json' ||
              f.name.endsWith('/libapp.so') ||
              f.name == 'libapp.so'),
    );
    if (hasDirectPayload) return zip;

    final innerHaps = zip.files
        .where((f) => f.isFile && f.name.endsWith('.hap'))
        .toList();
    if (innerHaps.isEmpty) return zip;

    // Prefer a signed entry HAP if multiple exist.
    innerHaps.sort((a, b) {
      final aScore =
          (a.name.contains('entry') ? 2 : 0) +
          (a.name.contains('signed') ? 1 : 0);
      final bScore =
          (b.name.contains('entry') ? 2 : 0) +
          (b.name.contains('signed') ? 1 : 0);
      return bScore.compareTo(aScore);
    });
    final innerBytes = innerHaps.first.content as List<int>;
    return _decodeZip(innerBytes);
  }

  /// Extracts an inner `.hap` from an `.app` bundle (or returns [archiveFile]
  /// directly if it is already a `.hap`) into [into].
  static File extractHapForInstall(
    File archiveFile, {
    required Directory into,
  }) {
    if (archiveFile.path.endsWith('.hap')) return archiveFile;
    final bytes = archiveFile.readAsBytesSync();
    final zip = _decodeZip(bytes, sourceFile: archiveFile);
    final innerHaps = zip.files
        .where((f) => f.isFile && f.name.endsWith('.hap'))
        .toList();
    if (innerHaps.isEmpty) {
      throw FormatException(
        'No .hap entry found inside OHOS archive ${archiveFile.path}.',
      );
    }
    innerHaps.sort((a, b) {
      final aScore =
          (a.name.contains('entry') ? 2 : 0) +
          (a.name.contains('signed') ? 1 : 0);
      final bScore =
          (b.name.contains('entry') ? 2 : 0) +
          (b.name.contains('signed') ? 1 : 0);
      return bScore.compareTo(aScore);
    });
    final selected = innerHaps.first;
    final outFile = File(p.join(into.path, p.basename(selected.name)))
      ..createSync(recursive: true)
      ..writeAsBytesSync(selected.content as List<int>);
    return outFile;
  }

  /// Extracts `module.json` metadata (`bundleName`, `versionName`,
  /// `versionCode`) from a `.hap` or `.app` archive.
  static OhosModuleMetadata extractModuleMetadata(File archiveFile) {
    final archive = decodePrimaryArchive(archiveFile);
    final moduleFile = archive.files.firstWhere(
      (f) => f.isFile && (f.name == 'module.json' || f.name.endsWith('/module.json')),
      orElse: () => throw FormatException(
        'module.json is missing from ${archiveFile.path}',
      ),
    );
    final decoded = jsonDecode(utf8.decode(moduleFile.content as List<int>));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('module.json is not a JSON object');
    }
    final app = decoded['app'];
    if (app is! Map<String, dynamic>) {
      throw const FormatException('module.json has no app object');
    }
    final bundleName = app['bundleName'];
    final versionName = app['versionName'];
    final versionCode = app['versionCode'];
    if (bundleName is! String || bundleName.isEmpty) {
      throw const FormatException('module.json has no valid app.bundleName');
    }
    if (versionName is! String ||
        versionName.isEmpty ||
        (versionCode is! int && versionCode is! String)) {
      throw const FormatException('module.json has no valid app version');
    }
    return OhosModuleMetadata(
      bundleName: bundleName,
      versionName: versionName,
      versionCode: '$versionCode',
    );
  }

  /// Extracts the ARM64 `libapp.so` ELF from a `.hap`, `.app`, or `.har`
  /// archive into [into] and returns the extracted [File].
  static File extractLibappFromArchive(
    File archiveFile, {
    required Directory into,
  }) {
    final archive = decodePrimaryArchive(archiveFile);
    final candidates = archive.files
        .where(
          (f) =>
              f.isFile &&
              (f.name.endsWith('arm64-v8a/libapp.so') ||
                  f.name.endsWith('/libapp.so') ||
                  f.name == 'libapp.so'),
        )
        .toList();
    if (candidates.isEmpty) {
      throw FormatException(
        'Unable to locate arm64-v8a/libapp.so in ${archiveFile.path}',
      );
    }
    candidates.sort((a, b) {
      final aArm64 = a.name.contains('arm64-v8a') ? 1 : 0;
      final bArm64 = b.name.contains('arm64-v8a') ? 1 : 0;
      return bArm64.compareTo(aArm64);
    });
    final outFile = File(p.join(into.path, 'libapp.so'))
      ..createSync(recursive: true)
      ..writeAsBytesSync(candidates.first.content as List<int>);
    return outFile;
  }

  /// Locates the built `.hap` artifact in [projectRoot].
  static File findBuiltHap(Directory projectRoot) {
    final candidates = <File>[];
    final searchDirs = [
      Directory(p.join(projectRoot.path, 'ohos', 'entry', 'build')),
      Directory(p.join(projectRoot.path, 'build', 'ohos', 'hap')),
    ];
    for (final dir in searchDirs) {
      if (!dir.existsSync()) continue;
      for (final entity in dir.listSync(recursive: true)) {
        if (entity is File && entity.path.endsWith('.hap')) {
          candidates.add(entity);
        }
      }
    }
    if (candidates.isEmpty) {
      throw const FileSystemException(
        'Could not find a built .hap file under ohos/entry/build or '
        'build/ohos/hap.',
      );
    }
    // Prefer signed HAPs and newest mtime.
    candidates.sort((a, b) {
      final aSigned = a.path.contains('signed') && !a.path.contains('unsigned')
          ? 1
          : 0;
      final bSigned = b.path.contains('signed') && !b.path.contains('unsigned')
          ? 1
          : 0;
      if (aSigned != bSigned) return bSigned.compareTo(aSigned);
      return b.statSync().modified.compareTo(a.statSync().modified);
    });
    return candidates.first;
  }

  /// Locates the built `.app` artifact in [projectRoot].
  static File findBuiltApp(Directory projectRoot) {
    final candidates = <File>[];
    final searchDirs = [
      Directory(p.join(projectRoot.path, 'build', 'ohos', 'app')),
      Directory(p.join(projectRoot.path, 'ohos', 'build', 'outputs')),
    ];
    for (final dir in searchDirs) {
      if (!dir.existsSync()) continue;
      for (final entity in dir.listSync(recursive: true)) {
        if (entity is File && entity.path.endsWith('.app')) {
          candidates.add(entity);
        }
      }
    }
    if (candidates.isEmpty) {
      throw const FileSystemException(
        'Could not find a built .app file under build/ohos/app or '
        'ohos/build/outputs.',
      );
    }
    candidates.sort((a, b) {
      final aSigned = a.path.contains('signed') && !a.path.contains('unsigned')
          ? 1
          : 0;
      final bSigned = b.path.contains('signed') && !b.path.contains('unsigned')
          ? 1
          : 0;
      if (aSigned != bSigned) return bSigned.compareTo(aSigned);
      return b.statSync().modified.compareTo(a.statSync().modified);
    });
    return candidates.first;
  }

  /// Locates the built `flutter_module.har` artifact in [projectRoot].
  static File findBuiltHar(Directory projectRoot) {
    final releaseHarDir = Directory(
      p.join(projectRoot.path, 'build', 'ohos', 'har', 'release'),
    );
    final candidates = <File>[];
    if (releaseHarDir.existsSync()) {
      for (final entity in releaseHarDir.listSync(recursive: true)) {
        if (entity is File && entity.path.endsWith('.har')) {
          candidates.add(entity);
        }
      }
    }
    if (candidates.isEmpty) {
      throw FileSystemException(
        'Could not find a built .har file under ${releaseHarDir.path}.',
      );
    }
    candidates.sort((a, b) {
      final aModule = p.basename(a.path) == 'flutter_module.har' ? 1 : 0;
      final bModule = p.basename(b.path) == 'flutter_module.har' ? 1 : 0;
      if (aModule != bModule) return bModule.compareTo(aModule);
      return b.statSync().modified.compareTo(a.statSync().modified);
    });
    return candidates.first;
  }
}
