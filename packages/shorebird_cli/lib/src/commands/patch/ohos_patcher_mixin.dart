import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:mason_logger/mason_logger.dart';
import 'package:path/path.dart' as p;
import 'package:shorebird_cli/src/archive_analysis/ohos_archive_differ.dart';
import 'package:shorebird_cli/src/artifact_builder/artifact_builder.dart';
import 'package:shorebird_cli/src/artifact_manager.dart';
import 'package:shorebird_cli/src/code_push_client_wrapper.dart';
import 'package:shorebird_cli/src/commands/patch/patcher.dart';
import 'package:shorebird_cli/src/executables/aot_tools.dart';
import 'package:shorebird_cli/src/logging/logging.dart';
import 'package:shorebird_cli/src/metadata/metadata.dart';
import 'package:shorebird_cli/src/patch_diff_checker.dart';
import 'package:shorebird_cli/src/platform.dart';
import 'package:shorebird_cli/src/platform/ohos/ohos_archive.dart';
import 'package:shorebird_cli/src/platform/platform.dart';
import 'package:shorebird_cli/src/shorebird_artifacts.dart';
import 'package:shorebird_cli/src/shorebird_env.dart';
import 'package:shorebird_cli/src/shorebird_validator.dart';
import 'package:shorebird_cli/src/third_party/flutter_tools/lib/flutter_tools.dart';
import 'package:shorebird_code_push_client/shorebird_code_push_client.dart';

