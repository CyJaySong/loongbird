import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:scoped_deps/scoped_deps.dart';
import 'package:shorebird_cli/src/abi.dart';
import 'package:shorebird_cli/src/platform/platform.dart';

/// The primary release artifact architecture for Linux x64 releases.
/// This is a zipped copy of `build/linux/x64/release/bundle`, which is
/// produced by the `flutter build linux --release` command. It contains, at
/// its top level:
///   - data/, which contains flutter assets
///   - lib/, which contains libapp.so and libflutter_linux_gtk.so
///   - executable_flutter_app
const primaryLinuxReleaseArtifactArch = 'bundle';

/// The primary release artifact architecture for Linux ARM64 releases.
/// This is a zipped copy of `build/linux/arm64/release/bundle`.
const primaryLinuxArm64ReleaseArtifactArch = 'bundle_arm64';

/// The supplementary release artifact architecture for Linux x64 releases.
const linuxSupplementArtifactArch = 'linux_supplement';

/// The supplementary release artifact architecture for Linux ARM64 releases.
const linuxArm64SupplementArtifactArch = 'linux_arm64_supplement';

/// Returns the target [Arch] for Linux builds on the current host.
Arch get currentLinuxArch =>
    abi.current == Abi.linuxArm64 ? Arch.arm64 : Arch.x86_64;

/// Returns the Flutter build output architecture directory for Linux (`x64` or
/// `arm64`).
String get currentLinuxBuildArchDir =>
    abi.current == Abi.linuxArm64 ? 'arm64' : 'x64';

/// Returns the primary release artifact arch name for the current Linux host.
String get currentLinuxReleaseArtifactArch => abi.current == Abi.linuxArm64
    ? primaryLinuxArm64ReleaseArtifactArch
    : primaryLinuxReleaseArtifactArch;

/// Returns the supplementary release artifact arch name for the current Linux
/// host.
String get currentLinuxSupplementArtifactArch => abi.current == Abi.linuxArm64
    ? linuxArm64SupplementArtifactArch
    : linuxSupplementArtifactArch;

/// A reference to a [Linux] instance.
final linuxRef = create(Linux.new);

/// The [Linux] instance available in the current zone.
Linux get linux => read(linuxRef);

/// A class that provides Linux-specific functionality.
class Linux {
  /// Linux apps track their version in a json file at
  /// data/flutter_assets/version.json.
  File linuxBundleVersionFile(Directory bundleRoot) => File(
    p.join(bundleRoot.absolute.path, 'data', 'flutter_assets', 'version.json'),
  );

  /// Reads the version from a Linux Flutter bundle.
  ///
  /// Linux executables do not have an intrinsic version number. Because of
  /// this, version info is stored in a json file at
  /// data/flutter_assets/version.json.
  String versionFromLinuxBundle({required Directory bundleRoot}) {
    final jsonFile = linuxBundleVersionFile(bundleRoot);
    if (!jsonFile.existsSync()) {
      throw Exception(
        'Version file not found in Linux bundle (expected at ${jsonFile.path})',
      );
    }

    return _versionFromVersionJson(jsonFile);
  }

  String _versionFromVersionJson(File versionJsonFile) {
    final json =
        jsonDecode(versionJsonFile.readAsStringSync()) as Map<String, dynamic>;
    final version = json['version'] as String;
    final buildNumber = json['build_number'] as String;
    return '$version+$buildNumber';
  }
}
