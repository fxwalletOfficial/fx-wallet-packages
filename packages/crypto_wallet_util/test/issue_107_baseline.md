# #107 第一批 SDK 验收记录

历史恢复、CKB、LTC 和 App 双端补验见[第二批记录](issue_107_recovery.md)。下文仅记录第一批交付。

本次验证密钥处理、随机字节和收款地址格式。旧版取自 [主分支 b3fa2fb](https://github.com/fxwalletOfficial/fx-wallet-packages/commit/b3fa2fbddf32f174786de161108dd49527be7c08)，修复版为本文所在提交。主分支、`e12cd9a` 与修复版对照 8 个文件共 314 项，较早六个提交沿用前 7 个文件共 285 项的记录。网络回归的 8 项测试按修复前版本分别列出。各版的包版本均为 2.2.0，使用相同的依赖锁文件和本目录的测试。环境为 Windows、Dart 3.13.7、test 1.31.1、blockchain_utils 6.0.0。

| 同一套测试 | 旧版 | 修复版 |
| --- | --- | --- |
| [XRP 交易](transaction/xrp_test.dart) | 10 项失败，均为前导零原始密钥 | 全部通过 |
| [钱包密钥](wallet/wallet_key_test.dart) | 5 项失败，涉及 XRP、ETH 和私钥导入 | 全部通过 |
| [助记词生命周期](wallet/mnemonic_lifecycle_test.dart) | 1 项通过，5 项失败 | 6 项全部通过 |
| [收款地址](address/address_test.dart) | 27 项失败，含链名大小写、网络及匹配集合检查 | 全部通过 |
| [底层密钥缓冲区](utils/key_buffer_test.dart) | 7 项失败 | 7 项全部通过 |
| [FIL 私钥导入](wallet/fil_private_key_test.dart) | 7 项通过，24 项失败 | 31 项全部通过 |
| [钱包默认配置、链名与网络切换](wallet/wallet_address_setting_test.dart) | 19 项通过，76 项失败 | 95 项全部通过 |
| [KAS/KLS 默认校验和私钥钱包配置](wallet/kas_address_test.dart) | 29 项失败 | 29 项全部通过 |
| 合计 | 131 通过，183 失败 | 314 通过，0 失败 |

## 公开 API 源码兼容性

[兼容性测试](wallet/public_api_compatibility_test.dart)沿用主分支 `b3fa2fb` 的两种调用写法。在 [4f8f027](https://github.com/fxwalletOfficial/fx-wallet-packages/commit/4f8f0279b7668ca13917c1787579acc2ddb373be) 上，测试文件因缺少 `privateKey` setter 和 FIL 回调类型不匹配而无法编译。在 `5e577cd` 上执行 `dart test test/wallet/public_api_compatibility_test.dart`，当时的两项测试均通过。

- `WalletType` 的 `wallet.privateKey = bytes` 调用当前钱包的 `initFromPrivateKey`。用合成私钥 1 和 `FiL` 测试网配置核对固定地址。修改输入或读出的字节不改变账户，`mnemonic` 为 `null`，再次赋值被拒绝且地址不变。
- `AddressUtils.checkFilecoinAddress` 可赋给 `bool Function(String, dynamic)`。标准 `WalletSetting` 的显式前缀优先，清空后恢复配置的网络。`0x` 地址沿用 EVM 校验。

## FIL 自定义配置对象

`checkFilecoinAddress` 也接受提供字符串属性 `prefix` 的旧版自定义类和 Dart Record。`f1` 指定主网，`t1` 指定测试网。原生和 EAM 委托地址共用 SDK 的网络、编码和校验和检查。缺少有效前缀时，两类地址均返回 `false`，即使自定义 `regExp` 匹配也不会放行。

用主网前缀和旧版正则构造同一个 Record，对照三个版本的校验结果。

| 样本 | 主分支 `b3fa2fb` | [5e577cd](https://github.com/fxwalletOfficial/fx-wallet-packages/commit/5e577cd35fb0fe5cdd930b907a561e38362eb5ef) | 修复后 |
| --- | --- | --- | --- |
| 合法 `f1` 和 `f410f` 地址 | 通过 | 误拒 | 通过 |
| 测试网 `t1` 地址 | 拒绝 | 拒绝 | 拒绝 |
| 错误校验和、前缀错位、截短的 EAM 地址 | 误放 | 拒绝 | 拒绝 |
| 合法 `0x` 地址 | 通过 | 通过 | 通过 |

执行 `dart test test/wallet/public_api_compatibility_test.dart --plain-name "Filecoin legacy configuration"`。新增 3 项在 `5e577cd` 上通过 1 项，主网和测试网用例均失败。修复后 3 项均通过，覆盖两种配置对象、两个网络、原生和 EAM 地址，并验证宽松正则无法绕过检查。

第一批定向测试共 332 项通过，包含原有 329 项和以上 3 项。另有 45 项相关交易回归通过。下文的旧版对照沿用各次验证的测试集合。

## KAS/KLS 全局配置隔离

`getChainConfigByBip44Path` 返回 `chainConfigs` 中的对象。在 [86b8bf8](https://github.com/fxwalletOfficial/fx-wallet-packages/commit/86b8bf843eabd68110f6a9cd686bb3b9038c1c4e) 上，私钥钱包设置 `wallet.prefix` 会改写全局前缀。将 Kaspa 切到 Karlsen 后，I15 的 Kaspa 样本没有匹配项，Karlsen 样本同时匹配两条链。反向切换也会污染全局配置。

现在仅当私钥钱包向全局 KAS/KLS 配置写入前缀时，才为当前钱包复制配置。初始化前的显式赋值仍在导入成功后生效，导入后可直接切换，清空覆盖值后恢复原链。其他钱包、后续按路径查询和全局地址校验不受影响。调用方自行创建的配置仍按引用使用。

- [新增 4 项回归](wallet/wallet_network_regression_test.dart#L69)覆盖两个方向、初始化前后赋值，每项检查主网与测试网。修复前 4 项均失败，修复后 4 项均通过。单测使用原 I15 样本断言两条链的完整匹配集合，并核对当前钱包的地址、原路径及共用原配置的另一个钱包。
- 另对每次切换复跑完整 I15 样本。修复前主网配置切换后仅 35/37 条合法地址匹配预期，修复后 8 组均为 37/37，43 条无效地址均被拒绝。地址格式规则保持不变。
- 在包目录执行 `dart test test/wallet/wallet_network_regression_test.dart --plain-name "global KAS/KLS settings"`。对照旧版时按文末步骤将 `$revision` 设为 `86b8bf8`，`$tests` 设为 `@('test/wallet/wallet_network_regression_test.dart')`。该文件原有 4 项在两版上均通过。
- 第一批 SDK 定向测试共 327 项通过，包含上表 314 项、随机数 5 项和网络回归 8 项。另有 BTC、BCH、KAS 相关交易测试 45 项通过。

## BTC 与 Taproot 默认校验、KAS 与 KLS 初始化前缀

[e42e19f](https://github.com/fxwalletOfficial/fx-wallet-packages/commit/e42e19fb9cbe95e7814d124430f8c165db9ae0a8) 修复 [#107](https://github.com/fxwalletOfficial/fx-wallet-packages/issues/107) 中的地址网络一致性，以及私钥导入对显式链前缀的处理。[4 项回归测试](wallet/wallet_network_regression_test.dart)在 [16ba88e](https://github.com/fxwalletOfficial/fx-wallet-packages/commit/16ba88e5ad7af15a950391ab93f4b8afab4346a6) 上均失败，修复后全部通过。

| 验收项 | 修复前 | 修复后 |
| --- | --- | --- |
| BTC、Taproot 默认钱包与链配置一致 | 两者直接创建或用私钥工厂创建时都接受 BCH 主网 CashAddr，按链名导入 Taproot 时也会误收 | 直接初始化、私钥工厂、按链名导入共 6 组，都接受已有的 5 条 BTC 合法样本，拒绝同一条 BCH 地址。BCH 主网仍接受该地址 |
| KAS、KLS 导入前显式选择另一条链 | `wallet.prefix` 在 `initFromPrivateKey` 后被原配置覆盖，两个方向均与主分支不一致 | 导入成功后使用所选前缀。固定公钥和地址与主分支一致，能通过对应地址校验和验签。恢复原配置后地址随之恢复 |

BTC 使用[原有地址样本](address/data/address.json)。KAS、KLS 复用下文的独立向量。显式指定的 `wallet.prefix` 仅在私钥初始化成功后同步到当前配置。未指定时保留调用方对 `setting.prefix` 的修改。未改历史钱包派生和助记词逻辑。

在包目录执行 `dart test test/wallet/wallet_network_regression_test.dart` 可复跑网络回归文件。对照修复前版本时，将下文复现步骤的 `$revision` 设为 `16ba88e`，将 `$tests` 设为 `@('test/wallet/wallet_network_regression_test.dart')`。最初的 4 项与上表 314 项及随机数 5 项合计 323 项，在 `e42e19f` 和 `86b8bf8` 上均通过。

## KAS/KLS 默认校验和私钥钱包配置

按 [#107](https://github.com/fxwalletOfficial/fx-wallet-packages/issues/107) 的链别名和地址网络要求，`checkKasAddress` 沿用主分支 `b3fa2fb` 的前缀匹配与校验和检查。更严格的地址格式校验及对应的 20 项测试已移出本 PR。短名、默认配置、私钥导入和 I15 原有样本断言均保留。

在该轮修复前的 [e12cd9a](https://github.com/fxwalletOfficial/fx-wallet-packages/commit/e12cd9a49ee7eb7c1eef63e97c74744c072fbfcc) 上，314 项中通过 285 项，失败的 29 项均来自下表。在包目录执行 `dart test test/wallet/kas_address_test.dart` 可单独复跑以下 29 项。

| 新增用例 | `e12cd9a` 通过 | 修复版通过 | 验收条件 |
| --- | ---: | ---: | --- |
| 默认 KasCoin | 0/1 | 1/1 | `KasCoin()` 与 `KasCoin.fromPrivateKey` 各自使用独立的 Kaspa 配置，拒绝 `abc`、Karlsen 地址及校验和损坏的 Kaspa 地址 |
| 私钥钱包前缀变更 | 0/28 | 28/28 | 直接初始化前修改配置，导入后原地修改、整体替换、反向切换或清空覆盖值，公钥、地址、地址校验和验签均与当前链一致 |

- **独立向量** 与下文的[短名测试](wallet/wallet_address_setting_test.dart)共用合成标量 1 对应的两条固定地址，按当前前缀核对公钥、地址和验签结果。
- **配置切换** 另遍历每条链的完整小写名称、8 种短名拼写及两套网络配置。每条链的 18 组均通过原地修改、配置替换及初始化前修改检查。写入 `wallet.prefix` 时，全局配置按上文规则隔离。显式共享同一份非全局配置的调用方仍共享修改。标准配置清空覆盖值后恢复原链，读取时保留配置中的空字符串。
- **派生对照** 用同一组公开助记词对照 `e12cd9a`，上述 36 组配置与直接调用 `KasCoin.fromMnemonic` 的 1 组样本，派生路径、前缀、公钥和地址均保持一致。此次未调整助记词逻辑，样本对照不覆盖全部历史钱包。

## 默认配置隔离、KAS/KLS 短名与 FIL 前缀恢复

同一套 285 项测试在 [3420075](https://github.com/fxwalletOfficial/fx-wallet-packages/commit/342007528f27ae6745bc21cfffc49f48a1c70fde) 上通过 263 项、失败 22 项。下表列出该轮新增的 30 项。在包目录执行 `dart test test/wallet/wallet_address_setting_test.dart test/wallet/fil_private_key_test.dart` 可复跑相关的 126 项。

| 新增用例 | `3420075` 通过 | 修复版通过 | 验收条件 |
| --- | ---: | ---: | --- |
| 默认私钥钱包配置隔离 | 0/11 | 11/11 | 修改一个钱包的网络或校验规则，其他钱包、后续导入和全局主网校验保持不变 |
| KAS/KLS 短名 | 4/13 | 13/13 | 默认和显式私钥导入与完整链名的公钥、地址一致，能验签，拒绝另一条链的地址、无效字符串和损坏的校验和 |
| FIL 清空显式前缀 | 4/6 | 6/6 | 主网和测试网双向覆盖再清空，三个私钥入口恢复原网络，两种校验入口核对原生和 EAM 地址 |

- **配置隔离** 分别用合成标量 1 和 2 创建默认私钥钱包。遍历 BTC、BCH、FIL 的全部大小写拼写，第一个钱包切网导致另一个钱包和后续导入一起切网的情况，各从 8/8 降至 0/8。DOGE 的共享配置从 16/16 降至 0/16，两套网络的地址版本仍相同。SOL、TRX、XRP 另测修改单个钱包的正则。显式传入的 `walletSetting` 仍按引用使用，调用方主动共享同一个对象时，其修改对所有持有者可见。
- **短名映射** KAS 与 KLS 各遍历 8 种拼写和两套网络配置。私钥导入匹配固定向量的组数分别从 16/16、0/16 变为 16/16、16/16，地址校验各从 0/16 变为 16/16。用 Node.js `node:crypto` 计算合成标量 1 的 secp256k1 公钥，将版本字节 0 与横坐标拼接后转成 5 位分组，分别按 `kaspa` 和 `karlsen` 前缀独立计算 8 个校验字符。固定地址见[短名测试](wallet/wallet_address_setting_test.dart)。
- **FIL 前缀** 遍历 8 种拼写及两套配置，清空覆盖值后的地址生成与校验从 14/16 组通过提升到 16/16。标准配置和回退配置均记住原网络，不回写调用方的空前缀。

用公开测试助记词对照 `3420075`，BTC、BCH、DOGE、SOL、TRX、XRP、FIL、KAS、KLS 各选小写、大写、首字母大写和两套配置，54 组的路径、公钥、地址或原有异常一致。KAS/KLS 短名查询的原路径和空前缀保留。此次未更改助记词逻辑、其他 13 条链的大小写校验、CKB、LTC 或 App。

## Taproot 校验、私钥钱包切网与 BCH 前缀

与 [79f2065](https://github.com/fxwalletOfficial/fx-wallet-packages/commit/79f20654f8c4a8cf2f9667f153377a103cc56923) 对照，285 项中通过 237 项、失败 48 项。其中以下 28 项测试失败 26 项。修复后全部通过。单独执行 `dart test test/wallet/wallet_address_setting_test.dart` 可复跑钱包配置的 95 项测试。

| 新增用例 | `79f2065` 通过 | 修复版通过 | 验收条件 |
| --- | ---: | ---: | --- |
| Taproot 默认配置与链名查询 | 0/4 | 4/4 | 默认使用 BTC 主网规则，拒绝错误网络、损坏的校验和及无效字符串。三种链名拼写选择测试网均生成 `tb1p` 地址 |
| 私钥导入后替换整个 `setting` | 2/20 | 20/20 | BTC、Taproot、BCH、DOGE、FIL 从默认钱包或测试网开始往返切换，公钥不变，地址匹配固定向量，通过当前配置校验 |
| BCH 只指定或只替换 `networkType` | 0/4 | 4/4 | `prefix` 为空或保留旧值时，按当前网络生成 `bitcoincash:` 或 `bchtest:`，拒绝另一网络，原配置不被改写 |

Taproot 固定向量独立于 SDK 计算。对合成标量 1，用 Node.js 的 `node:crypto` 计算 secp256k1 公钥，将其横坐标按 `TapTweak` 做带标签的 SHA-256，得到无脚本树的调整量。将调整量加到标量 1 后计算公钥，横坐标为 `da4710964f7852695de2da025290e24af6d8c281de5a0b902b7135fd9fd74d21`。用 `@scure/base` 2.5.1 的 Bech32m 对见证版本 1 和该横坐标编码，主网用 `bc`，测试网用 `tb`。

另遍历 BTC、BCH、FIL 的全部大小写拼写，从主网和测试网分别切到另一网络，核对小写链名下的目标地址并用新配置校验。三条链各从 2/16 组通过提升至 16/16。DOGE 两套配置的版本相同，双向切换均为 32/32。另从默认钱包换到大写链名的测试网配置，BCH 和 DOGE 读取地址不再抛出空值异常。

私钥初始化成功后才允许读取当前配置的备用网络或前缀。用公开测试助记词对照 BTC、Taproot、BCH、DOGE、FIL 的小写、大写、首字母大写和两套网络配置，30 组的路径、公钥、地址或原有异常与 `79f2065` 一致。本次未调整助记词预览和派生缓冲区隔离。

## 默认钱包地址校验与 BTC 家族私钥导入

同一套 285 项测试在 [f75142a](https://github.com/fxwalletOfficial/fx-wallet-packages/commit/f75142afc4254deb346202c58526c48985483fb9) 上通过 207 项、失败 78 项。

未传配置时，直接调用 `initFromPrivateKey` 和 `fromPrivateKey` 后使用钱包自身的 `setting` 校验[地址样本](address/data/address.json)。下表按每个入口分别统计。修复后两个入口和 `getPrivateKeyWallet` 均接受合法样本，拒绝无效样本，FIL 主网钱包也拒绝测试网原生和 EAM 委托地址。不同钱包使用独立的默认配置。

| 链 | 无效样本 | `f75142a` 每个直接入口误放 | 修复版误放 |
| --- | ---: | ---: | ---: |
| SOL | 3 | 3 | 0 |
| TRX | 3 | 2 | 0 |
| XRP | 2 | 2 | 0 |
| FIL | 6 | 6 | 0 |
| BTC | 3 | 3 | 0 |

BTC、BCH、DOGE 单测覆盖小写、大写、混合大小写，另用合成标量 1 遍历所有大小写拼写。每种拼写分别传入同名查到的主网、测试网配置。三个私钥入口均生成固定预期地址并通过同一配置的校验，才计为一组通过。

| 链 | 配置组数 | `f75142a` 通过 | 修复版通过 | 原问题 |
| --- | ---: | ---: | ---: | --- |
| BTC | 16 | 9 | 16 | 非小写配置选测试网仍生成主网地址 |
| BCH | 16 | 2 | 16 | 非小写配置缺少网络，读取地址抛错 |
| DOGE | 32 | 2 | 32 | 非小写配置缺少网络，读取地址抛错 |

预期地址用 Node.js 的 `node:crypto` 独立计算。将压缩公钥依次做 SHA-256 和 RIPEMD-160，BTC 以版本 0x00 和 0x6f 做 Base58Check 编码，DOGE 沿用仓库两套配置的 0x1e。BCH 将同一公钥哈希按 P2PKH 编码为 `bitcoincash` 和 `bchtest` CashAddr。BTC、BCH 分别用另一网络的地址反测，错误网络误放从各 14 组降至 0。DOGE 的两套配置使用同一地址版本，无法据此区分网络。

显式传入的 `networkType` 优先。非小写配置的备用网络只用于校验和私钥导入，不回写 `networkType`、前缀或派生路径。用公开测试助记词对照七条链的三种拼写及两套配置，共 42 组，派生公钥、地址或原有异常均与 `f75142a` 一致。此次未处理助记词预览、派生缓冲区所有权或其他链的大小写问题。

## FIL 地址校验

`checkRFC4648Base32` 沿用主分支 `b3fa2fb` 的实现。本轮仅移除直接调用该工具函数的一条断言，保留所在的 FIL 网络测试和 I15 的 [`xxf1…` 反例](address/data/address.json#L173)。`checkAddressValid` 和 `checkFilecoinAddress` 的实现与 [2822787](https://github.com/fxwalletOfficial/fx-wallet-packages/commit/2822787b1ae5db4903a07c11f0ffea561ec8bf49) 一致。复验时两个入口均拒绝该反例，17 项 FIL 网络测试全部通过。第一批 327 项定向测试及 45 项相关交易回归均通过。

同一套 285 项测试在 [bb4861c](https://github.com/fxwalletOfficial/fx-wallet-packages/commit/bb4861c120b8fcc06c03a7a887452b74b469f3ae) 上通过 188 项、失败 97 项，其中 15 项来自 [FIL 网络校验测试](address/address_test.dart)，76 项来自钱包配置测试，6 项来自 FIL 私钥导入测试。修复后 FIL 网络校验 17 项全部通过。

用 FIL 的 8 种大小写拼写分别查询主网和测试网。先使用原配置，再将主网配置的 `prefix` 改为 `t1`、测试网配置改为 `f1`。每种场景共 16 组，分别检查原生地址和 EAM 委托地址。下表按配置组计数。

| 场景 | `bb4861c` | 修复版 |
| --- | --- | --- |
| 原配置，通用入口 `checkAddressValid` | 16/16 组通过 | 16/16 组通过 |
| 原配置，专用入口 `checkFilecoinAddress` | 2/16 组通过，仅小写 `fil` | 16/16 组通过 |
| 显式切网，通用入口 | 2/16 组通过，另 14 组拒绝目标网络并放行原网络 | 16/16 组通过 |
| 显式切网，专用入口 | 16/16 组通过 | 16/16 组通过 |

两个入口现在均按校验时的非空 `prefix` 选网络，为空时才读取 `privateKeyPrefix`。非空但无效的前缀不能回退到原网络。两种入口均拒绝错误网络和损坏的校验和，继续接受合法的 EVM 地址。另用下文合成标量 1 对照三个私钥导入入口，原配置与显式切网各 16 组均生成预期地址，并通过两种校验。

单独复跑可在包目录执行 `dart test test/address/address_test.dart --plain-name "Filecoin network validation"`。本轮只调整地址校验，助记词预览和历史派生逻辑未改。

## FIL 私钥导入

同一套 285 项测试在 [98fd1ea](https://github.com/fxwalletOfficial/fx-wallet-packages/commit/98fd1ea5e2be832df917d2118a88c357d3741676) 上通过 171 项、失败 114 项，在 [eb017ce](https://github.com/fxwalletOfficial/fx-wallet-packages/commit/eb017ce199189e1e2e5387006b7d030b9e4c33e8) 上通过 174 项、失败 111 项。其中 FIL 私钥导入分别失败 23 项和 20 项。后者已修复工厂导入，但直接初始化仍会丢失网络前缀。

用合成标量 1 遍历 FIL 的 8 种大小写拼写，每种分别传入 `getChainConfig(name).mainnet` 和 `.testnet`。逐组比对公钥和独立生成的预期地址，要求地址通过对应网络校验，且被另一网络拒绝。

| 入口 | `eb017ce` | 修复版 |
| --- | --- | --- |
| `FileCoin(setting: setting)..initFromPrivateKey(bytes)` | 2/16，仅小写 `fil` 通过 | 16/16 |
| `FileCoin.fromPrivateKey(key, setting)` | 16/16 | 16/16 |
| `getPrivateKeyWallet(name, key, walletSetting: setting)` | 16/16 | 16/16 |

修复前 16 组的公钥都一致。直接初始化时，除小写 `fil` 外的 14 组只输出 39 位地址主体，缺少主网 `f1` 或测试网 `t1`。现在三个入口在 `FileCoin.initFromPrivateKey` 调用父类成功后标记私钥导入状态，生成地址时按当前配置读取前缀。

- `getPrivateKeyWallet` 未收到配置时，所有 FIL 拼写均使用标准主网配置。传入 `walletSetting` 时保留原对象、派生路径和显式前缀。
- `getChainConfig('FIL')` 的历史回退配置保留空 `prefix`。私钥导入与地址校验使用额外的 `privateKeyPrefix` 区分主网和测试网，显式非空 `prefix` 优先。助记词入口沿用原配置，测试锁定 `fil` 与 `FIL` 各自的原地址。
- 直接初始化未传配置时使用主网。修改输入字节后地址保持不变，读取助记词返回 `null`。对已用助记词初始化的 `FIL` 钱包再次导入私钥会抛错，原地址和助记词保持不变。
- 另对 `getPrivateKeyWallet` 逐一检查 8 种拼写。每种拼写验证默认配置、标准主网与测试网、按该拼写查到的主网与测试网，共 40 组。各组均匹配预期地址，通过对应网络校验，且被另一网络拒绝。

独立预期使用 Node.js `node:crypto` 生成未压缩公钥，用 `@noble/hashes` 2.5.0 的 BLAKE2b 生成 20 字节载荷及 4 字节校验和。校验输入为协议字节 `0x01` 拼接载荷。用 `@scure/base` 2.5.1 对载荷和校验和做小写无填充 Base32 编码。固定主网地址为 `f1wcuzrs736zqzbbjjdgl2wvyyufuk4pefbymzf2i`，测试网仅将前缀改为 `t1`。

单独复跑可在包目录执行 `dart test test/wallet/fil_private_key_test.dart`。

## 链名与底层密钥缓冲区补验

上一轮的 144 项测试在 `8fb6d0a` 上通过 132 项、失败 12 项，在 `98fd1ea` 上全部通过。该轮新增的 14 项中，2 项派生与配置保护用例在修复前后均通过。其余 5 项地址测试和 7 项缓冲区测试从失败变为通过。

### 链名与收款地址

通过 `AddressUtils.checkAddressValid(address, getChainConfig(name).mainnet)` 和对应的 `testnet` 入口验证。链名取小写、全大写和混合大小写，地址原文保持不变。下表统计全大写链名下主网误放的无效样本。

| 链名 | 无效样本 | 8fb6d0a 误放 | 修复版误放 |
| --- | ---: | ---: | ---: |
| SOL | 3 | 3 | 0 |
| TRX | 3 | 2 | 0 |
| XRP | 2 | 2 | 0 |
| FIL | 6 | 6 | 0 |
| 合计 | 14 | 13 | 0 |

四条链的 8 条主网合法样本均通过。SOL、TRX、XRP 的两种网络配置复用同一组格式检查。FIL 按网络区分 `f1` / `t1` 和 `f410f` / `t410f`，两网均保留合法 EVM 地址。未知链的默认规则和已有 XBT 别名保持原样。

地址校验回调保留了原有助记词派生配置。用公开测试助记词比对四链大小写拼写，派生结果与 `8fb6d0a` 相同。大写 `SOL` 仍抛出 `FormatException`，大写 `TRX`、`XRP`、`FIL` 仍可能得到与小写不同的地址。历史钱包恢复时应保留原链名和派生路径。

### ECPair 和 BIP32 缓冲区

- 在缓存公钥后改写导入的私钥，再清空导出的私钥和公钥。修复前私钥随输入改变，修复后公钥与合成标量 1 对应，签名可由原公钥验证。另测自定义随机源、仅公钥导入和非压缩公钥导出。
- BIP32 的链码在构造、读取和赋值时均复制。修改外部数组或只读钱包导出的数组不会改变子密钥。需要替换链码时使用 `node.chainCode = replacement`，原地修改 `node.chainCode[i]` 只会改变副本。
- 独立对照使用 Node.js 的 `node:crypto` 和 `@scure/base` 2.5.1。以标量 1 和全零 32 字节链码为输入，分别对索引 7 和 0x80000007 按 BIP32 计算公钥并编码主网扩展公钥。两条结果与测试中的固定值一致。仅公钥节点也能得到相同的非硬化子公钥。

## XRP 独立向量

[生成脚本](transaction/data/generate_xrp_reference.cjs) 使用 [XRPLF 公开 secp256k1 样本](https://github.com/XRPLF/xrpl.js/blob/main/packages/ripple-keypairs/test/fixtures/api.json) 和合成标量 1。所有密钥均为公开测试数据，禁止用于真实资产。脚本从 [交易输入](transaction/data/xrp.json) 移除旧签名，替换发送方，使用 Node.js 生成压缩公钥，使用 XRPLF 的 JS 库独立编码、签名和验签，再按已签名交易计算交易 ID。生成过程不调用 Dart SDK，不连接节点。

- 每组密钥包含 9 笔交易。原生和代币 Payment 各覆盖省略 DestinationTag、0、12345、4294967295，另有 1 笔 TrustSet。
- Dart 对每组分别使用 32 字节原始密钥与带版本字节的 33 字节密钥，逐笔比较公钥、地址、待签名字节、DER 签名、已签名交易和交易 ID。共 18 条[固定向量](transaction/data/xrp_reference.json)，36 次签名对照。
- 旧版普通密钥两种表示均通过。前导零样本带版本字节时通过，原始表示在取公钥时抛出 `ArgumentError`，导致公钥与地址测试及 9 笔交易均失败。

日常测试直接读取 JSON。仅需重建向量时，在包目录用 Node.js 24.18.0 执行以下命令。两次生成结果一致，UTF-8、LF 格式的 SHA-256 为 `d34b12be5b30933e49c0c7530ac3b86db2e82fff11b0530ad1da4d66546c3c74`。

```powershell
npm.cmd install --prefix .dart_tool/issue107-xrpl --ignore-scripts --no-audit --no-fund --no-save --package-lock=false ripple-keypairs@2.0.0 ripple-binary-codec@2.3.0
$env:NODE_PATH = (Resolve-Path .dart_tool/issue107-xrpl/node_modules).Path
node test/transaction/data/generate_xrp_reference.cjs
Get-FileHash test/transaction/data/xrp_reference.json
```

## I15 地址断言

按[样本](address/data/address.json)逐条检查 27 组主网配置，另测 FIL 主网和测试网前缀。下表按地址条目计数，同一单测可以覆盖多个条目。

| 样本 | 旧版 | 修复版 |
| --- | --- | --- |
| 37 条合法地址 | 误拒 2 条 SOL，包括 43 位地址与全零公钥的 Base58 表示 | 37 条通过 |
| 43 条无效地址 | 误放 SOL 1 条、TRX 2 条、XRP 1 条、FIL 4 条 | 43 条均拒绝 |
| FIL 网络 | 合法 t410f 地址被拒绝 | f1、f410f、t1、t410f 按网络匹配，保留 0x 格式 |

对每个合法样本断言完整的匹配集合，排除兜底的 `default`。两版观察到的格式重叠相同。

| 集合 | 样本条数 | 边界 |
| --- | ---: | --- |
| BTC / BTCB2 | 5 | 主网地址编码相同，交易链身份独立 |
| ETH / FIL | 2 | 仅 0x 地址，FIL 原生地址仅匹配 FIL |
| APTOS / SUI | 2 | 0x 加 64 位小写十六进制样本 |
| SC / SCP | 1 | 同一地址格式 |
| NEAR / ICP | 2 | 记录现有 64 位十六进制正则重叠，不代表通过 ICP 校验和验证 |

这些集合只描述 SDK 对样本的识别结果，不能用于自动选择收款网络。

## 助记词生命周期

[生命周期测试](wallet/mnemonic_lifecycle_test.dart) 通过 `EthCoin` 验证 [WalletType](../lib/src/type/wallet_type.dart) 的初始化行为。前三项用 `Completer` 控制首次派生的完成时机和结果，重试时使用真实的 ETH 派生逻辑。地址预览使用两组公开测试助记词和固定预期地址。

| 场景 | 旧版 | 修复版 |
| --- | --- | --- |
| 首次派生尚未完成 | 已能读取输入的助记词 | 助记词和私钥均未初始化，派生成功后才可读取 |
| 首次派生失败 | 抛出原异常，仍能读取本次助记词 | 抛出原异常，助记词和私钥均未初始化 |
| 失败后在同一对象上换用另一组助记词重试 | 重复写入 `mnemonic` 抛错 | 重试成功，只能读到成功导入的助记词，地址与预期一致 |
| 助记词钱包预览另一账户 | 错误返回当前账户地址 | 返回目标地址，原助记词和账户地址不变 |
| 私钥钱包预览另一账户 | 预览前读取 `mnemonic` 已抛错 | 预览前后 `mnemonic` 均为 `null`，返回目标地址，原账户地址不变 |
| 成功后再次用助记词或私钥初始化 | 拒绝覆盖，原账户不变 | 与旧版一致 |

调用方应等待 `initFromMnemonic` 成功后再读取钱包字段。未初始化时直接读取会抛出延迟初始化错误，只有私钥导入成功后读取 `mnemonic` 才会得到 `null`。

助记词导入成功后，钱包对象通过 `late final String? mnemonic` 持有原字符串。只要对象仍可访问，助记词就可读取。调用方用完后应释放对钱包和助记词的引用。SDK 没有主动清零接口，测试仅验证字段可见性和账户状态，不保证字符串的回收时间或内存擦除。

单独复跑可在包目录执行 `dart test test/wallet/mnemonic_lifecycle_test.dart`。

## 其他边界对照

| 操作 | 旧版 | 修复版 |
| --- | --- | --- |
| 钱包 A 接收 B 的 ETH 公钥 | 返回 A 的地址 | 返回 B 的地址 |
| 清空导入数组或改写导出数组 | 钱包内部密钥随之改变 | 地址保持不变 |
| 私钥导入后读取助记词 | 抛出延迟初始化错误 | 返回 `null` |
| 关闭 Dart VM 断言，传入 129、135、257 位强度 | 分别生成 12、12、24 个单词 | 全部抛出 `ArgumentError` |
| 合法强度 128、160、192、224、256 | 分别生成 12、15、18、21、24 个单词 | 与旧版一致 |
| BIP39 和 ECPair 字节上界 | 源码使用 `nextInt(255)`，上限为 254 | 共享函数使用 `nextInt(256)`，确定性测试覆盖 255 |
| TweetNaCl 的随机源固定返回上界减一，长度取 5、6、7、9、13 | 剩余字节均为 0 | 剩余字节均为 255 |

## 复现新旧版对照

在已解析依赖的 `packages/crypto_wallet_util` 下执行。使用新的临时目录导出旧版源码，仅复制同一套测试、样本和依赖锁文件，不切换工作分支。将 `$revision` 换为 `e12cd9a` 可复现 KAS/KLS 默认校验和私钥钱包配置修复前的 314 项结果。复现较早的 285 项对照时，在定义 `$tests` 后、复制测试前执行 `$tests = $tests[0..6]`。将 `$revision` 换为 `3420075` 可复现默认配置隔离、短名及 FIL 前缀恢复修复前的结果。换为 `79f2065`、`f75142a` 可分别复现 Taproot 切网和钱包默认配置修复前的结果。换为 `98fd1ea`、`eb017ce` 或 `bb4861c`，可分别复现 FIL 工厂导入、直接初始化或地址校验修复前的结果。

```powershell
$revision = 'b3fa2fbddf32f174786de161108dd49527be7c08'
$base = ".dart_tool/issue107-base-$([guid]::NewGuid())"
New-Item -ItemType Directory -Path $base -ErrorAction Stop | Out-Null
git -C ../.. archive --format=tar --output="packages/crypto_wallet_util/$base/base.tar" "${revision}:packages/crypto_wallet_util" lib pubspec.yaml analysis_options.yaml
tar -xf "$base/base.tar" -C $base
Copy-Item -LiteralPath pubspec.lock -Destination $base
$tests = @('test/transaction/xrp_test.dart', 'test/address/address_test.dart', 'test/wallet/wallet_key_test.dart', 'test/wallet/mnemonic_lifecycle_test.dart', 'test/utils/key_buffer_test.dart', 'test/wallet/fil_private_key_test.dart', 'test/wallet/wallet_address_setting_test.dart', 'test/wallet/kas_address_test.dart')
foreach ($file in $tests + @('test/transaction/data/xrp.json', 'test/transaction/data/xrp_reference.json', 'test/address/data/address.json')) {
  $destination = Join-Path $base $file
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $destination) | Out-Null
  Copy-Item -LiteralPath $file -Destination $destination
}
dart test --reporter failures-only @tests
Push-Location $base
try {
  dart pub get --offline --enforce-lockfile
  dart test --reporter failures-only @tests
} finally {
  Pop-Location
}
```

[随机数测试](utils/wallet_random_test.dart) 引用了修复版新增的内部函数，单独在修复版执行 `dart test test/utils/wallet_random_test.dart`，不计入上述 314 项。本次未改历史派生路径、Unicode 规范化、CKB 或 LTC，未做 App 接入和 Android、iOS 业务验收。
