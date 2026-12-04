// cspell:words crashpad
import 'dart:ffi';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;
import 'package:scoped_deps/scoped_deps.dart';
import 'package:shorebird_cli/src/abi.dart';
import 'package:shorebird_cli/src/platform/platform.dart';

/// The primary release artifact architecture for Windows x64 releases.
/// This is a zipped copy of `build/windows/x64/runner/Release`, which is
/// produced by the `flutter build windows --release` command. It contains, at
/// its top level:
///   - flutter.dll
///   - app.exe (where `app` is the name of the Flutter app)
///   - data/, which contains flutter assets and the app.so file
const primaryWindowsReleaseArtifactArch = 'win_archive';

/// The primary release artifact architecture for Windows ARM64 releases.
/// This is a zipped copy of `build/windows/arm64/runner/Release`.
const primaryWindowsArm64ReleaseArtifactArch = 'win_archive_arm64';

/// The supplementary release artifact architecture for Windows x64 releases.
const windowsSupplementArtifactArch = 'windows_supplement';

/// The supplementary release artifact architecture for Windows ARM64 releases.
const windowsArm64SupplementArtifactArch = 'windows_arm64_supplement';

/// Returns the target [Arch] for Windows builds on the current host.
Arch get currentWindowsArch =>
    abi.current == Abi.windowsArm64 ? Arch.arm64 : Arch.x86_64;

/// Returns the Flutter build output architecture directory for Windows (`x64`
/// or `arm64`).
String get currentWindowsBuildArchDir =>
    abi.current == Abi.windowsArm64 ? 'arm64' : 'x64';

/// Returns the primary release artifact arch name for the current Windows host.
String get currentWindowsReleaseArtifactArch => abi.current == Abi.windowsArm64
    ? primaryWindowsArm64ReleaseArtifactArch
    : primaryWindowsReleaseArtifactArch;

/// Returns the supplementary release artifact arch name for the current Windows
/// host.
String get currentWindowsSupplementArtifactArch =>
    abi.current == Abi.windowsArm64
    ? windowsArm64SupplementArtifactArch
    : windowsSupplementArtifactArch;

/// A reference to a [Windows] instance.
final windowsRef = create(Windows.new);

/// The [Windows] instance available in the current zone.
Windows get windows => read(windowsRef);

/// Executables bundled with Flutter Windows builds that are not the app.
const defaultIgnoredExecutables = {'crashpad_handler.exe'};

/// A class that provides Windows-specific functionality.
class Windows {
  /// Returns the selected application `.exe` from [releaseDirectory].
  /// If [projectName] is provided, searches for an exact match first.
  /// Falls back to returning the most recently modified executable,
  /// excluding [ignoredExecutables] (defaults to [defaultIgnoredExecutables]).
  ///
  /// Note: when files are extracted from a zip, they may all have similar
  /// timestamps, making the mtime fallback unreliable. Prefer passing
  /// [projectName] when available.
  File findExecutable({
    required Directory releaseDirectory,
    String? projectName,
    Set<String> ignoredExecutables = defaultIgnoredExecutables,
  }) {
    final executables = releaseDirectory
        .listSync()
        .whereType<File>()
        .where((f) => p.extension(f.path).toLowerCase() == '.exe')
        .where(
          (f) => !ignoredExecutables.contains(p.basename(f.path)),
        )
        .sorted((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));

    if (executables.isEmpty) {
      throw Exception('No executables found in ${releaseDirectory.path}');
    }

    return executables.firstWhere(
      (e) => p.basenameWithoutExtension(e.path) == projectName,
      orElse: () => executables.first,
    );
  }
}
