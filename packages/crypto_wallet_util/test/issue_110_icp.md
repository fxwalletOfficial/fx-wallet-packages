# #110 ICP 主币转账一致性核验

本次覆盖现有 ICP Ledger 单收款普通和全额转账。建单仍使用 `/wallet/icp/tx`。两种钱包共用同一份原文解析结果。

| 阶段 | 数据来源 | 核验责任 |
| --- | --- | --- |
| 建单 | App 固定的钱包 ID、UID、地址、公钥、钱包类型和扣费选项 | App 从同一实例取得生成 Principal 的公钥和 `isStoic`，核对返回的签名模式。 |
| 原文 | `messageToSign.transaction` 中的 CBOR 请求及 Candid 参数 | SDK 仅接受现有 Ledger 的 `call / transfer`，核对发送人默认账户、收款账户校验和、正金额、正手续费、零 memo、空来源子账户和空创建时间。 |
| 确认 | 原文的到账额与手续费、表单输入和本轮建单快照 | App 按 8 位精度换算为 e8s，比对发送人、收款人、手续费和到账额。普通转账到账额等于输入值，全额转账扣除本轮手续费。余额刷新不改变已选的扣费方式。 |
| 待签 | 原文的七个请求字段和 `messageToSign.to_sign` | SDK 依照 [IC 请求 ID 规范](https://docs.internetcomputer.org/references/ic-interface-spec/https-interface/) 计算 request ID，包含 nonce 和过期时间。域分隔符与 request ID 拼接成 43 字节 challenge。 |
| 回包 | KeyVault 的签名、原始公钥、`isStoic` 和已冻结的交易 | SDK 绑定公钥、钱包类型、发送人和原文。App 再次按确认快照验签，只组装 `tx.transaction`、`tx.rawPublicKey`、`tx.signature` 和 `tx.isStoic`。 |

| 钱包 | 待签数据 | 原始公钥 | 单签位置与格式 |
| --- | --- | --- | --- |
| Plug | challenge 的 SHA-256，32 字节 | 65 字节未压缩 secp256k1 公钥 | 64 字节紧凑签名，依次为 r 和 s，校验标量并验签，无恢复位 |
| Stoic | 43 字节 challenge | 32 字节 Ed25519 公钥 | 64 字节分离签名，依次为 R 和 S，校验 S 并验签，无恢复位 |

## 验证与边界

- SDK 的 `transaction/icp_test.dart` 使用独立的 DFINITY Candid 和 Agent 合成向量，覆盖原文、待签数据、钱包归属、签名格式与签后改写。Plug 和 Stoic 都覆盖了类型表换序以及原待签消息失效的情况。
- 参数解析仅支持现有 Ledger `transfer` 的单个 [Candid DIDL](https://github.com/dfinity/candid/blob/master/spec/Candid.md#binary-format) 参数。类型表包含 `blob`、`Tokens`、`opt blob`、`TimeStamp`、`opt TimeStamp` 和 `TransferArgs` 六项。定义可以换序，引用须指向正确类型，记录字段 ID 必须严格递增。额外定义、其他调用和尾随数据均拒绝。
- 类型表换序后，同一笔转账的收款账户、金额与手续费相同，但请求 ID 会改变。SDK 始终用原始 `arg` 字节核对待签消息，不重排或重新编码参数。
- App 覆盖余额刷新、普通与全额确认、有效小数、钱包切换、鉴权期间订单变化、异常签名回包及错误提示。仅使用测试钱包和模拟数据。
- 余额、Pending 状态及请求时效依赖外部服务。服务端组装请求时必须保留签名覆盖的 `ingress_expiry`。如果重新计算得到不同值，原签名无法用于新请求。此次验证止于生成提交参数，未验证线上广播或链上执行。
