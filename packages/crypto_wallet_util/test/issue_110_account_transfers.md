# #110 第三批转账一致性核验（APT、ALGO、SUI）

## 调查结论

三条链沿用现有建单响应。旧版 APT、ALGO 直接签名服务端提供的消息，SUI 直接签名服务端提供的摘要。ALGO 和 SUI 在鉴权结束后还会重新读取提交原文。原流程无法证明提交的字节就是用户确认并签名的字节。

## 验证责任

| 链 | SDK 从建单原文独立核验 | App 确认与提交 | 外部数据和限制 |
| --- | --- | --- | --- |
| APT | 解码 `aptosMessageToSign.transaction` 的 BCS RawTransaction，核对 Chain ID、框架入口、发送人、收款人、数量或对象、代币类型及最高 Gas 费用。用 SHA3-256(`APTOS::RawTransaction`) 拼接原文，比对 `to_sign_message` | 普通转账按输入金额核对。主币全额允许扣除原文中的最高 Gas 费用。确认后提交 `txHex` 中同一份原文、公钥和签名 | 余额、序列号是否仍有效、最终 Gas 消耗由外部服务或链上状态决定。仅覆盖钱包的单签框架转账、注册和对象转移 |
| ALGO | 解码 `messageToSign.transaction` 的 MessagePack，核对创世哈希、可选创世 ID、`pay` 或 `axfer`、发送人、接收人、金额、手续费和资产 ID。比对 `to_sign` 与 `TX` 加原文字节 | 仅全额主币扣费。区分资产转账与零金额自转注册。提交 `tx.transaction`、`signature`、`fromAddress` | 最低保留余额、资产注册状态和有效轮次需要外部状态。转账与注册入口不接受未请求的备注、租约、改密钥、清户、代扣或成组操作 |
| SUI | 解码 `messageToSign.tx_byte` 的 Base64 TransactionData，核对付款人、Gas 所有人、拆分金额、接收人及找零。每次合币须直接或间接用于本次拆分。`ValidDuring` 存在时核对完整链标识。以 BLAKE2b-256 对三个零字节和原文求摘要，比对 `messageToSign.transaction` | 确认对象 ID 或可见的 Move 类型。只提交同一份 `tx_bytes`、`publicKey` 和 `signature` | 普通 Coin 对象引用没有类型，需要可信对象查询才能独立核对资产类型。Gas 预算不能代替模拟费用或退款。仅解析现有单收款转账命令组合 |

App 在确认和提交时复用冻结的订单、账户、输入金额、精度、收款人、资产和扣费选项。三条链均使用单个 64 字节 Ed25519 分离签名，无恢复位。SDK 核对签名标量、原文发送人的公钥归属和签名，成功后才写入签名状态。App 在组装提交数据前再次核验回包。ALGO 公钥取自原文的 `snd`，APT 和 SUI 使用签名回包的公钥。

## 网络和资产标识

当前 App 两套 API 环境的这三条链均使用主网。SDK 默认按主网校验，测试网由调用方显式选择，不能由订单指定。标识来源为 [Aptos ChainId](https://github.com/aptos-labs/aptos-core/blob/main/types/src/chain_id.rs)、[Algorand Genesis ID 和 Hash](https://dev.algorand.co/arc-standards/arc-0006/) 和 [Sui ChainIdentifier](https://github.com/MystenLabs/sui/blob/main/crates/sui-types/src/digests.rs)。SUI 原文没有链标识时无法独立核对网络，保留现有格式兼容。

App 以十进制数字比较 ALGO 资产 ID，忽略前导零。Move 类型比较时补齐地址并忽略泛型分隔符周围的空白，保留模块名和类型名的大小写。

## 可复核样本

`transaction/account_transfers_test.dart` 使用 Aptos TypeScript SDK、algosdk、Mysten Sui SDK 离线构造的合成交易，预期签名由 Node Ed25519 独立生成。原文及公开签名位于 `transaction/data/`。负例覆盖域或摘要不符、恶意附加动作、错误钱包、签名长度或标量异常、签后原文变化。App 在账户交易引擎、KeyVault 和签名器中覆盖确认快照、普通与全额、注册、代币与 NFT、导入私钥和 APT 子账户。

App 使用真实后端查询余额、交易历史并建单，三条链各验证余额加载前预填、刷新后手输和全额转账。9 个场景均通过，样本没有待确认转出。确认页、交易原文与待签消息核对至签名请求入口。SUI 实单均有 `ValidDuring`，无该字段的路径由离线样本覆盖。未对实单签名或广播，未验证设备和链上执行。
