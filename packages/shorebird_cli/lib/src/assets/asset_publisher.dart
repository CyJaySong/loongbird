import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:shorebird_cli/src/platform/ohos/ohos_archive.dart';

/// 一条待发布的资源。
class AssetEntry {
  /// {@macro asset_entry}
  AssetEntry({required this.path, required this.hash, required this.size});

  /// 相对 `flutter_assets` 的资源键，与 Flutter asset key 一致。
  final String path;

  /// 文件内容的 sha256。
  final String hash;

  /// 文件字节数。
  final int size;
}

/// 资源发布结果。
class AssetPublishResult {
  /// {@macro asset_publish_result}
  const AssetPublishResult({
    required this.files,
    required this.changed,
    required this.uploaded,
    required this.bytes,
    this.skipped = false,
  });

  /// 本地构建产物里的文件总数。
  final int files;

  /// 差量里变更/新增的文件数。
  final int changed;

  /// 本次真正上传的文件数（已存在的哈希会跳过）。
  final int uploaded;

  /// 本次上传的字节数。
  final int bytes;

  /// 是否因为与 release 基线一致而跳过。
  final bool skipped;
}

/// 把补丁的资源差量发布到控制面。
///
/// 基线来自**已上传的 release artifact**（设备实际安装的那份字节），
/// 只上传相对基线变更/新增的文件；未变更的资源继续由安装包提供。
class AssetPublisher {
  /// {@macro asset_publisher}
  AssetPublisher({
    required this.client,
    required this.hostedUri,
    required this.appId,
    required this.assetsDir,
    required this.keyRoot,
  });

  /// 已鉴权的 HTTP 客户端。
  final http.Client client;

  /// 控制面地址。
  final Uri hostedUri;

  /// 应用 ID。
  final String appId;

  /// 本次构建产物的 `flutter_assets` 目录。
  final Directory assetsDir;

  /// 生成资源键的根（即 [assetsDir]）。
  final String keyRoot;

  String get _patchPath => '/api/v1/apps/$appId/asset-patches';

  /// 从 release artifact（apk/aab/ipa/xcarchive/hap/app/har）里读出基线清单。
  ///
  /// 任何路径里包含 `flutter_assets/` 的条目都算资源，键取其后缀，
  /// 因此 apk、aab（`base/assets/...`）、ipa 与 ohos hap/app/har 共用同一套解析。
  Future<Map<String, String>> readArchiveManifest(File releaseArchive) async {
    Archive archive;
    if (releaseArchive.path.endsWith('.hap') ||
        releaseArchive.path.endsWith('.app') ||
        releaseArchive.path.endsWith('.har')) {
      archive = OhosArchiveUtils.decodePrimaryArchive(releaseArchive);
    } else {
      final input = InputFileStream(releaseArchive.path);
      try {
        archive = ZipDecoder().decodeStream(input);
      } on Object {
        // Signed OHOS `.hap`/`.app` temp downloads (no extension) or gzip `.har`
        // archives fail strict ZipDecoder; fall back to OHOS archive decoder.
        archive = OhosArchiveUtils.decodePrimaryArchive(releaseArchive);
      } finally {
        await input.close();
      }
      // If an extensionless OHOS `.app` bundle decoded cleanly as a zip wrapper
      // containing inner `.hap` files (and no top-level flutter_assets/),
      // unwrap the inner `.hap`.
      final hasFlutterAssets = archive.files.any(
        (f) => f.isFile && f.name.contains('flutter_assets/'),
      );
      if (!hasFlutterAssets &&
          archive.files.any((f) => f.isFile && f.name.endsWith('.hap'))) {
        archive = OhosArchiveUtils.decodePrimaryArchive(releaseArchive);
      }
    }
    final out = <String, String>{};
    for (final file in archive) {
      if (!file.isFile) continue;
      final marker = file.name.indexOf('flutter_assets/');
      if (marker < 0) continue;
      final key = file.name.substring(marker + 'flutter_assets/'.length);
      if (key.isEmpty || key.endsWith('/')) continue;
      final content = file.content as List<int>;
      out[key] = sha256.convert(content).toString();
    }
    return out;
  }

  /// 用已上传的 release artifact 作为基线，发布 [patchNumber] 的差量。
  Future<AssetPublishResult> publishDeltaFromArchive({
    required File releaseArchive,
    required String version,
    required String platform,
    required int patchNumber,
    String? note,
  }) async {
    return publishDelta(
      baseline: await readArchiveManifest(releaseArchive),
      version: version,
      platform: platform,
      patchNumber: patchNumber,
      note: note,
    );
  }

