# #109 BTC 热签、冷签与 PSBT 互操作

按 [#109](https://github.com/fxwalletOfficial/fx-wallet-packages/issues/109) 和 [#106](https://github.com/fxwalletOfficial/fx-wallet-packages/issues/106) 2026-12-12 的原始清单验证。2026-12-17 追加的 I17 单独跟踪。

## 2026-12-21 I17 找零顺序补验

按[退回意见](https://github.com/fxwalletOfficial/fx-wallet-packages/issues/109#issuecomment-7903571160)复用 [Legacy 双输入样本](psbt/btc_interop.json)。将原第二个输出移至首位，输入仍为 60,000 和 60,001，输出依次为本账户找零 39,000、外部付款 80,001，手续费 1,000。金额均按对应链的最小单位计。

在 `packages/crypto_wallet_util` 执行 `dart test test/transaction/btc_change_test.dart -r expanded`。相同的 [8 项回归](transaction/btc_change_test.dart)在 `65b6614` 上通过 2 项、失败 6 项，修复后全部通过。

- PSBT 的 `transferAddress` 与 `payments.single['address']` 指向同一外部收款地址，`transferAmount` 为 80,001。全部输出都是本账户地址时保留首笔输出作为自转账的地址和金额。
- GSPL 的 `payments` 只保留外部付款，`payAmount` 为 80,001，`amount` 仍为 119,001。提供找零地址时只排除一笔脚本和金额均匹配的输出。地址无效或不匹配时保留付款，未提供地址的旧请求仍只按末笔金额判断。

**另做的离线 UR 回放**使用 `bc_ur_dart 0.1.30` 和本地修复版 SDK，未连接设备或广播。以下两条路径都先对请求执行 `encode()`、`UR.decode()` 和 `fromUR()`，签名后对回包执行同样的往返。

1. BTC 使用 `PsbtSignRequestUR` 和 `PsbtSignatureUR`。按 FxWallet 入口将请求中的 PSBT 字节转为 Base64 再传入 `PsbtTxData.fromHash`，按原请求验签并组装回包。
2. DOGE 使用 `GsplSignRequestUR` 和 `GsplSignatureUR`。以样本对应的合成账户和路径 `m/44'/3'/0'/0/0` 填写找零地址、路径及金额，解码后用 `GsplTxSigner` 绑定网络。回包保留找零信息和两个输入的签名，验签前恢复未随 UR 传输的 `isSigned` 标记。

两条路径的收款、找零、手续费和输出顺序均符合预期。两个输入都通过验签，分别替换任一输入的签名后验签失败。清空签名脚本后，交易与确认时的未签名原文逐字节相同。旧设备互操作和双端真机验收仍按 #109 第四项跟踪。

## 2026-12-19 本地基线

旧版为 [main 7853541](https://github.com/fxwalletOfficial/fx-wallet-packages/commit/7853541e2faf59bd5444ec4884879fb798e03712)，候选为本工作树。包版本均为 `crypto_wallet_util 2.2.0`，使用相同的依赖锁文件。环境为 Windows、Dart 3.13.7、test 1.31.1、blockchain_utils 6.0.0。

| 证据 | 结果 |
| --- | --- |
| [编解码](psbt/compact_size_test.dart) 与 [交易互操作](psbt/btc_interop_test.dart) 两个文件，同一套 61 项 | 旧版 18 项通过、43 项失败，候选 61 项通过。多个边界会触发同一缺陷 |
| SDK 关联回归 | 229 项通过，已含上述 61 项。改动的 Dart 文件定向分析通过 |
| FxWallet 调用端 | 隔离加载候选 SDK，BTC 五个文件 55 项通过，共用构建器的 GSPL 回归 8 项通过 |
| 旧版 SDK 回放 | pub.dev 2.2.0 和候选相互读取请求与回包。两边均逐输入验签成功，组装结果与各自签名端的原始交易字节一致 |

## 兼容范围与独立对照

- [BIP174](https://bips.dev/174/) PSBT v0 支持原始字节视图与副本、大小写及带空格的 hex、Base64（含没有 `/` 和 `=` 的合法样本，以及省略末尾填充的样本）。`serialize()` 仍返回 hex，每个映射结束时只写一个零。保留 [历史样本](psbt/data.json) 原文，Legacy 和 Taproot 旧请求均多一个尾部 `00`。只在全部映射完整后兼容该单字节，重新输出时移除它。拒绝未知 PSBT 尾部和截断输入。重复键仍取最后一个值，普通交易解析仍保留尾部字节。
- 热签与 PSBT 使用同一套 CompactSize，沿用热签的 UInt53 上限。读取非最短编码仍按实际前缀宽度前进，写入长度使用最短编码。覆盖 252、253、254、65535、65536、跨 32 位和截断，检查输入输出计数、脚本、见证、键和值的长度，以及视图前后相邻字节。
- [双输入向量](psbt/btc_interop.json) 覆盖 Legacy、原生 P2WPKH 和嵌套 P2SH-P2WPKH。每笔使用两个不同的父交易，均花费第 2 个输出，输入 60000 和 60001 sat，收款 80001 sat，找零 39000 sat，手续费 1000 sat。核对前序哈希、金额、账户、[BIP143](https://bips.dev/143/) 摘要、签名顺序、sequence、locktime 和去除签名后的原文。不同签名器可能生成不同的有效 DER，分别验签并比较同一份回包组装出的交易。
- 六组单输入 Legacy 样本覆盖 OP_PUSHDATA1、空输出脚本、单个 OP_0、带见证的父交易，以及父交易其他 OP_RETURN 输出中 OP_PUSHDATA4 的长度字段或数据不完整。后两组按原字节保留，核对父交易原文、去见证后的 txid 和最终签名交易。被引用的输出和交易外层长度仍严格检查。直接调用 FxWallet 的 `coldPsbtSignFacts` 均得到收款 59000 sat、手续费 1000 sat，错误父交易仍被拒绝。
- 原生 P2WPKH 组装回包时，只有见证输出、只有完整父交易、两者一致三种情况均得到相同的签名交易。提供完整父交易时逐输入校验 txid 和输出索引。见证输出与父交易的金额或锁定脚本不一致时拒绝组装，即使签名符合其中一份数据。
- 双输入回包的第 2 个输入使用另一账户对正确摘要的签名。bitcoinjs-lib、原生 P2WPKH 的 `getSignedTransaction()` 及 Legacy 的 `PSBTSigner.sign()` 均拒绝对应反例。Legacy 底层单独调用 `toBroadcast()` 仍只负责组装，调用方须先执行 `verify()`。
- `PSBTSigner.sign()` 以 `tx.origin.hex` 中的原始 PSBT 为准，只取回包签名。覆盖找零替换、错误父交易、缺签、Taproot 前序金额变化和跨输入复用签名。调用端仍负责账户授权、冻结确认计划、设备会话和广播。嵌套见证验证范围为交易构建与外部签名装配，未增加冷签支持类型。
- [生成脚本](psbt/generate_btc_interop.cjs) 使用 Node.js 24.18.0、bitcoinjs-lib 6.1.7 和 tiny-secp256k1 2.2.4。独立验过历史 Legacy 1 个输入、Taproot 3 个输入及对应交易，重新生成的向量与保存的 JSON 一致。另用同一独立实现验过两版 SDK 生成的双输入 Legacy 回包。只使用仓库样本和合成数据。

## 复现

在 `packages/crypto_wallet_util` 下运行。对照旧版时，在隔离目录取上述基线代码，并放入相同的两个新测试、`btc_interop.json` 和原有 `data.json`。Dart 测试无需 Node。

```powershell
dart test test/psbt/compact_size_test.dart test/psbt/btc_interop_test.dart
dart test test/psbt test/transaction/btc_test.dart test/transaction/bch_test.dart test/transaction/ltc_test.dart test/transaction/doge_test.dart test/gspl test/transaction/btcb2_test.dart test/utils/ecpair_schnorr_test.dart test/wallet/wallet_network_regression_test.dart
```

需要重建独立向量时，使用隔离的 Node 依赖目录。

```powershell
npm install --prefix .dart_tool/interop109 --ignore-scripts --no-audit --no-fund bitcoinjs-lib@6.1.7 tiny-secp256k1@2.2.4
$env:NODE_PATH = (Resolve-Path .dart_tool/interop109/node_modules).Path
node test/psbt/generate_btc_interop.cjs
```

## 调用端与待验

FxWallet [55fba21a6b](https://github.com/fxwalletOfficial/fx-wallet/commit/55fba21a6b754428e240045c569fce6fa8b550e5) 的 `pubspec.lock` 和 `.dart_tool/package_config.json` 均指向 pub.dev 2.2.0。仅在隔离测试目录将 SDK 解析路径指向候选，使用 `flutter test --no-pub --dart-define=NET=test --dart-define=ENV=dev`。Android 和 iOS 共用以下 Dart 入口。

| 入口 | 定向测试 |
| --- | --- |
| `btc_fixed_transaction_plan.dart`、`btc_hot_signer.dart` | `btc_fixed_transaction_plan_test.dart`、`btc_hot_sign_test.dart` |
| `psbt_sign.dart`、`key_vault_cold_btc_psbt_signing.dart` | `psbt_sign_test.dart` |
| `btc.dart`、`key_vault_external_btc_psbt_signing.dart` | `key_vault_external_btc_psbt_signing_test.dart`、`btc_keystone_external_route_test.dart` |
| 共用构建器的外签装配 | `gspl_cold_external_route_test.dart` |

- [ ] Android、iOS 分别使用接入候选的测试包验证热签、扫码冷签和外签，记录包版本及 SDK 提交。核对确认金额、找零、手续费与最终原文。
- [ ] 旧冷钱包实机双向扫码。记录设备和版本，确认旧端可读规范请求，新端可识别旧回包并逐输入验签。现有证据为历史样本和 SDK 双向回放，尚无对应实机结果。
- [ ] 实施 PR、候选提交、CI、发布、正式接入、业务验收分别回填。本地未改调用端锁文件。若旧设备依赖额外尾字节，暂停接入并回退到已锁定的 pub.dev 2.2.0，保留失败样本再评估。
