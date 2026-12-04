import 'package:args/args.dart';
import 'package:mason_logger/mason_logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scoped_deps/scoped_deps.dart';
import 'package:shorebird_cli/src/commands/patch/patch.dart';
import 'package:shorebird_cli/src/commands/release/release.dart';
import 'package:shorebird_cli/src/logging/logging.dart';
import 'package:shorebird_cli/src/release_type.dart';
import 'package:shorebird_cli/src/shorebird_env.dart';
import 'package:shorebird_cli/src/shorebird_validator.dart';
import 'package:shorebird_cli/src/third_party/flutter_tools/lib/flutter_tools.dart';
import 'package:shorebird_code_push_client/shorebird_code_push_client.dart';
import 'package:test/test.dart';

import '../../mocks.dart';

void main() {
  group('OHOS release & patch routing', () {
    late ArgResults argResults;
    late ShorebirdLogger logger;
    late ShorebirdEnv shorebirdEnv;
    late ShorebirdValidator shorebirdValidator;

    R runWithOverrides<R>(R Function() body) {
      return runScoped(
        body,
        values: {
          loggerRef.overrideWith(() => logger),
          shorebirdEnvRef.overrideWith(() => shorebirdEnv),
          shorebirdValidatorRef.overrideWith(() => shorebirdValidator),
        },
      );
    }

    setUp(() {
      argResults = MockArgResults();
      logger = MockShorebirdLogger();
      shorebirdEnv = MockShorebirdEnv();
      shorebirdValidator = MockShorebirdValidator();

      when(() => argResults.wasParsed(any())).thenReturn(false);
      when(() => argResults.options).thenReturn(const []);
      when(() => argResults.rest).thenReturn(const []);
      when(() => argResults[any()]).thenReturn(null);
    });

    test(
      'ReleaseType.releasePlatform maps OHOS types to ReleasePlatform.ohos',
      () {
      expect(ReleaseType.ohos.releasePlatform, equals(ReleasePlatform.ohos));
      expect(ReleaseType.ohosHar.releasePlatform, equals(ReleasePlatform.ohos));
      expect(ReleaseType.android.releasePlatform, isNot(ReleasePlatform.ohos));
      expect(ReleaseType.aar.releasePlatform, isNot(ReleasePlatform.ohos));
      expect(ReleaseType.ios.releasePlatform, isNot(ReleasePlatform.ohos));
      expect(
        ReleaseType.iosFramework.releasePlatform,
        isNot(ReleasePlatform.ohos),
      );
      expect(ReleaseType.linux.releasePlatform, isNot(ReleasePlatform.ohos));
      expect(ReleaseType.macos.releasePlatform, isNot(ReleasePlatform.ohos));
      expect(ReleaseType.windows.releasePlatform, isNot(ReleasePlatform.ohos));
    });

    group(OhosReleaser, () {
      test('defaults to hap artifact when --artifact is omitted', () {
        final releaser = OhosReleaser(
          argResults: argResults,
          flavor: null,
          target: null,
        );
        expect(releaser.ohosArtifactType, equals('hap'));
        expect(releaser.buildAppPack, isFalse);
        expect(releaser.artifactDisplayName, equals('HarmonyOS HAP'));
        expect(releaser.supplementPlatformSubdir, equals('ohos'));
        expect(releaser.supplementArtifactArch, equals('ohos_supplement'));
      });

      test('switches to app pack when --artifact app is passed', () {
        when(() => argResults.wasParsed('artifact')).thenReturn(true);
        when(() => argResults['artifact']).thenReturn('app');
        final releaser = OhosReleaser(
          argResults: argResults,
          flavor: null,
          target: null,
        );
        expect(releaser.ohosArtifactType, equals('app'));
        expect(releaser.buildAppPack, isTrue);
        expect(releaser.artifactDisplayName, equals('HarmonyOS APP'));
      });

      test('rejects invalid --artifact value for ohos', () async {
        when(() => argResults.wasParsed('artifact')).thenReturn(true);
        when(() => argResults['artifact']).thenReturn('apk');
        final releaser = OhosReleaser(
          argResults: argResults,
          flavor: null,
          target: null,
        );
        await expectLater(
          () => runWithOverrides(releaser.assertArgsAreValid),
          throwsA(
            isA<ProcessExit>().having(
              (e) => e.exitCode,
              'exitCode',
              ExitCode.usage.code,
            ),
          ),
        );
        verify(
          () => logger.err(any(that: contains('Invalid --artifact "apk"'))),
        ).called(1);
      });

      test('rejects --release-version on full ohos app release', () async {
        when(() => argResults.wasParsed('release-version')).thenReturn(true);
        final releaser = OhosReleaser(
          argResults: argResults,
          flavor: null,
          target: null,
        );
        await expectLater(
          () => runWithOverrides(releaser.assertArgsAreValid),
          throwsA(
            isA<ProcessExit>().having(
              (e) => e.exitCode,
              'exitCode',
              ExitCode.usage.code,
            ),
          ),
        );
      });
    });

    group(OhosHarReleaser, () {
      test('requires --release-version', () async {
        final releaser = OhosHarReleaser(
          argResults: argResults,
          flavor: null,
          target: null,
        );
        expect(releaser.releaseType, equals(ReleaseType.ohosHar));
        expect(releaser.supplementArtifactArch, equals('ohos_supplement'));
        await expectLater(
          () => runWithOverrides(releaser.assertArgsAreValid),
          throwsA(
            isA<ProcessExit>().having(
              (e) => e.exitCode,
              'exitCode',
              ExitCode.usage.code,
            ),
          ),
        );
        verify(
          () => logger.err('Missing required argument: --release-version'),
        ).called(1);
      });
    });

    test('ReleaseCommand and PatchCommand map ohos and ohos-har types', () {
      final releaseCmd = ReleaseCommand()..testArgResults = argResults;
      expect(releaseCmd.getReleaser(ReleaseType.ohos), isA<OhosReleaser>());
      expect(
        releaseCmd.getReleaser(ReleaseType.ohosHar),
        isA<OhosHarReleaser>(),
      );

      final patchCmd = PatchCommand()..testArgResults = argResults;
      expect(patchCmd.getPatcher(ReleaseType.ohos), isA<OhosPatcher>());
      expect(patchCmd.getPatcher(ReleaseType.ohosHar), isA<OhosHarPatcher>());
    });
  });
}