  /// 用给定的基线清单发布差量。
  Future<AssetPublishResult> publishDelta({
    required Map<String, String> baseline,
    required String version,
    required String platform,
    required int patchNumber,
    String? note,
  }) async {
    final local = scan();
    if (local.isEmpty) {
      return const AssetPublishResult(
        files: 0,
        changed: 0,
        uploaded: 0,
        bytes: 0,
        skipped: true,
      );
    }

    final changed = local.where((f) => baseline[f.path] != f.hash).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    if (changed.isEmpty) {
      return AssetPublishResult(
        files: local.length,
        changed: 0,
        uploaded: 0,
        bytes: 0,
        skipped: true,
      );
    }

    final missing = await _missingHashes(
      changed.map((entry) => entry.hash).toList(),
    );
    var uploaded = 0;
    var uploadedBytes = 0;
    for (final entry in changed) {
      if (!missing.contains(entry.hash)) continue;
      await _uploadBlob(entry);
      uploaded++;
      uploadedBytes += entry.size;
    }
    await _postManifest(
      version: version,
      platform: platform,
      patchNumber: patchNumber,
      files: changed,
      note: note,
    );
    return AssetPublishResult(
      files: local.length,
      changed: changed.length,
      uploaded: uploaded,
      bytes: uploadedBytes,
    );
  }

  /// 扫描 [assetsDir]，返回以 [keyRoot] 为基准的资源条目。
  List<AssetEntry> scan() {
    if (!assetsDir.existsSync()) return const [];
    final out = <AssetEntry>[];
    final files = assetsDir.listSync(recursive: true).whereType<File>().toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final file in files) {
      final abs = file.absolute.path;
      if (!p.isWithin(keyRoot, abs)) {
        throw AssetPublishException('资源必须位于 $keyRoot 内: $abs');
      }
      final key = p.relative(abs, from: keyRoot).replaceAll(r'\', '/');
      // 跳过 .DS_Store 之类的隐藏文件。
      if (key.split('/').any((seg) => seg.startsWith('.'))) continue;
      final bytes = file.readAsBytesSync();
      out.add(
        AssetEntry(
          path: key,
          hash: sha256.convert(bytes).toString(),
          size: bytes.length,
        ),
      );
    }
    return out;
  }

  /// 问服务端哪些哈希还没有 blob；失败时按全部缺失处理。
  Future<Set<String>> _missingHashes(List<String> hashes) async {
    try {
      final response = await client.post(
        hostedUri.replace(path: '/api/v1/apps/$appId/asset-files/exists'),
        headers: const {'content-type': 'application/json'},
        body: jsonEncode({'hashes': hashes}),
      );
      if (response.statusCode != HttpStatus.ok) return hashes.toSet();
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      return {
        for (final hash in decoded['missing'] as List<dynamic>? ?? const [])
          hash as String,
      };
    } on Object {
      return hashes.toSet();
    }
  }

  Future<void> _uploadBlob(AssetEntry entry) async {
    final uri = hostedUri.replace(path: '/api/v1/apps/$appId/asset-files');
    final request = http.MultipartRequest('POST', uri)
      ..files.add(
        await http.MultipartFile.fromPath('file', p.join(keyRoot, entry.path)),
      );
    final response = await client.send(request);
    final body = await response.stream.bytesToString();
    if (response.statusCode != HttpStatus.ok) {
      throw AssetPublishException(
        '上传失败 ${entry.path}: HTTP ${response.statusCode} $body',
      );
    }
    final decoded = jsonDecode(body) as Map<String, dynamic>;
    if (decoded['hash'] != entry.hash) {
      throw AssetPublishException('服务端哈希与本地不一致: ${entry.path}');
    }
  }

  Future<void> _postManifest({
    required String version,
    required String platform,
    required int patchNumber,
    required List<AssetEntry> files,
    String? note,
  }) async {
    final response = await client.post(
      hostedUri.replace(path: _patchPath),
      headers: const {'content-type': 'application/json'},
      body: jsonEncode({
        'release_version': version,
        'platform': platform,
        'patch_number': patchNumber,
        'files': [
          for (final f in files)
            {'path': f.path, 'hash': f.hash, 'size': f.size},
        ],
        'note': ?note,
      }),
    );
    if (response.statusCode != HttpStatus.created) {
      throw AssetPublishException(
        '登记资源清单失败: HTTP ${response.statusCode} ${response.body}',
      );
    }
  }
}

/// 资源发布失败。
class AssetPublishException implements Exception {
  /// {@macro asset_publish_exception}
  const AssetPublishException(this.message);

  /// 便于定位的错误描述。
  final String message;

  @override
  String toString() => message;
}
