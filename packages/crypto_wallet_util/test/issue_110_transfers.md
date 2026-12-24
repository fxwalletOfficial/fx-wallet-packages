# #110 第一批转账一致性核验

范围为 ALPH、KAS 和 KLS 的单收款人普通及全额转账。基线是 [SDK main 4d4061e](https://github.com/fxwalletOfficial/fx-wallet-packages/commit/4d4061eb67f99a43bc7893e45c3e66f35be9dd48) 与 [FxWallet release/3.9.0 248c48c70](https://github.com/fxwalletOfficial/fx-wallet/commit/248c48c70ffc61e5e1328ad4d6838b8a0ed719cc)。不覆盖 #110 其余链。

## 调查结论

App 从确认时冻结的 `paymentInfo`、钱包身份、币种精度、Token 或 NFT 标识、扣费选项取得付款事实。建单接口沿用 `POST /wallet/{chain}/tx`。以下字段均来自一次建单响应。

| 链 | 原文与待签数据 | 旧入口的缺口 | 签名回包 |
| --- | --- | --- | --- |
| ALPH | 节点的 unsignedTx 放在 `rawTransaction`，摘要为 `txId` | 热钱包已有输入来源检查，SDK 单独调用会签入不匹配的 ID。回显的 `outputs` 无法证明真实收款内容 | 本地或 ALPH UR 返回 64 字节签名，广播携带原 unsignedTx |
| KAS | `messageToSign.transaction_kaspa` 内各输入的 `signatureScript` 在签名前存放摘要，顶层 `inputs` 提供前序输出 | 仅传子对象就丢失了前序金额和地址。逐输入直接回填时，后续失败会留下部分签名 | 本地或 GSPL 逐输入返回 Schnorr 签名。脚本为 `41`、64 字节签名、`01` |
| KLS | 同一字段结构，地址前缀为 `karlsen`，手续费按本次响应核对 | 与 KAS 共用签名实现。旧扫码脚本只按 Kaspa 地址处理 | 同样逐输入回填，旧 GSPL 路径需独立核对签名顺序和归属 |

首次刷新前，预填金额可能按缓存余额判为不足。KAS、KLS 还会在建单返回后按新余额重新判断是否扣费，导致确认页到账金额与本次订单不一致。ALPH 冷端仅解码交易并比较输入地址时，无法拒绝无效来源组、空输入输出和零手续费。

## 本次修复与验证边界

- ALPH 由 SDK 对原文字节重算 BLAKE2b-256，解码输入、公钥、来源组、手续费和输出。App 用 `checkTransfer` 核对发送人、收款人、最小单位数量和找零。单 Token 或 NFT 要求一个 Token 条目，随附主币按现有 App 转账约定限定为 0.001 ALPH。脚本交易、额外外部输出、带锁定时间或附加数据的输出不在本批范围。
- KAS、KLS 由 App 传入 `KasTransfer`。SDK 按 `(txId, vOut)` 匹配每一个前序输出，验证版本 0 的单账户 P2PK 付款、可选末位找零及输入输出差额，再按 SIGHASH_ALL 重算每个摘要。全部输入签名成功后一次回填。签名后改动交易会阻止导出。扫码回包按输入数量、顺序、脚本标记和发送人公钥验签。
- 三条链首次刷新余额后复核当前输入。KAS、KLS 等额预填仍按全额处理，建单后确认和签名沿用请求的扣费方式。
- ALPH 主币输入页直接展示最新余额。仅点击「全部」进入全额模式，沿用一次建单。`checkMaxTransfer` 要求单个纯主币收款输出，到账金额加手续费不得超过点击时的余额。签名前再次按确认页的精确到账金额核对交易原文。现有响应不能证明节点已选中全部可用输入。
- ALPH 入站扫码在展示前调用 `checkSourceAndFee`，核对签名账户、有效来源组、非空输入输出和正手续费。出站普通与全额转账还要求手续费和确认值完全一致。
- 出站付款推荐使用 `forTransfer`。从本地确认快照取得发送人、收款人、实际到账金额和手续费，金额与手续费均使用最小单位。不要从待校验的交易原文反推确认值。使用同一个签名器，先调用 `checkTxData()`，通过后调用 `sign()`，再用 `verify()` 核验签名。
  - ALPH 使用 `AlphTxSigner.forTransfer(wallet, tx, transfer: transfer)`。用本地 `networkId` 和确认值构造 `AlphTransfer`。Token 或 NFT 转账还需传入 `tokenId`。主币全额转账时，`amount` 填确认的实际到账金额，`maximumDebit` 填含手续费的扣款上限。
  - KAS 和 KLS 共用 `KasTxSigner.forTransfer(wallet, tx, transfer: transfer)`。构造 `KasTransfer` 时，`chain` 分别使用 `kaspa` 和 `karlsen`，`inputs` 传入本次建单的顶层前序输出列表，供 SDK 逐输入重算摘要。
- 旧入口保留兼容性。`AlphTxSigner(wallet, tx)` 会校验原文与交易 ID 的一致性及签名，无法比对已确认的收款人和金额。`KasTxSigner(wallet, tx)` 省略 `transfer` 时只校验给定摘要和签名，显式传入 `transfer` 时与 `forTransfer` 使用相同的校验。KAS 和 KLS 扫码发出前仍需用 `transfer.check(tx)` 核对交易。
- 缺少 `rawTransaction`、`txId` 或 KAS/KLS 原始输入的 `txId`、`vOut`、`address`、`amount` 时拒绝付款。现有 V1 建单已有这些字段。前序输出真实金额、归属、是否已花费和最终上链状态仍需节点或独立索引数据核实。遇到缺字段的部署应先确认服务版本与响应样本，不能降级为只签摘要。

## 可复核样本

| 测试 | 独立对照和负例 |
| --- | --- |
| [ALPH](transaction/alph_consistency_test.dart) | 合成 P2PKH 原文的地址与 ID 使用 Python Base58 和 hashlib 计算。替换摘要、来源组、公钥或签名，插入额外输出、尾部字节，截断或签后修改原文 |
| [KAS、KLS](transaction/kas_transfer_test.dart) | 两组独立合成向量使用 Python hashlib.blake2b 与小端字段生成摘要。同一交易的不同输出逆序消费，覆盖重复或缺失输入、错误金额、找零、手续费、摘要及回包错位 |
| [多输入原子性](transaction/kas_atomic_test.dart) | 模拟第二次签名失败，断言交易、原始摘要及广播状态均未部分提交 |

App 对应入口为 `algo_alph_btcb2_transfer_pending_admission_test.dart`、`account_transaction_engine_test.dart`、`key_vault_account_sign_test.dart`、`alph_sign_test.dart` 和 KeyVault 外部签名回包测试。使用本地 SDK 源码联调，正式依赖需待发布后再锁定。

## 建单验证记录

| 链 | 前期验证 | 仍待验证 |
| --- | --- | --- |
| ALPH | 真实余额、Pending 列表、普通及全额建单通过。全额实际支出低于余额时，确认页使用原文中的到账金额和手续费 | 真机扫码及双端入口 |
| KAS | 真实余额、Pending 列表、普通及全额建单通过，逐输入摘要匹配。测试期间服务偶发报错，重试后取得有效响应 | 服务稳定性及双端入口 |
| KLS | 服务返回 `40001 Invalid coins`，仅用模拟余额、空 Pending 列表及合成建单响应验证普通和全额转账 | 待服务支持后复测真实余额、Pending 和建单 |

上述真实建单止于未签名交易。本轮余额时序和冷签异常回归使用模拟数据，未广播。

## 余额刷新与冷签修复后的定向回归

- SDK 的 `alph_consistency_test.dart`、`kas_transfer_test.dart` 和 `kas_atomic_test.dart` 共 10 项通过。
- App 的转账页面、ALPH 冷签、账户交易引擎、ALPH 输入来源和提交快照共 5 个测试文件，88 项通过。覆盖等额预填、建单期间余额变化、空金额时的余额重绘、异常交易在冷签确认前被拒绝。
- SDK 和 App 本轮修改的 Dart 文件均通过静态分析。本轮未运行全量测试。

## 前期本地回归结果

- 在 SDK 包目录执行 `dart test --concurrency=1 --timeout=2m -r expanded`，1,421 项通过，包含本批 41 项定向测试。默认并行运行时曾出现 SC WASM 超时和三个钱包用例无法定位相对路径样本，串行复跑全部通过。改动范围的 `dart analyze` 通过。
- 使用 SDK 主分支加本批改动，App 的 `flutter analyze --no-pub` 通过。三条链相关的 15 个测试文件通过 210 项。另一次串行复跑通过 25 项，覆盖新增的 KLS 扫码精度与 ALPH NFT 提交检查，以及并行运行时超时的 iOS 配置检查。两次有重叠。
- App 按 CI 分组运行 `flutter test --no-pub --dart-define=NET=test --dart-define=ENV=dev`。常规组排除 `sc_wasm` 后通过 21,005 项、跳过 3 项、失败 3 项。单独串行执行 `sc_wasm` 组，69 项全部通过。常规组的三项失败为上述 iOS 超时与下述两项 EIP-7702 断言。全量测试期间继续收紧了 ALPH 来源组和 KLS 扫码输入检查，相关测试按最终代码另行复跑。
- App 的两个 EIP-7702 断言在上述两个未改动的 Git 基线上也失败。一个仍预期未签名交易解码抛错，另一个预期签名人与授权人不符时在 App 层抛错，主分支 SDK 在签名时已拒绝。未改动这两个断言。
- 另在临时目录使用 App 锁定的 `crypto_wallet_util 2.2.0`，仅叠加本次 ALPH、KAS、KLS 的 SDK 变更。App 的三条链、NFT 提交和两个 EIP-7702 测试文件合计 273 项通过。此结果用于隔离主分支已有改动，不能替代 SDK 正式发布后的复测。
