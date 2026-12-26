# Keystone protobuf generation

Run from `packages/bc_ur_dart`. The checked-in bindings use [protoc 29.3](https://github.com/protocolbuffers/protobuf/releases/tag/v29.3) and [protoc_plugin 21.1.2](https://pub.dev/packages/protoc_plugin/versions/21.1.2). The reference run used Dart 3.13.7. The generator resolves `protobuf 3.1.0` in its own cache. The package uses `protobuf 4.2.0` at runtime.

## Check or regenerate

Put `protoc` and `dart` on PATH. Install the generator once in a separate cache so it cannot change another project's global tools.

```bash
(export PUB_CACHE="$PWD/.dart_tool/protoc-cache" && dart pub global activate protoc_plugin 21.1.2)
PUB_CACHE="$PWD/.dart_tool/protoc-cache" bash proto/generate.sh --check
```

The check collects all `.proto` files under `proto/keystone` in sorted path order, generates into a temporary directory and compares the whole tree with `lib/src/gen/keystone`. After adding or editing a schema, repeat with `--write` to update bindings. Review any stale files reported by the comparison. Do not hand-edit or format generated Dart.

On Windows, use the same versions and run the equivalent command in PowerShell from the package root. Use a fresh output directory for comparison.

```powershell
$env:PUB_CACHE = "$PWD\.dart_tool\protoc-cache"
dart pub global activate protoc_plugin 21.1.2
protoc --version
$out = New-Item -Type Directory -Path "$env:TEMP\keystone-$(New-Guid)"
$root = (Resolve-Path proto).Path
[string[]]$schemas = Get-ChildItem "$root\keystone" -Recurse -File -Filter *.proto |
  ForEach-Object { $_.FullName.Substring($root.Length + 1).Replace('\', '/') }
[Array]::Sort($schemas, [StringComparer]::Ordinal)
protoc --plugin="protoc-gen-dart=$env:PUB_CACHE\bin\protoc-gen-dart.bat" --dart_out="$out" --proto_path=proto @schemas
git diff --no-index -- lib/src/gen/keystone "$out\keystone"
```

## Compatibility check for [#134](https://github.com/fxwalletOfficial/fx-wallet-packages/issues/134)

At `611df79`, all 28 outputs from the seven schemas matched byte for byte. With `protobuf 4.2.0`, these 54 tests passed both before and after clean generation.

```bash
dart test test/models/keystone_*_test.dart test/models/sc_v2_wire_protocol_test.dart test/golden_vectors_test.dart
```

Keep the current runtime. In an isolated `protobuf 6.1.0` trial, the old `PbList` constructor failed to compile. `protoc_plugin 25.1.0` generated 21 files, changing all 21 and omitting seven `.pbserver.dart` files. The SDK's Cosmos bindings still blocked UR compilation. Track that migration under #134 before changing either package. If generation drifts or any UR vector changes, restore the schemas, generated tree and runtime constraint together and rerun the check.
