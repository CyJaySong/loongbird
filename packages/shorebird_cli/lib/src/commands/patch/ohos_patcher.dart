import 'dart:io';

import 'package:mason_logger/mason_logger.dart';
import 'package:shorebird_cli/src/artifact_builder/artifact_builder.dart';
import 'package:shorebird_cli/src/commands/patch/ohos_patcher_mixin.dart';
import 'package:shorebird_cli/src/commands/patch/patcher.dart';
import 'package:shorebird_cli/src/extensions/arg_results.dart';
import 'package:shorebird_cli/src/logging/logging.dart';
import 'package:shorebird_cli/src/platform/ohos/ohos_archive.dart';
import 'package:shorebird_cli/src/release_type.dart';
import 'package:shorebird_cli/src/third_party/flutter_tools/lib/flutter_tools.dart';

/// {@template ohos_patcher}
/// Functions to create a HarmonyOS (OHOS) patch for a full app release
/// (`.hap` or `.app`).
/// {@endtemplate}
class OhosPatcher extends Patcher with OhosPatcherMixin {
  /// {@macro ohos_patcher}
  OhosPatcher({
    required super.argResults,
    required super.argParser,
    required super.flavor,
    required super.target,
  });

  @override
  ReleaseType get releaseType => ReleaseType.ohos;

  @override
  String? get supplementaryReleaseArtifactArch => 'ohos_supplement';

  @override
  Future<File> buildPatchArtifact({String? releaseVersion}) async {
    final base64PublicKey = await argResults.getEncodedPublicKey();
    final buildArgs = [
      ...argResults.forwardedArgs,
      ...extraBuildArgs,
      ...buildNameAndNumberArgsFromReleaseVersion(releaseVersion),
    ];
    final hap = await artifactBuilder.buildHap(
      flavor: flavor,
      target: target,
      args: buildArgs,
      base64PublicKey: base64PublicKey,
    );
    lastBuiltPatchArchive = hap;
    return hap;
  }

  @override
  Future<String> extractReleaseVersionFromArtifact(File artifact) async {
    try {
      return OhosArchiveUtils.extractModuleMetadata(artifact).releaseVersion;
    } on Exception catch (error) {
      logger.err(
        'Failed to determine OHOS release version from '
        '${artifact.path}: $error',
      );
      throw ProcessExit(ExitCode.software.code);
    }
  }
}
