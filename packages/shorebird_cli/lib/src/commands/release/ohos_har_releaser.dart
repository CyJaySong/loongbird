import 'dart:io';

import 'package:mason_logger/mason_logger.dart';
import 'package:path/path.dart' as p;
import 'package:shorebird_cli/src/artifact_builder/artifact_builder.dart';
import 'package:shorebird_cli/src/code_push_client_wrapper.dart';
import 'package:shorebird_cli/src/commands/release/releaser.dart';
import 'package:shorebird_cli/src/extensions/arg_results.dart';
import 'package:shorebird_cli/src/logging/logging.dart';
import 'package:shorebird_cli/src/platform/ohos/ohos_archive.dart';
import 'package:shorebird_cli/src/platform/platform.dart';
import 'package:shorebird_cli/src/release_type.dart';
import 'package:shorebird_cli/src/shorebird_validator.dart';
import 'package:shorebird_cli/src/third_party/flutter_tools/lib/flutter_tools.dart';
import 'package:shorebird_code_push_client/shorebird_code_push_client.dart';

/// {@template ohos_har_releaser}
/// Functions to create a HarmonyOS Add-to-App HAR module release (`ohos-har`).
/// {@endtemplate}
class OhosHarReleaser extends Releaser {
  /// {@macro ohos_har_releaser}
  OhosHarReleaser({
    required super.argResults,
    required super.flavor,
    required super.target,
  });

  File? _builtHar;

  @override
  ReleaseType get releaseType => ReleaseType.ohosHar;

  @override
  Version? get minimumFlutterVersion => minimumSupportedOhosFlutterVersion;

  @override
  String get supplementPlatformSubdir => 'ohos';

  @override
  String get supplementArtifactArch => 'ohos_supplement';

  @override
  String get artifactDisplayName => 'HarmonyOS HAR';

  @override
  Future<void> assertPreconditions() async {
    try {
      await shorebirdValidator.validatePreconditions(
        checkUserIsAuthenticated: true,
        checkShorebirdInitialized: true,
      );
    } on PreconditionFailedException catch (e) {
      throw ProcessExit(e.exitCode.code);
    }
  }

  @override
  Future<void> assertArgsAreValid() async {
    if (!argResults.wasParsed('release-version')) {
      logger.err('Missing required argument: --release-version');
      throw ProcessExit(ExitCode.usage.code);
    }

    await assertObfuscationIsSupported();
  }

  @override
  Future<FileSystemEntity> buildReleaseArtifacts() async {
    final base64PublicKey = await getEncodedPublicKey();
    final buildArgs = [...argResults.forwardedArgs];
    addSplitDebugInfoDefault(buildArgs);
    await addObfuscationMapArgs(buildArgs);

    final har = await artifactBuilder.buildHar(
      flavor: flavor,
      target: target,
      args: buildArgs,
      base64PublicKey: base64PublicKey,
      ddMaxBytes: ddMaxBytes,
    );
    verifyObfuscationMap();
    _builtHar = har;
    return har;
  }

  @override
  Future<String> getReleaseVersion({
    required FileSystemEntity releaseArtifactRoot,
  }) async => argResults['release-version'] as String;

  @override
  Future<void> uploadReleaseArtifacts({
    required String appId,
    required Release release,
  }) async {
    final har = _builtHar ?? OhosArchiveUtils.findBuiltHar(projectRoot);
    await codePushClientWrapper.createOhosReleaseArtifacts(
      appId: appId,
      releaseId: release.id,
      artifactPath: har.path,
      arch: Arch.arm64.arch,
      canSideload: false,
    );
    await uploadSupplementArtifact(appId: appId, releaseId: release.id);
  }

  @override
  String get postReleaseInstructions {
    final harDir = p.relative(
      p.join(projectRoot.path, 'build', 'ohos', 'har', 'release'),
    );
    return '''

Your next step is to integrate the generated HAR modules from ${lightCyan.wrap(harDir)} into your host HarmonyOS app's oh-package.json5.
''';
  }
}
