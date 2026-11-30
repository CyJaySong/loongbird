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

/// {@template ohos_releaser}
/// Functions to create a HarmonyOS (OHOS) release (`.hap` or `.app`).
/// {@endtemplate}
class OhosReleaser extends Releaser {
  /// {@macro ohos_releaser}
  OhosReleaser({
    required super.argResults,
    required super.flavor,
    required super.target,
  });

  File? _builtArtifact;

  /// The OHOS artifact type (`hap` by default, or `app`).
  String get ohosArtifactType => (argResults['artifact'] as String?) ?? 'hap';

  /// Whether building an `.app` App Pack rather than a `.hap`.
  bool get buildAppPack => ohosArtifactType == 'app';

  @override
  ReleaseType get releaseType => ReleaseType.ohos;

  @override
  Version? get minimumFlutterVersion => minimumSupportedOhosFlutterVersion;

  @override
  String get supplementPlatformSubdir => 'ohos';

  @override
  String get supplementArtifactArch => 'ohos_supplement';

  @override
  String get artifactDisplayName =>
      buildAppPack ? 'HarmonyOS APP' : 'HarmonyOS HAP';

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
    if (argResults.wasParsed('release-version')) {
      logger.err(
        'The "--release-version" flag is only supported for aar, '
        'ios-framework, and ohos-har releases.\n'
        "To change the version of this release, change your app's version in "
        'your pubspec.yaml.',
      );
      throw ProcessExit(ExitCode.usage.code);
    }

    if (argResults.wasParsed('artifact')) {
      final value = argResults['artifact'] as String?;
      if (value != 'hap' && value != 'app') {
        logger.err(
          'Invalid --artifact "$value" for platform ohos. '
          'Supported OHOS artifacts: hap, app.',
        );
        throw ProcessExit(ExitCode.usage.code);
      }
    }

    if (argResults.flagPresent('codesign') && argResults['codesign'] == false) {
      logger.err(
        'OHOS releases must be signed. Remove --no-codesign and configure '
        'a HarmonyOS signing profile in ohos/build-profile.json5.',
      );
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

    final built = buildAppPack
        ? await artifactBuilder.buildApp(
            flavor: flavor,
            target: target,
            args: buildArgs,
            base64PublicKey: base64PublicKey,
            ddMaxBytes: ddMaxBytes,
          )
        : await artifactBuilder.buildHap(
            flavor: flavor,
            target: target,
            args: buildArgs,
            base64PublicKey: base64PublicKey,
            ddMaxBytes: ddMaxBytes,
          );
    verifyObfuscationMap();
    _builtArtifact = built;
    return built;
  }

  @override
  Future<String> getReleaseVersion({
    required FileSystemEntity releaseArtifactRoot,
  }) async {
    final progress = logger.progress('Determining release version');
    try {
      final metadata = OhosArchiveUtils.extractModuleMetadata(
        File(releaseArtifactRoot.path),
      );
      progress.complete('Release version: ${metadata.releaseVersion}');
      return metadata.releaseVersion;
    } on Exception catch (error) {
      progress.fail('$error');
      throw ProcessExit(ExitCode.software.code);
    }
  }

  @override
  Future<void> uploadReleaseArtifacts({
    required String appId,
    required Release release,
  }) async {
    final artifact =
        _builtArtifact ??
        (buildAppPack
            ? OhosArchiveUtils.findBuiltApp(projectRoot)
            : OhosArchiveUtils.findBuiltHap(projectRoot));
    await codePushClientWrapper.createOhosReleaseArtifacts(
      appId: appId,
      releaseId: release.id,
      artifactPath: artifact.path,
      arch: Arch.arm64.arch,
      canSideload: !buildAppPack,
    );
    await uploadSupplementArtifact(appId: appId, releaseId: release.id);
  }

  @override
  String get postReleaseInstructions {
    final artifactPath = _builtArtifact?.path;
    final relativePath = artifactPath != null
        ? p.relative(artifactPath)
        : (buildAppPack ? 'build/ohos/app/*.app' : 'ohos/entry/build/*.hap');
    return '''

Your next step is to distribute your $artifactDisplayName at ${lightCyan.wrap(relativePath)}.
${buildAppPack ? 'Upload the .app bundle to Huawei AppGallery Connect.' : 'Install to a HarmonyOS device with `hdc install $relativePath`.'}
''';
  }
}
