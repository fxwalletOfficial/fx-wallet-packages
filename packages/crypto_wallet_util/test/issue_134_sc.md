# #134 · SC 启动与释放

基线 `611df79`，Dart 3.13.7，`wasd 0.2.0`。SDK 的 `create()` 每次重新加载资源。并发调用不会共享失败状态，无需新增全局缓存或重试循环。

| 场景 | 定向结果 |
| --- | --- |
| 资源首次加载失败 | 首次调用收到原错误，同时发起的另一份创建成功。后续显式重试成功，官方交易摘要一致。 |
| WASM 编译失败 | 破坏测试副本的文件头，首个任务报 `CompileError`。恢复字节后同一队列成功计算摘要。 |
| 并发执行 | 同一桥接对象串行处理两个请求，结果相同。 |
| 取消与释放 | 首个请求进入独立 isolate 后连续释放两次。已开始的请求正常结束，排队请求和新请求均报 `StateError`。外部传入的共享桥仍可用。 |

在 `packages/crypto_wallet_util` 执行以下定向测试，原版 16 项通过，新增 3 项后 19 项通过，包含 WASM 与本机 FFI 参考向量对照。

```sh
dart test --timeout=90s -j 1 test/transaction/sc_wasm_isolate_bridge_test.dart test/transaction/sc_v2_semantics_test.dart
```

取消边界为 `dispose()` 丢弃未执行的请求并释放桥持有的字节引用。用例验证可观察行为，不证明操作系统立即归还内存。App 3.9.0 单独验证失败缓存，独立提交 `e8823d097` 使用发布版 SDK 2.2.0，服务测试 11 项通过。Android 和 iOS 入口仍待验。
