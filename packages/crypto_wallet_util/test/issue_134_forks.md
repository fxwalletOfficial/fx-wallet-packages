# #134 · 分叉来源与 SC 构建记录

## SDK 2.2.0 的分叉

基线 `611df79`。`8956ff3` 以 subtree 方式导入 SDK，历史标识为 `434f163`。表中 Dart 包版本是核对目录、源码与许可证时使用的公开归档。路径重合数以本地 Dart 文件为分母，不能据此确定原始分叉提交。未核实的来源和许可保留在 [#134](https://github.com/fxwalletOfficial/fx-wallet-packages/issues/134) 跟踪。

| 本地目录 | 来源与许可线索 | 主要本地变更 | 定向覆盖行 |
| --- | --- | --- | ---: |
| bitcoin_base_hd | [bitcoin_base 3.0.3](https://pub.dev/packages/bitcoin_base/versions/3.0.3/license)，23/23 同路径，BSD-3-Clause | `dc6cd89` 适配 blockchain_utils 6，`524db7b` 裁剪无用代码 | 58/814（7.1%） |
| bitcoin_flutter | [bitcoin_flutter 2.0.2](https://pub.dev/packages/bitcoin_flutter/versions/2.0.2/license)，21/26 同路径，MIT | `c70484a` 测试网地址，`65b6614` 交易和见证序列化 | 839/1,721（48.8%） |
| cosmos_dart | [Alan 0.41.4+1](https://pub.dev/packages/alan/versions/0.41.4%2B1/license)，363/364 同路径，MIT | `e6edce6` 重命名 CosmosCoin，`31c9991` 调整导出。见 [生成对照](issue_134_protobuf.md) | 303/10,258（3.0%） |
| psbt | SDK 1.0.18 已含源码，指向 noncelab/coconut_lib 0.6.x。上游 LICENSE 含 MIT 和 Commons Clause v1.0，原始提交待确认 | `65b6614` 编解码和签名一致性，`90d1011` 前序输出校验与签名完整性 | 714/1,201（59.5%） |
| tweetnacl-dart | [tweetnacl 0.3.2](https://pub.dev/packages/tweetnacl/versions/0.3.2/license)，2/2 同路径，MIT | `0518b67` 引入，`7853541` 修正随机字节填充及长度检查 | 1,112/2,187（50.8%） |
| xrpl_dart | [xrpl_dart 4.0.1](https://pub.dev/packages/xrpl_dart/versions/4.0.1/license)，146/146 同路径，4.0.0 也匹配。本地文件头含 ISC、BSD-3-Clause，`ans1_raw_encoder.dart` 标注 MIT | `dc6cd89` 适配地址、签名和二进制序列化依赖 | 749/3,109（24.1%） |
| sia-wasi | `b36f789` 引入 Go 源码。依赖 [go.sia.tech/core v0.13.1](https://github.com/SiaFoundation/core/blob/v0.13.1/LICENSE) 为 MIT，桥接层来源及许可待确认 | `b96434a` 统一 WASI 和原生 V2 语义实现 | Go 语句 57.0% |

### PSBT

- **引入记录**　[变更日志](https://github.com/fxwalletOfficial/fx-wallet-packages/blob/fe83458da091d55cdbee3c72df9471d429b2e3a5/packages/crypto_wallet_util/CHANGELOG.md#L393-L416) 在 1.0.18 增加 PSBT 签名，1.1.0 记录分叉。核对 pub.dev 归档，1.0.0 至 1.0.17 的 `lib/src/forked_lib/psbt/` 下均无 Dart 源码。[1.0.18](https://pub.dev/api/archives/crypto_wallet_util-1.0.18.tar.gz) 的 `network/bitcoin_network.dart` 仍保留 `part of '../../coconut_lib.dart'`。
- **上游对照**　比对当时已发布的 coconut_lib 0.6.0 至 0.8.1。仅统一换行后，SDK 1.0.18 的上述文件及 `utils/{converter,ecc,hash}.dart` 与 [0.6.2](https://pub.dev/api/archives/coconut_lib-0.6.2.tar.gz) 的 `lib/src/` 下对应文件一致。`transaction/partially_signed_bitcoin_transaction.dart` 第 476–625 行与 [Nonce Lab 源码第 527–676 行](https://github.com/noncelab/coconut_lib/blob/1447f2ca9b65eac075601b3bed61c3878d1ec092/lib/src/transaction/partially_signed_bitcoin_transaction.dart#L527-L676) 一致。这 150 行在所查 0.6.x 中均连续匹配，在 0.7.0 至 0.8.1 中未完整匹配。上游 0.6.0+1、0.6.1 和 0.6.2 的 13 个同路径文件在这三个版本间完全相同。未能取得旧仓库 `434f163` 之前的引入记录，无法锁定原版本或提交。
- **许可与待决风险**　[Nonce Lab 的 LICENSE](https://pub.dev/packages/coconut_lib/versions/0.6.2/license) 在 MIT 后附 Commons Clause v1.0，要求保留版权、许可和附加条款通知。若产品或服务的价值全部或主要来自该软件功能，条款对有偿提供这类产品或服务设有限制。条款范围写为与 Coconut Wallet 关联的文件，需确认涵盖哪些移植文件、分发时应补哪些声明及实际使用是否触及该限制。

### sia-wasi

- **引入记录**　[#22](https://github.com/fxwalletOfficial/fx-wallet-packages/pull/22) 的 `sc.wasm` 已含 `main.signingState`、`main.unsignedV2TransactionJSON`，模块名以 `/wasm` 结尾，未见上游提交号。[b36f789](https://github.com/fxwalletOfficial/fx-wallet-packages/commit/b36f789367cc72bc8bb5e5871579964d336f962d) 新增 `transactions.go` 和 `main_cgo.go`，模块名以 `/wasi` 结尾。README 仅称从 Sia 官方代码精简，未标明原文件、版本或许可。同次提交的原生库经 `go version -m` 查到 SDK 父提交 `bac8555` 和 `vcs.modified=true`，无法据此定位上游。
- **上游对照**　按 `go.mod` 的 `github.com/siacentral/sia-lite-wallet-web/wasi` 核对 SiaCentral 仓库。引入前的 [wasm/main.go](https://github.com/siacentral/sia-lite-wallet-web/blob/39ad46aaaa373cdbed7f25cfcfe87d41b46cf05f/wasm/main.go#L109-L149) 使用 JS 回调，和 [本地实现](https://github.com/fxwalletOfficial/fx-wallet-packages/blob/b36f789367cc72bc8bb5e5871579964d336f962d/packages/crypto_wallet_util/lib/src/forked_lib/sia-wasi/transactions.go#L11-L57) 有相同的 `WholeSigHash` 调用。查至 `39ad46a` 的主线历史，未找到 `wasi/` 目录记录，37 个版本的 `wasm/main.go` 均未找到 `unsignedV2TransactionJSON` 或 `process_sc_transaction`。
- **许可与待决风险**　尚无法区分桥接代码是自行编写还是改写自第三方。需引入者确认原始文件、提交及授权。若复用了 SiaCentral 代码，需核实其 [AGPL-3.0](https://github.com/siacentral/sia-lite-wallet-web/blob/39ad46aaaa373cdbed7f25cfcfe87d41b46cf05f/LICENSE) 对分发和提供源码的要求。SDK 与 core 的 MIT 许可均不足以确定桥接层的许可。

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
