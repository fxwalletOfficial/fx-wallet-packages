# #134 · 分叉来源与 SC 构建记录

## SDK 2.2.0 的分叉

基线 `611df79`。`8956ff3` 以 subtree 方式导入 SDK，历史标识为 `434f163`。表中 Dart 包版本是核对目录、源码与许可证时使用的公开归档。路径重合数以本地 Dart 文件为分母，不能据此确定原始分叉提交。未核实的来源和许可保留在 [#134](https://github.com/fxwalletOfficial/fx-wallet-packages/issues/134) 跟踪。

| 本地目录 | 来源与许可线索 | 主要本地变更 | 定向覆盖行 |
| --- | --- | --- | ---: |
| bitcoin_base_hd | [bitcoin_base 3.0.3](https://pub.dev/packages/bitcoin_base/versions/3.0.3/license)，23/23 同路径，BSD-3-Clause | `dc6cd89` 适配 blockchain_utils 6，`524db7b` 裁剪无用代码 | 58/814（7.1%） |
| bitcoin_flutter | [bitcoin_flutter 2.0.2](https://pub.dev/packages/bitcoin_flutter/versions/2.0.2/license)，21/26 同路径，MIT | `c70484a` 测试网地址，`65b6614` 交易和见证序列化 | 839/1,721（48.8%） |
| cosmos_dart | [Alan 0.41.4+1](https://pub.dev/packages/alan/versions/0.41.4%2B1/license)，363/364 同路径，MIT | `e6edce6` 重命名 CosmosCoin，`31c9991` 调整导出。见 [生成对照](issue_134_protobuf.md) | 303/10,258（3.0%） |
| psbt | 最早可追溯到 `8956ff3`。上游版本及独立许可待确认 | `65b6614` 编解码和签名一致性，`90d1011` 前序输出校验与签名完整性 | 714/1,201（59.5%） |
| tweetnacl-dart | [tweetnacl 0.3.2](https://pub.dev/packages/tweetnacl/versions/0.3.2/license)，2/2 同路径，MIT | `0518b67` 引入，`7853541` 修正随机字节填充及长度检查 | 1,112/2,187（50.8%） |
| xrpl_dart | [xrpl_dart 4.0.1](https://pub.dev/packages/xrpl_dart/versions/4.0.1/license)，146/146 同路径，4.0.0 也匹配。本地文件头含 ISC、BSD-3-Clause，`ans1_raw_encoder.dart` 标注 MIT | `dc6cd89` 适配地址、签名和二进制序列化依赖 | 749/3,109（24.1%） |
| sia-wasi | `b36f789` 引入。[go.sia.tech/core v0.13.1](https://github.com/SiaFoundation/core/blob/v0.13.1/LICENSE) 为 MIT，桥接层来源见下 | `b96434a` 统一 WASI 和原生 V2 语义实现 | Go 语句 57.0% |

`go.mod` 模块路径引用 `siacentral/sia-lite-wallet-web/wasi`。该项目 [根许可为 AGPL-3.0](https://github.com/siacentral/sia-lite-wallet-web/blob/master/LICENSE)，当前 [wasm/main.go](https://github.com/siacentral/sia-lite-wallet-web/blob/master/wasm/main.go) 使用不同入口。仅凭模块名无法认定本地桥接代码的来源或许可，需向原作者核实。上表不将 SDK 根 MIT 许可套用于所有分叉。

## 定向覆盖率

Dart 3.13.7，coverage 1.16.0，以下 10 个文件共 160 项通过。按 LCOV 中各目录 `DA` 计数统计命中行和已报告可执行行，未加载文件不计入分母。Go 单列语句覆盖率，各项均不代表全量覆盖率。

```bash
out=$(mktemp -d)
dart test --coverage="$out/cov" test/transaction/{btc,xrp,btcb2,cosmos,sol}_test.dart \
  test/psbt/btc_interop_test.dart test/forked_lib/bitcoin_base_hd/keypair/ec_private_characterization_test.dart \
  test/forked_lib/xrpl_dart/{address/xaddress,keypair/xrpl_seed}_characterization_test.dart \
  test/forked_lib/tweentnacl-dart/sign_test.dart
dart --packages=.dart_tool/package_config.json "${PUB_CACHE:-$HOME/.pub-cache}/hosted/pub.dev/coverage-1.16.0/bin/format_coverage.dart" \
  --lcov --in "$out/cov" --out "$out/coverage.lcov" --report-on=lib
```

## WASM 复建

在包的临时副本执行，脚本会写入 `lib/src/transaction/sc/sc.wasm`。`go.mod` 声明 Go 1.24.2，工具链和实测为 go1.24.4 darwin/arm64。脚本设置 `CGO_ENABLED=0 GOOS=wasip1 GOARCH=wasm`，使用 `-buildmode=c-shared -ldflags="-s -w"`。

```bash
cd lib/src/forked_lib/sia-wasi
export GOTOOLCHAIN=local
go version
go mod download && go mod verify
go test -cover -run '^(TestOfficialVectorFullAndSemanticDigestsMatch|TestSemanticDigestMutations|TestSemanticParserFailsClosed)$' .
GOFLAGS='-trimpath -buildvcs=false' bash build_wasm.sh
shasum -a 256 ../../transaction/sc/sc.wasm
```

| 产物 | 字节 | SHA-256 |
| --- | ---: | --- |
| 仓库 `sc.wasm` | 4,006,146 | `f006876d29f11a6c7b156a6abab22a77ca8e9867e334577176ad8a7a2d3579c4` |
| 两个不同目录的去路径构建 | 3,994,389 | `bc67b22052020857b5a20ede5d24dd8e7135581362c8007780a924038139efce` |

不传上述 `GOFLAGS` 时，两个目录的产物哈希不同（`97384c8e…`、`b7c7aaf8…`）。三种重建产物均匹配官方交易摘要。去路径产物另通过 `sc_v2_semantics_test.dart` 的 7 项测试，包括原生 FFI 对照。未复现历史二进制的精确字节，保留仓库原件和原构建脚本。后续若跨目录哈希或参考向量不符，停止替换并恢复原产物。
