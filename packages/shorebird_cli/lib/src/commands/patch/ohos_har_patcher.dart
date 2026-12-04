import 'dart:io';

import 'package:mason_logger/mason_logger.dart';
import 'package:shorebird_cli/src/artifact_builder/artifact_builder.dart';
import 'package:shorebird_cli/src/commands/patch/ohos_patcher_mixin.dart';
import 'package:shorebird_cli/src/commands/patch/patcher.dart';
import 'package:shorebird_cli/src/extensions/arg_results.dart';
import 'package:shorebird_cli/src/logging/logging.dart';
import 'package:shorebird_cli/src/release_type.dart';
import 'package:shorebird_cli/src/third_party/flutter_tools/lib/flutter_tools.dart';

/// {@template ohos_har_patcher}
/// Functions to create a HarmonyOS Add-to-App HAR module patch (`ohos-har`).
/// {@endtemplate}
class OhosHarPatcher extends Patcher with OhosPatcherMixin {
  /// {@macro ohos_har_patcher}
  OhosHarPatcher({
    required super.argResults,
    required super.argParser,
    required super.flavor,
    required super.target,
  });

  @override
  ReleaseType get releaseType => ReleaseType.ohosHar;

  @override
  String? get supplementaryReleaseArtifactArch => 'ohos_supplement';

  @override
  Future<void> assertArgsAreValid() async {
    if (!argResults.wasParsed('release-version')) {
      logger.err('Missing required argument: --release-version');
      throw ProcessExit(ExitCode.usage.code);
    }
  }

  @override
  Future<File> buildPatchArtifact({String? releaseVersion}) async {
    final base64PublicKey = await argResults.getEncodedPublicKey();
    final buildArgs = [
      ...argResults.forwardedArgs,
      ...extraBuildArgs,
    ];
    final har = await artifactBuilder.buildHar(
      flavor: flavor,
      target: target,
      args: buildArgs,
      base64PublicKey: base64PublicKey,
    );
    lastBuiltPatchArchive = har;
    return har;
  }

  @override
  Future<String> extractReleaseVersionFromArtifact(File artifact) async {
    throw UnsupportedError(
      'Release version cannot be extracted from a HAR; '
      'specify --release-version.',
    );
  }
}
