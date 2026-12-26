# #133 内部导入与候选文件核查

以 `611df79` 为修改基线，按 `b3fa2fb` 复原原清单。30 份链配置和 `src/utils/address.dart` 改用内部定义，文档中引用的钱包类通过 `@docImport` 保留链接。移除 `rpc_request_methods.dart` 的自导出。后加入的 Nano 配置不在原清单中。

## 公开入口和调用方

Dart 3.13.7、macOS arm64。用 analyzer 10.2.0 分别解析每个入口的 `exportNamespace`，按入口、名称、元素类型、定义库和源文件 URI 排序比较。1,166 条记录逐条一致，入口之间重复导出的名称分别计数。另对照源码，排除导入指令和该条自导出后，32 份文件的实现均未改变。

| 入口 | 修改前 | 修改后 |
| --- | ---: | ---: |
| config.dart | 95 | 95 |
| cosmos_dart.dart | 381 | 381 |
| crypto_utils.dart | 334 | 334 |
| forked_lib.dart | 82 | 82 |
| transaction.dart | 174 | 174 |
| utils.dart | 68 | 68 |
| wallets.dart | 32 | 32 |

- 用 `dart compile exe` 编译独立调用方，分别从上述入口引用 `BTCChain`、`CosmosCoin`、`WalletSetting`、`PSBT`、`XRPTransaction`、`AddressUtils` 和 `Cosmos`。两版均为 6,059,552 字节，依赖文件集合及运行输出相同，二进制 SHA-256 不同。`example/transaction_example.dart` 也均编译成功，均为 7,274,336 字节，仅编译。
- XRPL 内部 `rpc_request_methods.dart` 和 `rpc.dart` 各自的 53 和 93 条导出保持一致。七个公开入口未导出 RPC 实现。离线注入 `RpcService`，两版 `ledger_current` 的 JSON-RPC 和 WebSocket 参数、模拟响应及 `post` 调用均验证通过。
- 修改文件静态分析通过。以下定向测试基线和修改后均通过 215 例。未运行全量测试。

```sh
dart test test/address/{address,ckb_ltc_network}_test.dart \
  test/wallet/{wallet_address_setting,wallet_network_regression,public_api_compatibility}_test.dart
```

## 候选文件

从七个入口、测试和示例出发，解析导入、条件导入、导出和 part 路径。对照两版引用图，并检查本仓库其余 Dart 调用方及 App 的 main（`95ba3cb7c`）、3.8.0（`16d76626a`）、3.9.0（`248c48c70`）快照。所查调用方没有直接引用以下路径。其他外部消费者无法穷举，全部保留。

| `lib/src/` 下的候选 | 来源和保留依据 |
| --- | --- |
| `forked_lib/cosmos_dart/proto/` 中的 250 份 | 均已存在于 `8956ff3` 导入的源码中。60 份 pb、78 份 pbenum、76 份 pbjson 和 36 份纯导出文件。175 份有生成标记和 proto 来源，另 39 份由同目录同名 Protobuf 文件交叉核对。仓库缺少原始 proto，无法确认完整再生成。组内有 243 条引用，组外无入边。 |
| `transaction/eth/lib/random.dart` | `5df920e` 引入的 Dart 工具类，无生成标记，未找到内部引用。 |
| `transaction/sol/v2/transactions/` 中的 `nonce_account.dart`、`nonce_information.dart`、`signature_pubkey_pair.dart` | `8956ff3` 导入的模型，无生成标记，未找到内部引用。 |
| `transaction/sui/tx_data.dart`、`transaction/sui/tx_signer.dart` | `8956ff3` 导入的源码，`4b623fc` 已从 `transaction.dart` 公开导出，签名器也直接引用数据模型。 |

回退时单独还原本次清理提交即可。XRPL 模型修复独立于此提交。
