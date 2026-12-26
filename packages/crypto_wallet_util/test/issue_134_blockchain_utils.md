# #134 · blockchain_utils 主版本评估

**保留 `^6.0.0`（锁定 6.0.0）**。在 `611df79` 的独立副本只改此约束，分别解析为 7.1.0、8.0.1。8.0.1 还引入 `blockchain_utils_connector 0.1.1`。两个候选版本均无法编译导入 7 个公开入口的调用方，未进入交易运行时。

| 链 | 6.0.0 定向测试 | 7.1.0 | 8.0.1 |
| --- | --- | --- | --- |
| BTC | 19/19，含地址、PSBT、输入归属和 Taproot | 8 个错误，输出和交易序列化不再接受 `order` 命名参数 | 39 个错误，含拆分的导入路径、Base58Check 与密钥接口 |
| XRPL | 59/59，含两种密钥以及交易参考字节 | 10 个错误，地址解码结果、`ChainType` 参数及异常接口变化 | 46 个错误，另需处理曲线类型和编解码接口 |
| BTCB2 | 13/13，含多输入、子账户和外部签名校验 | 本链目录 0 个错误，共享依赖导致测试无法加载 | 5 个错误，涉及压缩公钥、签名类型、阶常量和 `Base58Decoder.checkDecode` |

错误数来自 Dart 3.13.7 对下列路径的静态分析，仅统计 `ERROR`，包括级联诊断。基线有 33 个已有的 `INVALID_ANNOTATION_TARGET` 警告，0 个错误。两个候选的三个测试文件均在加载时失败，不能据此判定任何一条链运行兼容。

```sh
dart analyze --format=machine lib/src/forked_lib/bitcoin_base_hd lib/src/forked_lib/xrpl_dart lib/src/transaction/btcb2 lib/src/wallets/btcb2.dart
dart test test/transaction/btc_test.dart test/transaction/xrp_test.dart test/transaction/btcb2_test.dart
```

后续在 [#134](https://github.com/fxwalletOfficial/fx-wallet-packages/issues/134) 按表逐链适配，保留旧版交易字节和验证结果作对照。8.x 的共享编译还涉及其他链，本次未修改。若消费者编译失败、地址或签名结果偏离参考向量，恢复原约束和 6.0.0 锁文件。未执行全量测试。