/// Shared linking, diffing, and validation logic for OHOS patchers (`ohos` and
/// `ohos-har`).
mixin OhosPatcherMixin on Patcher {
  double? _lastBuildLinkPercentage;

  @override
  double? get linkPercentage => _lastBuildLinkPercentage;

  @override
  String get primaryReleaseArtifactArch => Arch.arm64.arch;

  /// The last built patch archive (`.hap` or `.har`).
  File? lastBuiltPatchArchive;

  /// The path to the patch `app.dill` exported by OHOS release build.
  String get patchKernelPath =>
      p.join(shorebirdEnv.ohosSupplementDirectory.path, 'app.dill');

  @override
  Future<void> assertPreconditions() async {
    try {
      await shorebirdValidator.validatePreconditions(
        checkShorebirdInitialized: true,
        checkUserIsAuthenticated: true,
      );
    } on PreconditionFailedException catch (error) {
      throw ProcessExit(error.exitCode.code);
    }
  }

  @override
  Future<DiffStatus> assertUnpatchableDiffs({
    required ReleaseArtifact releaseArtifact,
    required File releaseArchive,
    required File patchArchive,
  }) => patchDiffChecker.confirmUnpatchableDiffsIfNecessary(
    localArchive: patchArchive,
    releaseArchive: releaseArchive,
    archiveDiffer: const OhosArchiveDiffer(),
    allowNativeChanges: allowNativeDiffs,
  );

  @override
  Future<Map<Arch, PatchArtifactBundle>> createPatchArtifacts({
    required String appId,
    required int releaseId,
    required File releaseArtifact,
    Directory? supplementDirectory,
  }) async {
    final kernelFile = File(patchKernelPath);
    if (!kernelFile.existsSync() || kernelFile.lengthSync() == 0) {
      throw ArtifactBuildException(
        'Unable to find OHOS patch app.dill at ${kernelFile.path}.',
      );
    }

    final genSnapshotPath = shorebirdArtifacts.getArtifactPath(
      artifact: ShorebirdArtifact.genSnapshotOhosArm64,
    );
    final analyzeSnapshotPath = shorebirdArtifacts.getArtifactPath(
      artifact: ShorebirdArtifact.analyzeSnapshotOhosArm64,
    );
    for (final toolPath in [genSnapshotPath, analyzeSnapshotPath]) {
      if (!File(toolPath).existsSync()) {
        throw ArtifactBuildException(
          'Required OHOS linker tool is missing: $toolPath',
        );
      }
    }

    final workDir = Directory.systemTemp.createTempSync(
      'loongbird_ohos_patch_',
    );
    try {
      final baseDir = Directory(p.join(workDir.path, 'base'))
        ..createSync(recursive: true);
      final patchDir = Directory(p.join(workDir.path, 'patch'))
        ..createSync(recursive: true);

      // Extract base libapp.so and name it `App` so `App.*.link` supplement
      // files match `aot_tools` naming conventions verbatim.
      final extractedBase = OhosArchiveUtils.extractLibappFromArchive(
        releaseArtifact,
        into: baseDir,
      );
      final baseSnapshotFile = extractedBase.renameSync(
        p.join(baseDir.path, 'App'),
      );

      // Extract patch libapp.so as `out.aot` alongside `out.*.link`.
      final patchArchive = lastBuiltPatchArchive;
      final File patchAotFile;
      if (patchArchive != null && patchArchive.existsSync()) {
        final extractedPatch = OhosArchiveUtils.extractLibappFromArchive(
          patchArchive,
          into: patchDir,
        );
        patchAotFile = extractedPatch.renameSync(
          p.join(patchDir.path, 'out.aot'),
        );
      } else {
        patchAotFile = await artifactBuilder.buildElfAotSnapshot(
          appDillPath: kernelFile.path,
          outFilePath: p.join(patchDir.path, 'out.aot'),
          genSnapshotArtifact: ShorebirdArtifact.genSnapshotOhosArm64,
          additionalArgs: [...obfuscationGenSnapshotArgs],
        );
      }

      _copyOhosSupplementFiles(
        releaseSupplementDir: supplementDirectory,
        releaseSnapshotDir: baseDir,
        patchSupplementDir: shorebirdEnv.ohosSupplementDirectory,
        patchSnapshotDir: patchDir,
      );

      final vmcodeFile = File(p.join(patchDir.path, 'out.vmcode'));
      final linkProgress = logger.progress('Linking OHOS AOT files');
      try {
        _lastBuildLinkPercentage = await aotTools.link(
          base: baseSnapshotFile.path,
          patch: patchAotFile.path,
          analyzeSnapshot: analyzeSnapshotPath,
          genSnapshot: genSnapshotPath,
          kernel: kernelFile.path,
          outputPath: vmcodeFile.path,
          workingDirectory: patchDir.path,
          ddMaxBytes: int.tryParse(
            platform.environment['SHOREBIRD_PATCH_DD_MAX_BYTES'] ?? '',
          ),
          additionalArgs: [...obfuscationGenSnapshotArgs],
        );
        linkProgress.complete();
      } on Exception catch (error) {
        linkProgress.fail('Failed to link OHOS AOT files: $error');
        throw ProcessExit(ExitCode.software.code);
      }

      if (!vmcodeFile.existsSync()) {
        throw ArtifactBuildException(
          'OHOS linker succeeded but did not produce ${vmcodeFile.path}.',
        );
      }
      if (_lastBuildLinkPercentage != null &&
          _lastBuildLinkPercentage! < Patcher.linkPercentageWarningThreshold) {
        logger.warn(
          Patcher.lowLinkPercentageWarning(_lastBuildLinkPercentage!),
        );
      }

      // Generate stable diff base (4 snapshot blobs) matching updater's
      // FileCallbacksImpl on OHOS, then bidiff+zstd compress vmcode against it.
      final diffBaseProgress = logger.progress(
        'Generating OHOS patch diff base',
      );
      final File patchBaseFile;
      try {
        patchBaseFile = await aotTools.generatePatchDiffBase(
          analyzeSnapshotPath: analyzeSnapshotPath,
          releaseSnapshot: baseSnapshotFile,
        );
        diffBaseProgress.complete();
      } on Exception catch (error) {
        diffBaseProgress.fail('$error');
        throw ProcessExit(ExitCode.software.code);
      }

      final compressedPatchPath = await artifactManager.createDiff(
        releaseArtifactPath: patchBaseFile.path,
        patchArtifactPath: vmcodeFile.path,
      );
      final compressedPatch = File(compressedPatchPath);

      // Persist compressed patch outside temp workDir so caller can upload it.
      final finalPatchDir = Directory(
        p.join(shorebirdEnv.buildDirectory.path, 'ohos', 'shorebird_patch'),
      )..createSync(recursive: true);
      final finalPatchFile = compressedPatch.copySync(
        p.join(finalPatchDir.path, 'dlc.vmcode.patch'),
      );

      final rawVmcodeBytes = vmcodeFile.readAsBytesSync();
      final hash = sha256.convert(rawVmcodeBytes).toString();
      final hashSignature = await signHash(hash);

      return {
        Arch.arm64: PatchArtifactBundle(
          arch: Arch.arm64.arch,
          path: finalPatchFile.path,
          hash: hash,
          size: finalPatchFile.lengthSync(),
          hashSignature: hashSignature,
        ),
      };
    } finally {
      if (workDir.existsSync()) {
        workDir.deleteSync(recursive: true);
      }
    }
  }

  @override
  Future<CreatePatchMetadata> updatedCreatePatchMetadata(
    CreatePatchMetadata metadata,
  ) async => metadata.copyWith(linkPercentage: linkPercentage);

  void _copyOhosSupplementFiles({
    required Directory? releaseSupplementDir,
    required Directory releaseSnapshotDir,
    required Directory patchSupplementDir,
    required Directory patchSnapshotDir,
  }) {
    const supplementFileNames = <String>[
      'App.ct.link',
      'App.class_table.json',
      'App.ft.link',
      'App.field_table.json',
      'App.dt.link',
      'App.dispatch_table.json',
      'App.dd.link',
      'App.dd_callers.link',
      'App.dd_identity.link',
      'App.dd_slots.link',
      'App.dd_resolution.tsv',
    ];

    void maybeCopy(File file, Directory destDir, {String? newBaseName}) {
      if (!file.existsSync()) return;
      final baseName = p.basename(file.path);
      final destName = newBaseName != null
          ? baseName.replaceFirst('App', newBaseName)
          : baseName;
      file.copySync(p.join(destDir.path, destName));
    }

    if (releaseSupplementDir != null && releaseSupplementDir.existsSync()) {
      for (final name in supplementFileNames) {
        maybeCopy(
          File(p.join(releaseSupplementDir.path, name)),
          releaseSnapshotDir,
        );
      }
    }
    if (patchSupplementDir.existsSync()) {
      for (final name in supplementFileNames) {
        maybeCopy(
          File(p.join(patchSupplementDir.path, name)),
          patchSnapshotDir,
          newBaseName: 'out',
        );
      }
    }
  }
}
