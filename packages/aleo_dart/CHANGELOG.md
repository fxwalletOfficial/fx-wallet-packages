# Changelog

## [Unreleased]

### Fixed

- `AleoNode.latestHeight()` now requests `block/height/latest` under the configured
  network. The old route returned HTTP 404 on the v2 API and blocked fee authorization.

### Changed

- `AleoProgram.contractExecution` / `contractFeeExecution` are now **authorize-only**
  and support **any program** (e.g. ARC-21 `token_registry`), not just
  `credits.aleo`. They return the serialized **authorization** (resp. fee
  authorization) for the wallet to send to its delegated prove server — proving is
  not done on device, so no proving keys are needed. A non-`credits.aleo` program's
  source and its import closure are fetched from the node; `credits.aleo` is built
  in (empty closure, no node fetch). The credits-only restriction now applies only
  to the **on-device proving** paths (`executeProgram` / `executeProgramProof`),
  which still reject a custom program with `unsupported_feature`. Method signatures
  are unchanged (source-compatible for downstream callers).
- `dart run aleo_dart:setup` no longer downloads a native library — it **fails
  fast** with guidance (build from source via `DyLib.getDyLibFromCargo`, or use
  the `aleo_flutter` plugin). Its only pinned source was a stale, GPL-era,
  ABI-incompatible artifact that the `ffi_abi_version` guard would reject. Removed
  the dead downloader machinery (`setup/cpu_architecture.dart`,
  `setup/library_locator.dart`); `setUpDynamicLibrary()` now throws.

### Fixed

- CI: `dart analyze` no longer fails the pipeline. Manual demo / integration
  scripts under `test/` (which depend on a live node and/or the gitignored
  `test/local/config.dart`) are excluded from static analysis.
- CI: FFI-backed tests now skip gracefully via `tryLoadAleoLib()` when the
  native `aleo_rust` library is unavailable (e.g. on CI), instead of failing at
  load time. Tests that broadcast real transactions are marked as manual
  integration tests.

### Added

- `AleoLib` + `IncompatibleNativeLibraryException`: the native library's
  `ffi_abi_version` is validated when constructing `AleoAccount`, `AleoRecord`,
  `AleoProgram`, or `ParameterProvisioner` (a bare `DynamicLibrary` or an `AleoLib`
  are both accepted). An incompatible or stale library now fails loudly at load
  time instead of mis-binding a renamed symbol or an argument slot.
- Mobile loading via `DyLib.getMobileDyLib`: Android opens the per-ABI
  `libaleo_rust.so` bundled in the app's `jniLibs`; iOS uses
  `DynamicLibrary.process()` for apps that link the library into their own process.
  Build them with `rust/build_android.sh` / `rust/build_ios.sh` (no runtime download
  in v1). (The `aleo_flutter` plugin instead bundles a dynamic `AleoRust.framework`
  and loads it via `AleoFlutter.load()`.)

### Changed

- The native FFI ABI is finalized and network-aware (Phase 4). Every network-typed
  export takes a `network` (`"mainnet"`/`"testnet"`); proving goes through
  `ParameterProvisioner` (preflight → download proving keys → the checked proving
  path), so a cold parameter cache is provisioned cleanly.
- **On-device proving is credits-only.** `executeProgram` and `executeProgramProof`
  reject a non-`credits.aleo` program with `unsupported_feature`, deterministically
  and before any node I/O (a custom program's on-device proving keys cannot be
  provisioned). The authorize-only contract paths (`contractExecution` /
  `contractFeeExecution`) are **not** restricted — see the entry above; they accept
  any program and delegate proving to the server.
- `DyLib`'s `getDyLibFromCargo` paths now point at the clean-room `aleo_ffi` crate's
  build output (`../../rust/aleo_ffi/target/release/`) instead of the GPL
  `aleo_rust` crate; the artifact filename is unchanged (`libaleo_rust`).

### Deprecated

- `setUpDynamicLibrary` (the runtime library downloader / `dart run aleo_dart:setup`):
  v1 does not download the native library at runtime. Build from source on desktop
  (`DyLib.getDyLibFromCargo`) or bundle at build time on mobile
  (`DyLib.getMobileDyLib`). Its pinned source is a stale GPL-era artifact.

## [1.0.0]

- Initial release in the fx-wallet-packages monorepo.
- Imported from the standalone aleo_dart repository with full git history.
- Aleo account / record / transaction APIs via FFI to the `aleo_rust` native library.
- `dart run aleo_dart:setup` fetches a prebuilt dynamic library for the host platform.
