import 'dart:convert';
import 'dart:io';

import 'package:io/io.dart';
import 'package:shorebird_cli/src/auth/auth.dart';
import 'package:shorebird_cli/src/logging/logging.dart';
import 'package:shorebird_cli/src/shorebird_command.dart';
import 'package:shorebird_cli/src/shorebird_env.dart';

/// {@template assets_command}
/// `shorebird assets`
/// 查看某个版本已发布的资源差量。发布由 `patch` 自动完成。
/// {@endtemplate}
class AssetsCommand extends ShorebirdCommand {
  /// {@macro assets_command}
  AssetsCommand() {
    addSubcommand(AssetsListCommand());
  }

  @override
  String get name => 'assets';

  @override
  String get description =>
      'Inspect the asset deltas published for a release version.';
}

/// {@template assets_list_command}
/// `shorebird assets list`
/// 列出某个版本的资源补丁。
/// {@endtemplate}
class AssetsListCommand extends ShorebirdCommand {
  /// {@macro assets_list_command}
  AssetsListCommand() {
    argParser
      ..addOption(
        'release-version',
        help: '资源所属的发版版本号。',
        mandatory: true,
      )
      ..addOption(
        'platform',
        help: '目标平台。',
        defaultsTo: 'android',
        allowed: const ['android', 'ios', 'macos', 'windows', 'linux'],
      );
  }

  @override
  String get name => 'list';

  @override
  String get description => 'List asset patches for a release version.';

  @override
  Future<int> run() async {
    final yaml = shorebirdEnv.getShorebirdYaml();
    if (yaml == null) {
      logger.err('未找到 shorebird.yaml，请先在项目根目录运行 init。');
      return ExitCode.noInput.code;
    }
    final version = results['release-version'] as String;
    final platform = results['platform'] as String;
    final uri = shorebirdEnv.hostedUri.replace(
      path: '/api/v1/apps/${yaml.appId}/asset-patches/$version/$platform',
    );
    final response = await auth.client.get(uri);
    if (response.statusCode != HttpStatus.ok) {
      logger.err('查询失败: HTTP ${response.statusCode} ${response.body}');
      return ExitCode.software.code;
    }
    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final patches = decoded['patches'] as List<dynamic>? ?? const [];
    if (patches.isEmpty) {
      logger.info('$version / $platform 还没有资源补丁。');
      return ExitCode.success.code;
    }
    for (final entry in patches) {
      final patch = entry as Map<String, dynamic>;
      final label = '补丁 #${patch['patch_number']}';
      final bytes = (patch['bytes'] as num).toInt();
      final note = patch['note'] != null ? ' · ${patch['note']}' : '';
      logger.info('$label: ${patch['files']} 个文件, ${_humanSize(bytes)}$note');
    }
    return ExitCode.success.code;
  }
}

String _humanSize(int bytes) {
  if (bytes >= 1024 * 1024) {
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }
  if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '$bytes B';
}
