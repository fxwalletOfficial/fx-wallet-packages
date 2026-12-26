# #134 · DOT / AHP 地址兼容性

`611df79` 的 `ss58 ^1.1.2` 解析为 `1.3.1`，单独试升 `2.0.1`。App 3.9.0（`27c639ef0`）的 DOT 和 Asset Hub Polkadot 都走 `AddressType.DOT` 与 `DotCoin`，默认前缀为 0。SDK 用 `DotCoin.publicKeyToAddress` 编码，解码直接验证依赖的 `Address.decode`。

| 合成向量 | 1.3.1 与 2.0.1 |
| --- | --- |
| 0x80–0x9f，前缀 0 | DOT/AHP 相同的 48 位地址，解码后公钥及前缀一致 |
| 相同公钥，前缀 42 | 另一个 48 位地址，正确保留前缀 |
| 0x00–0x1f，前缀 0 | 保留前导零，得到相同的 46 位地址 |
| 改变末位 | 两版都拒绝校验和错误 |

预期值由 Python `hashlib.blake2b` 计算 `SS58PRE` 加前缀与公钥的摘要，取前两字节作校验和，再独立执行 Base58 编码。Dart 3.13.7 执行 `dart test test/wallet/dot_ss58_test.dart test/wallet/dot_verify_test.dart`，两组均为 9/9。7 个公开入口共 1,166 个导出项的名称、种类、定义来源一致，最小调用方均能编译运行。

**既有边界**　同一向量用 App 的 `DOT_ADDRESS_REG` 对照，48 位通过、46 位被拒。两个版本结果一致。此处只核对编码与现有规则，未改收款校验，也未验证真机页面。

暂保留 `^1.1.2`。目前没有地址差异带来的升级收益，全量测试及应用端回归待验。后续主版本适配在 [#134](https://github.com/fxwalletOfficial/fx-wallet-packages/issues/134) 跟踪。若地址、公钥、校验和处理或消费者编译有变化，恢复原约束与 `1.3.1` 锁定版本。
