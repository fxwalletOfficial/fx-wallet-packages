# #107 历史钱包恢复与地址网络复验

[退回意见](https://github.com/fxwalletOfficial/fx-wallet-packages/issues/107#issuecomment-7879752548) · [第一批记录](issue_107_baseline.md)

## 升级与恢复

- 已有账户优先读取保存的原始链名、完整派生路径、地址前缀和网络。用 `restoreLegacyMnemonicWallet` 传原始输入、原配置和本地记录的 `expectedAddress`。只比较完全相同的地址，失败不写入、不换路径重试。没有可信原地址时，保留旧记录，先核对原始配置。不要用本次推导出的值作为预期地址。
- 新导入可显式传 `standard: true` 选择标准链名、别名和英文 [BIP39 NFKD](https://github.com/bitcoin/bips/blob/master/bip-0039.mediawiki) 输入。明确提供的 `walletSetting` 优先。默认恢复也接受现有多语言词表和校验和通过的原文。链名对应的路径或前缀有歧义、规范化或合并空白会改变输入时，默认入口拒绝继续。SC/SCP 保留 28、29 词入口。
- 这些检查适用于 SDK 的通用恢复入口。底层各链的 `fromMnemonic` 和已有种子算法沿用历史语义。App 的 KeyVault 使用显式路径，不做数据库迁移、不改已有助记词或地址。旧版 FIL 大写派生的结果不含网络前缀，只用来比对原账户，不作为新收款格式。
- 旧版误用测试配置生成的 `ckb` / `ltc1p` 是主网地址。恢复时按原地址所属主网和原路径核对，不能把原记录直接替换成测试网地址。LTC Taproot 未指定配置时沿用 BIP86，已指定的 BIP44 或自定义路径保持原样。回退时保留原记录和派生参数，SDK 与 App 校验改动一起回退。
- LTC Taproot 仍通过 `LtcCoin.fromMnemonic(mnemonic, savedSetting, true)` 恢复，核对保存的原地址后才可使用。通用的 `ltc` 入口生成普通地址。两个旧版本中大写配置生成普通地址时报错，但 Taproot 能得到有效的主网地址，因此大写配置也必须保留旧路径。
- CKB 恢复只派生一次。在相同网络、标准单签锁和相同公钥下，分别生成短地址、新全地址和旧版 type 全地址。仅返回与本地记录逐字相同的格式。不同的锁脚本即使参数相同也拒绝。仅有地址格式校验通过，不能证明持有该账户。
- 通过链名或路径获取 CKB、LTC、FIL 配置时，每次返回独立配置。修改另一个钱包的网络不影响原钱包、后续恢复或默认校验。显式传入的 `walletSetting` 仍由调用方持有，需要独立切网的两个钱包不能共用同一个可变对象。
- 通过 `getMnemonicWallet`、`restoreLegacyMnemonicWallet` 和 `getPrivateKeyWallet` 使用内置默认配置时，每次导入都有独立的设置和网络参数。公开的 `chainConfigs` 和部分查询结果仍可能共享对象。需要独立配置时可直接用对应链的构造函数，例如 `BTCChain().testnet`。自定义注册项和显式传入的设置保留原有优先级。
- 未提供显式配置时，标准助记词导入、私钥导入和地址校验统一识别 `kas` / `kaspa`、`kls` / `karlsen` 的大小写变体。配置查询保留旧版路径与前缀。旧版支持的短名仍按原始配置和地址恢复，旧版不支持的 `KASPA`、`Karlsen` 等全名变体不会自动改用短名路径。新助记词账户使用这些拼写时需显式指定 `standard: true`。`XBT` 仍对应 BTCB2，SC 和 SCP 仍是不同的钱包类型。
- SDK 2.2.0 中，`getChainConfig('Karlsen')` 和 `getChainConfig('KARLSEN')` 返回空前缀、`BTC_PATH` 的配置。如果旧账户以 `karlsen` 导入并显式使用该配置，助记词和私钥都会生成 `kaspa:` 地址。恢复时保留原配置，核对原地址。该地址不能用作 Karlsen 收款地址。

## 对照方法

从 `b3fa2fb` 和 `7853541` 分别取出 SDK，在相同依赖下使用公开 BIP39 128 位全零熵样本和合成标量 1。两版均得到下表中的旧行为。固定预期见[恢复测试](wallet/mnemonic_recovery_test.dart)和[地址测试](address/ckb_ltc_network_test.dart)。

| 入口 | 两个旧版本的现象 | 本次验收条件 |
| --- | --- | --- |
| SOL | 大写误用非全硬化路径，抛出 FormatException | 大小写均恢复到 `m/44'/501'/0'/0'`，地址为同一公开向量 |
| DOT | 默认 sr25519 派生不使用 BIP44 路径 | `dot`、`Dot`、`DOT` 均直接恢复到旧版同一地址 |
| TRX、XRP、FIL、ETH、CKB | 大写走 `m/44'/0'/0'/0/0`，小写分别用 195、144、461、60、309 | 标准导入按链派生，旧版原地址可复原，错误地址拒绝 |
| KAS/KLS、XBT | KAS/KLS 短名使用历史回退路径，XBT 与 BTCB2 一致 | 短名可按历史恢复或显式按全名导入，XBT 账户保持一致 |
| ETH 全角空格 | 校验失败却恢复出 `0x1a65…2b9d` | 默认中止，标准导入得到 `0x9858…da94`，按旧值恢复仍能精确匹配 |
| CKB | 主、测试配置都接受同一主网短地址，都拒绝生成的长地址 | [RFC 0021](https://github.com/nervosnetwork/rfcs/blob/master/rfcs/0021-ckb-address-format/0021-ckb-address-format.md) 的短地址、旧全地址和新全地址按网络验证，拒绝错误编码、校验和及网络 |
| LTC Taproot | 指定测试网仍得到主网地址。传入 `getChainConfig('LTC')` 或 `LtC` 的配置走 `m/44'/0'/0'/0/0`，小写配置走 `m/44'/2'/0'/0/0` | 保留两种路径，按 [Litecoin 网络参数](https://github.com/litecoin-project/litecoin/blob/master/src/chainparams.cpp) 生成并校验 `ltc1p` / `tltc1p`，切网公钥不变 |

独立预期使用 Python bip-utils 2.9.3 的 BIP32、SLIP-0010、各链地址编码器和 P2TRAddrEncoder。CKB 用 hashlib.blake2b 对压缩公钥作 32 字节摘要，个性化参数为 `ckb-default-hash`，取前 20 字节作为 args，再按不同格式编码。全角空格的旧版对照复用历史 Dart 代码单元截断行为，标准对照使用 NFKD。KAS/KLS 短名以旧版本输出为兼容基线。

### 旧版账户逐项比对

用同一公开样本运行 173 组调用。默认入口遍历 `Wallet` 中除 `NONE` 以外的名称和 `xbt`、`kaspa`、`karlsen`，各取小写、大写、首字母大写。SOL、TRX、XRP、FIL、CKB、ETH、LTC、KAS、KLS、BTC、TAPROOT、XBT 另传同名主网和测试网配置，LTC 再查 Taproot。最后核对 `eth`、`ETH`、`sol`、`fil`、`ckb` 的全角空格输入。两版旧代码和已发布 2.2.0 的地址、公钥或异常类型逐项一致。

| 旧版成功的 137 组 | 对照结果 |
| --- | --- |
| 106 组 | 公钥和地址均相同 |
| 6 组 | CKB 和 LTC Taproot 显式测试网的 3 种拼写均保留公钥，修正为测试网前缀及其校验和 |
| 25 组 | 默认拦截。按旧输入和原地址恢复，25 组地址及公钥均一致。若强制 `standard: true`，25 组公钥均变化 |

25 组包括 TRX、XRP、FIL、ETH、CKB、ALPH、ICP 的大写和首字母大写，KAS、KLS 的短名各 3 种拼写，以及上面的 5 组全角空格输入。ALPH、ICP 和非标准输入的兼容预期取自两个旧版本。旧版失败的 36 组中，6 组现在可用，分别是 SOL 的两种大小写变体，以及 LTC 两种大小写变体显式指定主网或测试网配置的普通地址。

CKB 的通用校验、`checkBech32` 和 `Script.fromAddress` 共用解码逻辑。解析脚本时可传 `prefix` 约束网络，省略时识别两网。标准单签解析不截取其他锁的参数。

在包目录运行以下 6 个定向测试文件，提交前复验全部 152 项通过，变更的 14 个 Dart 文件静态分析通过。

```sh
dart test --concurrency=1 test/address/address_test.dart test/address/ckb_ltc_network_test.dart test/wallet/mnemonic_recovery_test.dart test/wallet/public_api_compatibility_test.dart test/wallet/fil_private_key_test.dart test/transaction/ckb_test.dart
```

### SDK 收敛后的定向复验

- 使用意大利语 BIP39 全零熵样本，默认恢复的 ETH 地址与 `b3fa2fb`、`7853541` 和 bip-utils 2.9.3 一致。错误校验和、全角空格和重复空格均不能直接导入。
- CKB 新全地址的脚本类型只接受 `data`、`type`、`data1`。序列化复用相同映射，`data1` 保留为 `02`。地址和原始脚本均拒绝 `data2`，旧全地址格式标识 `0x04` 仍可恢复。
- 在 SDK 源码 SHA-256 为 `dd8735610e60d276445c4b1b7565e1a8921ae91d06930792d86c67db5f219e82` 时执行下面的命令，34 项通过。5 个本次改动的 Dart 文件静态分析通过。下方双端结果对应收敛前记录的 SDK 版本。

```sh
dart test --concurrency=1 test/wallet/mnemonic_recovery_test.dart test/address/ckb_ltc_network_test.dart test/transaction/ckb_test.dart
```

## App 接入和入口（首次双端复验）

App 基于 `fx-wallet@fbc61c739`，SDK 基于 `fx-wallet-packages@7853541`，首次验证时均包含本地补修。App 用本地 `pubspec_overrides.yaml` 在已有覆盖项下加入 `crypto_wallet_util` 的相对路径 `../fx-wallet-packages/packages/crypto_wallet_util`。通过 `pubspec.lock` 和 `.dart_tool/package_config.json` 核对来源。包版本仍标记为 2.2.0，公开的同版本不包含本补修。配套 App PR 使用 SDK 的固定 Git 提交复验，具体提交和结果见 PR。正式版发布后可移除覆盖并同步更新依赖和锁文件。

本地 SDK 源码 SHA-256 为 `2fea758bf2062073dc42c237a781a0720eeb0ab1dbc725cad8167815a876cb8d`。在包目录依次拼接 `pubspec.yaml` 和 `sorted(Path('lib').rglob('*'))` 下全部文件的原始字节计算。App 的 `test/utils/crypto/address_entry_test.dart` SHA-256 为 `1851028c78d83e5ba62ccd17fe238225b85c5bf61ccee4ba12f9c96e11036ddf`。

- 旧 App 批量文本解析误收 SDK 15 条无效样本中的 9 条，分布为 SOL 2、XRP 1、TRX 1、FIL 5。该 App 基线已含 CKB 校验和修复。LTC 和 CKB 的纯地址扫码仍允许错误网络进入表单。
- 使用相同的 App 源码和公开样本，分别加载已发布 2.2.0 和本地 SDK。使用 `FxHDWallet.getPublicKeyData` 比对 SOL、TRX、XRP、ETH、FIL、CKB、LTC、BTC、Kaspa 和 Karlsen，账户索引为 0、1、7。30 组派生路径、地址及 xpub 字段的摘要一致。没有修改已有账户或数据库。
- 内置测试环境的 CKB、FIL 仍生成主网格式，LTC 的网络参数仍指定 `ltc`。切换远端展示标记 `isRemoteTestnet` 后，原收款地址仍通过校验。显式设置本地 `ChainFeature.TESTNET` 时验证 CKB 和 FIL 测试网收款格式。FIL 的 EVM 地址随收款网络转换为 `f410f` 或 `t410f`，回填后按本次转换结果预览。
- 保留旧版 App 能识别的 Filecoin ID、actor 和 BLS 收款格式。按 [go-address](https://github.com/filecoin-project/go-address/blob/master/address.go) 区分 ID 数值范围与各协议负载。actor 和 BLS 合成样本分别使用从零递增的 20、48 字节，校验和由 Python hashlib 独立计算。委托地址保留 SDK 的 EAM 支持。
- 入口测试使用 16 个正确地址和 24 个无效或错误网络地址。扫码经过 `TransferCodeFactory.process` 的纯地址分支、路由返回和 `ScanAddressResult.amountFor`。手输执行 `onInputChanged` 并核对最终表单，TRX 仅执行本地地址判定，跳过在线激活查询。地址簿检查编辑控制器的错误提示和保存按钮，批量文本检查解析后实际收款行。
- 另用模拟识别帧驱动 `ScanQRPage`，检查 FIL 转账和 CKB 地址簿能回填正确地址，且错误网络不能覆盖已有内容。测试未使用真实相机、写入实际地址簿或广播交易。
- 复跑时使用 Flutter 3.47.9 和 Dart 3.13.7，在 App 目录运行 `flutter test --no-pub integration_test/address_entry_test.dart -d <模拟器ID> --dart-define=NET=test --dart-define=ENV=dev`。保持测试包与用户真实数据隔离。

## 首次双端复验结果

两端均使用上面的本地 SDK，调试包运行时断言 `NET=test`、`ENV=dev`。每端 10 项测试包括构建参数、显式测试链、远端标记切换、扫码页实际回填和 6 条链各自的四个收款入口。

| 平台 | 扫码回填前校验 | 手输 | 地址簿 | 批量转账 | 测试结果 |
| --- | --- | --- | --- | --- | --- |
| Android 16 模拟器，API 36 | 40/40 | 40/40 | 40/40 | 40/40 | 10/10 通过 |
| iPhone 17e 模拟器，iOS 27.3 | 40/40 | 40/40 | 40/40 | 40/40 | 10/10 通过 |

每个入口均接受 16 条合法样本，拦截 24 条错误样本。其中 [SDK 样本](address/data/address.json) 的 SOL、TRX、XRP、FIL 和 CKB 共 15 条无效地址在批量转账的误收数从 9 降至 0。另对显式的 CKB、FIL 和 LTC 测试网配置执行反向校验，拒绝带主网标识的地址，FIL 的无网络前缀 EVM 地址仍可使用。

首次双端复验时，SDK 的恢复、网络、地址、CKB 交易解析和公开 API 定向用例 149 项通过。模拟器构建期间，SC 的一项后台测试触发自身 30 秒超时。关闭模拟器后，保持原配置重跑，串行全测 1,253 项全部通过。变更文件 `dart analyze` 通过，全包有 4 条既有测试代码的 `avoid_print` 提示。

App 的 `flutter analyze --no-pub` 通过。本地 `test/utils/crypto/address_entry_test.dart` 9 项通过，双端集成另加一项运行环境断言。本轮 App 全测中途停止，未启动后续 `sc_wasm` 分组。中断时 Flutter 测试进程的两个加载任务报通道关闭错误，未计入上述定向结果。

```sh
flutter test --no-pub test/utils/crypto/address_entry_test.dart --dart-define=NET=test --dart-define=ENV=dev
```
