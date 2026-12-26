# #132 冷热签一致性

对照基线为 [SDK main efa9686](https://github.com/fxwalletOfficial/fx-wallet-packages/commit/efa9686711af0b015235dfcedcc6e105061c64ac)。使用仓库的公开向量及合成样本，离线验证到交易组装。包清单仍为 `crypto_wallet_util 2.2.0`，测试时用提交号区分版本。

送验时 [App 3.9.0 的锁文件](https://github.com/fxwalletOfficial/fx-wallet/blob/27c639ef0cb81aa4bc81f6a00a758afc54bf3d13/pubspec.lock#L438-L445) 仍指向 pub.dev 上已发布的 `2.2.0`，尚未接入本次提交。

## 在调用端使用

本地签名继续调用原来的 `sign()`。外签从 `package:crypto_wallet_util/transaction.dart` 导入以下入口，传入已确认的交易和所选账户的压缩公钥。每次确认使用一个独立请求。

```dart
final cosmos = CosmosSigningRequest(cosmosData, publicKey);
// 将 cosmos.message 和 cosmos.signMode 交给已授权的签名会话。
final txRawHex = cosmos.applySignature(compactSignatureHex);

final xrp = XrpSigningRequest(xrpData, publicKey);
// 对照 xrp.message，按设备实际返回的格式选择一个入口。
final result = signedBlob == null ? xrp.applySignature(derHex) : xrp.applySignedBlob(signedBlob);
final blob = result.signedBlob;
```

- Cosmos 的 `message` 是待签原文的十六进制表示。请求固定消息、手续费和公钥，外签接收 64 字节紧凑签名并直接返回 TxRaw。模拟交易的占位签名不能用于这个接口。
- XRP 的 `message` 包含 STX 前缀。附签时验证 DER 签名，收到完整交易时再逐字节比对本地组装结果。用 `signedBlob` 取得完整交易。为兼容旧接口，`signature` 和 `toBroadcast()['tx_blob']` 仍只含签名。
- Cosmos 和 XRP 的外签请求成功附签后拒绝再次使用。原热签入口每次调用重新准备交易。SC/SCP 继续使用 `validateForSigning` 和 `applySignatures`，已签交易拒绝二次写入。
- 调用端仍负责账户归属、确认快照、授权、设备会话、取消及广播。交易或账户变化后应丢弃旧请求，重新确认。SDK 发包、App 锁定版本和真机验收分别记录。

## 对照结果

| 范围 | 旧版基线与独立对照 | 本次核验 |
| --- | --- | --- |
| [BLAKE2b 与 HNS](utils/blake2b_test.dart) | 旧版单次计算的缓冲区和流式结果截取长度均固定为 32，新增向量中 5 项失败 | Python `hashlib.blake2b` 对照 1、4、20、32、64 字节摘要、分块偏移、复用和个性化。HNS 两网地址、[两条签名路径](transaction/hns_test.dart)及带密钥样本保持一致 |
| [Cosmos](transaction/cosmos_test.dart) | 旧版 Kava 已签交易作字节基线。用 Python 按 protobuf 字段独立编码 270 字节 SignDoc，SHA-256 为 `4cef22bd295e42fe0dcb9ad2fec06365700cb6dd96d3f366657ad08c5c634d2f` | 热签和外签 TxRaw 一致。覆盖 IBC denom、超大整数、默认 gas、费用副本、错误签名和重复附签。检查银行转账与手续费的整数单位，其他消息仍由各消息类型处理 |
| [SC](transaction/sc_test.dart) 与 [SCP](transaction/scp_test.dart) | SC 对照已有 JS 摘要、Go FFI 和 WASM。SCP 对照 JS 单输入向量，并用 Python 按协议编码双输入及倒序签名位置，逐个计算 BLAKE2b-256 | 金额、摘要、签名位置和导出内容一致。SCP 每笔交易只编码一次公共部分，每个位置独立计算完整摘要。[异常回包](transaction/sc_signing_consistency_test.dart)不会造成部分写入 |
| [XRP](transaction/xrp_test.dart) | [独立生成的 18 组向量](transaction/data/generate_xrp_reference.cjs)覆盖 XRP、代币 Payment 及 TrustSet | 热签、外部 DER 和完整交易的原文、签名、交易字节及哈希一致。签名时拒绝负数或带小数的 drops，也拒绝编码后数值改变的代币金额，如 `10000000000000001` 被编码成 `10000000000000000` |
| [历史 PSBT 模型](psbt/psbt_test.dart) | 沿用旧版 BTC 和 Taproot 自转账样本、兼容尾字节及 [bitcoinjs 离线对照](psbt/btc_interop_test.dart) | 模型往返后的未签名交易和重复组装结果保持一致。两组付款及手续费分别为 10000 / 1011 和 1000 / 2780 聪 |

本次新增的 Cosmos 和 XRP 金额校验只在签名流程生效。`CoinExt.isPositive` 和 `isValid` 保留原有数字解析行为。`XRPHelper.xrpDecimalToDrop` 仍会截去不足 1 drop 的部分，例如 `0.0000001` XRP 换算为 0 drops。签名入口只能校验收到的 drops，调用方需在换算前检查原始金额精度。

## 复验和回退

在 `packages/crypto_wallet_util` 下执行 `dart analyze lib test`、`dart test -j 1` 和 `flutter test --no-pub`。Dart VM 串行运行可避免 SC 资产加载测试临时修改进程工作目录时，其他套件无法读取相对路径样本。

本次没有修改依赖或设备协议。按链回退时，Cosmos 和 XRP 需各自连同恢复工具函数行为的后续提交一起回退。若需整体回退，恢复到基线提交并同步回退使用新请求接口的调用代码。App 接入后需在 Android 与 iOS 实测授权、取消、扫码回包以及交易与确认内容的一致性。
