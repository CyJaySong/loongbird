import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shorebird_cli/src/assets/asset_publisher.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('asset_publisher_test');
  });

  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  String write(String path, String content) {
    final file = File('${root.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(content);
    return sha256.convert(file.readAsBytesSync()).toString();
  }

  AssetPublisher build(http.Client client) => AssetPublisher(
    client: client,
    hostedUri: Uri.parse('http://test.local'),
    appId: 'app-1',
    assetsDir: root,
    keyRoot: root.path,
  );

  File releaseArchive(Map<String, String> files, {String prefix = 'assets'}) {
    final archive = Archive();
    for (final entry in files.entries) {
      final bytes = utf8.encode(entry.value);
      archive.addFile(
        ArchiveFile('$prefix/flutter_assets/${entry.key}', bytes.length, bytes),
      );
    }
    final dir = Directory.systemTemp.createTempSync('asset_release');
    final file = File('${dir.path}/release.apk')
      ..writeAsBytesSync(ZipEncoder().encode(archive));
    return file;
  }

  test('从 apk/aab 的 flutter_assets 读出基线清单', () async {
    write('assets/a.txt', 'a');
    final publisher = build(MockClient((_) async => http.Response('', 404)));

    final apk = releaseArchive({'assets/a.txt': 'a', 'fonts/x.ttf': 'font'});
    expect(await publisher.readArchiveManifest(apk), {
      'assets/a.txt': sha256.convert(utf8.encode('a')).toString(),
      'fonts/x.ttf': sha256.convert(utf8.encode('font')).toString(),
    });

    final aab = releaseArchive(
      {'assets/a.txt': 'a'},
      prefix: 'base/assets',
    );
    expect(await publisher.readArchiveManifest(aab), {
      'assets/a.txt': sha256.convert(utf8.encode('a')).toString(),
    });
  });

  test('只上传相对 artifact 基线变更/新增的文件', () async {
    final aHash = write('assets/a.txt', 'a-v2');
    final bHash = write('assets/b.txt', 'b');
    final cHash = write('assets/c.txt', 'c-new');
    final uploadedHashes = <String>[];
    Map<String, dynamic>? published;

    final client = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/asset-files')) {
        final body = latin1.decode(request.bodyBytes);
        if (body.contains('a-v2')) {
          uploadedHashes.add(aHash);
          return http.Response(jsonEncode({'hash': aHash}), 200);
        }
        if (body.contains('c-new')) {
          uploadedHashes.add(cHash);
          return http.Response(jsonEncode({'hash': cHash}), 200);
        }
        return http.Response('unexpected file', 400);
      }
      if (path.endsWith('/asset-patches')) {
        published = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response('{}', 201);
      }
      return http.Response('not found', 404);
    });

    final apk = releaseArchive({'assets/a.txt': 'a-v1', 'assets/b.txt': 'b'});
    final result = await build(client).publishDeltaFromArchive(
      releaseArchive: apk,
      version: '1.0.0+1',
      platform: 'android',
      patchNumber: 2,
    );

    expect(result.changed, 2);
    expect(result.uploaded, 2);
    expect(uploadedHashes, unorderedEquals([aHash, cHash]));
    expect(published!['patch_number'], 2);
    expect(
      (published!['files'] as List).map((f) => (f as Map)['path']),
      unorderedEquals(['assets/a.txt', 'assets/c.txt']),
    );
    expect(bHash, isNotEmpty);
  });

  test('已存在的内容不再重复上传', () async {
    final aHash = write('assets/a.txt', 'a-v2');
    final cHash = write('assets/c.txt', 'c-new');
    final uploadedHashes = <String>[];

    final client = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/asset-files/exists')) {
        // a 已存在，只需上传 c。
        return http.Response(
          jsonEncode({
            'missing': [cHash],
          }),
          200,
        );
      }
      if (path.endsWith('/asset-files')) {
        final body = latin1.decode(request.bodyBytes);
        if (body.contains('c-new')) {
          uploadedHashes.add(cHash);
          return http.Response(jsonEncode({'hash': cHash}), 200);
        }
        return http.Response('unexpected file', 400);
      }
      if (path.endsWith('/asset-patches')) {
        return http.Response('{}', 201);
      }
      return http.Response('not found', 404);
    });

    final result = await build(client).publishDelta(
      baseline: const {},
      version: '1.0.0+1',
      platform: 'android',
      patchNumber: 4,
    );

    expect(result.changed, 2);
    expect(result.uploaded, 1);
    expect(uploadedHashes, [cHash]);
    expect(aHash, isNotEmpty);
  });

  test('与基线一致时跳过发布', () async {
    write('assets/a.txt', 'a');
    var uploads = 0;
    var posts = 0;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/asset-files')) uploads++;
      if (request.url.path.endsWith('/asset-patches')) posts++;
      return http.Response('', 200);
    });

    final result = await build(client).publishDelta(
      baseline: {'assets/a.txt': sha256.convert(utf8.encode('a')).toString()},
      version: '1.0.0+1',
      platform: 'android',
      patchNumber: 1,
    );

    expect(result.skipped, isTrue);
    expect(uploads, 0);
    expect(posts, 0);
  });

  test('上传失败抛出 AssetPublishException', () async {
    write('assets/a.txt', 'a');
    final client = MockClient((_) async => http.Response('boom', 500));

    await expectLater(
      build(client).publishDelta(
        baseline: const {},
        version: '1.0.0+1',
        platform: 'android',
        patchNumber: 1,
      ),
      throwsA(isA<AssetPublishException>()),
    );
  });
}
