import 'dart:convert';
import 'dart:io';

import 'package:io/io.dart';
import 'package:shorebird_cli/src/auth/auth.dart';
import 'package:shorebird_cli/src/logging/logging.dart';
import 'package:shorebird_cli/src/shorebird_command.dart';
import 'package:shorebird_cli/src/shorebird_env.dart';

/// {@template rollout_command}
/// `shorebird rollout`
/// 管理补丁的灰度比例与设备白名单。
/// {@endtemplate}
class RolloutCommand extends ShorebirdCommand {
  /// {@macro rollout_command}
  RolloutCommand() {
    addSubcommand(RolloutSetCommand());
    addSubcommand(RolloutGetCommand());
  }

  @override
  String get name => 'rollout';

  @override
  String get description =>
      'Control which devices receive a patch (percentage or allowlist).';
}

/// {@template rollout_set_command}
/// `shorebird rollout set`
/// 设置补丁的灰度比例或设备白名单。
/// {@endtemplate}
class RolloutSetCommand extends ShorebirdCommand with _RolloutTarget {
  /// {@macro rollout_set_command}
  RolloutSetCommand() {
    argParser
      ..addOption('patch', help: '补丁 id。', mandatory: true)
      ..addOption(
        'percentage',
        help: '放量百分比 0-100。设置白名单时忽略。',
        defaultsTo: '100',
      )
      ..addOption(
        'unique-ids',
        help: '设备白名单，逗号分隔；设置后只有名单内设备收到补丁。',
      );
  }

  @override
  String get name => 'set';

  @override
  String get description => 'Set the rollout percentage or device allowlist.';

  @override
  Future<int> run() async {
    final uri = resolveRolloutUri();
    if (uri == null) return ExitCode.noInput.code;

    final percent = int.tryParse(results['percentage'] as String);
    if (percent == null || percent < 0 || percent > 100) {
      logger.err('percentage 必须是 0-100 的整数。');
      return ExitCode.usage.code;
    }
    final raw = results['unique-ids'] as String?;
    final uniqueIds = raw == null || raw.trim().isEmpty
        ? const <String>[]
        : raw
              .split(',')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList();

    final response = await auth.client.put(
      uri,
      headers: const {'content-type': 'application/json'},
      body: jsonEncode({'percentage': percent, 'unique_ids': uniqueIds}),
    );
    if (response.statusCode != HttpStatus.noContent &&
        response.statusCode != HttpStatus.ok) {
      logger.err('设置灰度失败: HTTP ${response.statusCode} ${response.body}');
      return ExitCode.software.code;
    }
    if (uniqueIds.isEmpty) {
      logger.success('补丁已放量到 $percent%');
    } else {
      logger.success('补丁仅下发给 ${uniqueIds.length} 台白名单设备');
    }
    return ExitCode.success.code;
  }
}

/// {@template rollout_get_command}
/// `shorebird rollout get`
/// 查看补丁当前的灰度配置。
/// {@endtemplate}
class RolloutGetCommand extends ShorebirdCommand with _RolloutTarget {
  /// {@macro rollout_get_command}
  RolloutGetCommand() {
    argParser.addOption('patch', help: '补丁 id。', mandatory: true);
  }

  @override
  String get name => 'get';

  @override
  String get description => 'Show the rollout configuration for a patch.';

  @override
  Future<int> run() async {
    final uri = resolveRolloutUri();
    if (uri == null) return ExitCode.noInput.code;

    final response = await auth.client.get(uri);
    if (response.statusCode != HttpStatus.ok) {
      logger.err('读取灰度失败: HTTP ${response.statusCode} ${response.body}');
      return ExitCode.software.code;
    }
    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final ids = (decoded['unique_ids'] as List<dynamic>).cast<String>();
    logger
      ..info('percentage: ${decoded['percentage']}%')
      ..info('unique_ids: ${ids.isEmpty ? '(空)' : ids.join(', ')}');
    return ExitCode.success.code;
  }
}

/// 从 shorebird.yaml 与 `--patch` 拼出 rollout 端点。
mixin _RolloutTarget on ShorebirdCommand {
  Uri? resolveRolloutUri() {
    final yaml = shorebirdEnv.getShorebirdYaml();
    if (yaml == null) {
      logger.err('未找到 shorebird.yaml，请先在项目根目录运行 init。');
      return null;
    }
    final host = shorebirdEnv.hostedUri;
    final patchId = results['patch'] as String;
    return host.replace(
      path: '/api/v1/apps/${yaml.appId}/patches/$patchId/rollout',
    );
  }
}
