#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
mode=${1:---check}
if [[ "$mode" != --check && "$mode" != --write ]] || (( $# > 1 )); then
  echo 'Usage: bash proto/generate.sh [--check|--write]' >&2
  exit 2
fi

if [[ "$(protoc --version)" != 'libprotoc 29.3' ]]; then
  echo 'Expected protoc 29.3. See proto/readme.md.' >&2
  exit 1
fi
export PUB_CACHE="${PUB_CACHE:-$PWD/.dart_tool/protoc-cache}"
if ! dart pub global list | grep -Fxq 'protoc_plugin 21.1.2'; then
  echo 'Expected protoc_plugin 21.1.2. See proto/readme.md.' >&2
  exit 1
fi

out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
# Keep the input order stable because it determines generated import aliases.
protoc --plugin="protoc-gen-dart=$PUB_CACHE/bin/protoc-gen-dart" --proto_path=proto --dart_out="$out" \
  keystone/base.proto keystone/payload.proto keystone/transaction.proto keystone/sign_transaction_result.proto \
  keystone/chains/btc_transaction.proto keystone/chains/bch_transaction.proto keystone/chains/tron_transaction.proto

if [[ "$mode" == --write ]]; then
  mkdir -p lib/src/gen
  cp -R "$out/keystone" lib/src/gen/
fi
diff -qr lib/src/gen/keystone "$out/keystone"
