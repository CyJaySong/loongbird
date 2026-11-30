import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:shorebird_cli/src/archive_analysis/archive_differ.dart';
import 'package:shorebird_cli/src/archive_analysis/file_set_diff.dart';
import 'package:shorebird_cli/src/platform/ohos/ohos_archive.dart';

/// {@template ohos_archive_differ}
/// Finds differences between two HarmonyOS archives (`.hap`, `.app`, `.har`).
/// {@endtemplate}
class OhosArchiveDiffer extends ArchiveDiffer {
  /// {@macro ohos_archive_differ}
  const OhosArchiveDiffer();

  @override
  Future<FileSetDiff> changedFiles(
    String oldArchivePath,
    String newArchivePath,
  ) async {
    final oldHashes = _contentHashes(File(oldArchivePath));
    final newHashes = _contentHashes(File(newArchivePath));
    return FileSetDiff.fromPathHashes(
      oldPathHashes: oldHashes,
      newPathHashes: newHashes,
    );
  }

  Map<String, String> _contentHashes(File archiveFile) {
    final archive = OhosArchiveUtils.decodePrimaryArchive(archiveFile);
    final result = <String, String>{};
    for (final file in archive.files) {
      if (!file.isFile) continue;
      // Ignore signing metadata and timestamps that change on every build.
      if (file.name.startsWith('META-INF/') ||
          file.name.endsWith('.p7b') ||
          file.name.endsWith('.cer')) {
        continue;
      }
      final bytes = file.content as List<int>;
      result[file.name] = sha256.convert(bytes).toString();
    }
    return result;
  }

  @override
  bool isAssetFilePath(String filePath) {
    const assetDirNames = ['flutter_assets', 'rawfile', 'resources'];
    const assetFileNames = ['AssetManifest.json', 'AssetManifest.bin'];
    return p
            .split(filePath)
            .any((component) => assetDirNames.contains(component)) ||
        assetFileNames.contains(p.basename(filePath));
  }

  @override
  bool isDartFilePath(String filePath) {
    const dartFileNames = ['libapp.so', 'libflutter.so'];
    return dartFileNames.contains(p.basename(filePath));
  }

  @override
  bool isNativeFilePath(String filePath) {
    final ext = p.extension(filePath);
    if (ext == '.abc') return true;
    if (ext == '.so' && !isDartFilePath(filePath)) return true;
    return false;
  }
}
