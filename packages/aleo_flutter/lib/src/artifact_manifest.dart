/// Build-time artifact manifest: the prebuilt `aleo_rust` native-library assets
/// this plugin version bundles, pinned to a GitHub Release tag and verified by
/// SHA-256.
///
/// This file is the **integrity anchor** (PR6 spec §5): the Android Gradle
/// `fetchAleoNative` task (`android/build.gradle`) and the iOS podspec
/// (`ios/download_artifact.sh`) read the URL/SHA-256 from here and verify the
/// downloaded asset against it before bundling. A same-origin checksum is not an
/// anchor — the hash must be pinned in the package, here.
///
/// The build scripts parse these as plain `const String NAME = '...'` literals
/// (no string interpolation), so keep them literal and flat.
///
/// VERSION TRIPLE-BINDING (spec §5, easy-to-miss #1): this plugin version ↔ the
/// [aleoFfiReleaseTag] it downloads ↔ the Rust `ffi_abi_version` baked into that
/// build must all line up. The scripts fetch a PINNED tag, never "latest";
/// [aleoFfiAbiVersion] is asserted against `AleoLib.expectedAbiVersion` in the
/// package test, and the native library's own `ffi_abi_version` is the runtime
/// backstop.
library;

/// The native ABI version the bundled library must report. Matches
/// `AleoLib.expectedAbiVersion` (aleo_dart) and the Rust `ffi_abi_version`.
const int aleoFfiAbiVersion = 1;

/// The GitHub Release tag the bundled artifacts come from. Namespaced with the
/// `aleo_ffi-` prefix so it does not collide with other monorepo packages'
/// future releases (spec §7.3).
const String aleoFfiReleaseTag = 'aleo_ffi-v1.0.1';

/// iOS: the dynamic `AleoRust.framework`, packaged as an `AleoRust.xcframework`
/// (device arm64 + simulator arm64/x86_64 fat), zipped.
const String aleoIosArtifactUrl =
    'https://github.com/fxwalletOfficial/fx-wallet-packages/releases/download/aleo_ffi-v1.0.1/AleoRust.xcframework.zip';

/// Android: the three per-ABI `<abi>/libaleo_rust.so` (arm64-v8a, armeabi-v7a,
/// x86_64), zipped.
const String aleoAndroidArtifactUrl =
    'https://github.com/fxwalletOfficial/fx-wallet-packages/releases/download/aleo_ffi-v1.0.1/libaleo_rust-android.zip';

/// SHA-256 (lowercase hex) the downloaded iOS asset must hash to.
///
/// Pinned to the published [aleoFfiReleaseTag] release asset
/// (`AleoRust.xcframework.zip`). The build scripts verify the downloaded asset
/// against this value before bundling. (An all-zero value is treated as "unset"
/// and forces the LOCAL-override path; see `pr6a-impl-notes.md`. Re-pin with
/// `tool/pin_artifact_sha.sh` whenever the release is rebuilt.)
const String aleoIosArtifactSha256 =
    '0b683951f97b85bb333e024947f6b34b2504432ae1dc81d25ecb940b1b2a0136';

/// SHA-256 (lowercase hex) the downloaded Android asset must hash to. See
/// [aleoIosArtifactSha256].
const String aleoAndroidArtifactSha256 =
    'd8cf0effe7861637494a862834514285b9ba661ee4c81e43ac56fd77880d5aa2';
