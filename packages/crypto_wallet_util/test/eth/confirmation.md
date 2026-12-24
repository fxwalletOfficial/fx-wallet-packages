# #108 第二阶段验证记录

本次验证基于第一阶段提交 `2b38db3`。SDK 和 UR 使用工作区源码，版本号仍分别为 `crypto_wallet_util 2.2.0` 和 `bc_ur_dart 0.1.30`。本次改动尚未发布。

## 跨链和兑换

[`evm_transactions.json`](evm_transactions.json) 中带 `preview` 的三笔合成交易由 ethers 6.15.0 编码、解码和签名。各笔的 `unsigned`、`digest`、`signed` 和 `sender` 分别作为待签原文、摘要、签名交易和签名人的独立预期值。

| 场景 | 确认页展示 | UR 往返与签名 |
| --- | --- | --- |
| Meson `0xc11d9ecb` | 两个代币地址，索引依次为 7、13 | 原文、摘要、签名交易、签名人一致 |
| Relay `0x2d9fb478` | 两个嵌套调用，分别保留 `0x012300` 和空字节、金额及失败标志 | 四项一致 |
| ParaSwap `0x5e94e28d` | 动态元组中的金额 `12345678901234567890`、路径 `0x000123` 和空许可 | 四项一致 |

在两个包目录分别运行 `dart test test/eth/transaction_vectors_test.dart` 和 `dart test test/models/eth_transaction_vectors_test.dart`。SDK 验证展示前后待签字节及签名，UR 验证直接构造、扫码解析与签名回包。UR 将三笔交易都识别为合约调用。

## FxWallet 调用端

使用 FxWallet `3.8.0+1`（`9b2474604`）的应用代码，在临时 Flutter 测试工程中分别加载 App 锁定的发布包和本地包。环境为 `NET=test`、`ENV=dev`。未改动 App 依赖，未广播交易。

| 用例 | 锁定的发布包 | 本地包 |
| --- | --- | --- |
| Meson、Relay、ParaSwap 各一笔 | Meson 索引误读成 160，Relay 调用为空，ParaSwap 通过 | 三笔通过 |
| Meson 和 ParaSwap 各一组未知、过短和缺参数据 | 未知调用没有明确提示 | 两组都返回完整 `rawData` 和 `error`，不展示部分参数 |
| `uint256[3]` 实传 `[1,2]` | V4 仍生成签名 | 原始 JSON 保留，V1、V3、V4 均未签出，V4 返回 `AbiArrayLengthError` |

跨链使用 `BridgeTransactionInfo.parseData`，兑换使用 `convertBigIntToString` 和 `SwapTxModalSessionCoordinator.getDecodedData`，冷签使用 `ethOfflineSignCallDisplay`。用 web3dart 3.0.3 对 UR 解析后的原文计算摘要并恢复签名人。缺项用例还检查了 `ethOfflineSignTypedDataDisplay` 和直接、扫码两条路径上的 SDK 签名入口。

## 接入与待验

- 展示只读原交易。遇到未知选择器、无效偏移、截断、不支持的类型或无法解释的尾部数据时，展示完整原文和提示。现有 Across 样本末尾有 8 字节附加内容，按此规则处理。
- App 接入时需在 Android 和 iOS 验证实际页面、扫码和取消操作。固定数组缺项应停止签名，保留原文，提示“信息不完整，请回原应用补齐后再继续”。当前签名页部分异常只记日志，仍需核验可见提示。
- 如需回退，可恢复第一阶段提交对应的展示与编码逻辑。发布包仍存在上述缺项和误读问题，回退后需保留调用端拦截。
