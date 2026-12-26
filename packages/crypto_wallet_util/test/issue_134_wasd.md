# #134 · wasd 启动与内存对照

保持 `^0.2.0`。`0.6.2` 的首次摘要更快、峰值 RSS 更低，值得进入移动端对照。当前没有 Android 和 iOS 结果，依赖声明与 WASM 产物均未变更。

在 Apple M1、macOS 27.2.1、Dart 3.13.7 上，以 `611df79` 两份副本分别锁定下列版本，其他依赖相同。使用同一份 `sc.wasm` 和 `sc_unsigned.json`，按 A/B/B/A 顺序做 3 轮，每次启动新 AOT 进程，以下取各 6 次中位数。

| wasd | 文件加载与创建 | 含加载的首次摘要 | 首次摘要范围 | 启动前 RSS | 进程峰值 RSS |
| --- | ---: | ---: | ---: | ---: | ---: |
| A · 0.2.0 | 0.95 ms | 1,313 ms | 1,296–1,339 ms | 14.3 MiB | 330.0 MiB |
| B · 0.6.2 | 0.98 ms | 1,120 ms | 1,110–1,131 ms | 14.9 MiB | 207.7 MiB |

`create()` 只加载字节。第一次 `build()` 才包含 isolate、WASM 编译、实例化和执行。计时从加载前开始，排除进程启动和 JSON 解析，操作系统文件缓存未清空。峰值包含整个进程。

在两个副本放入同一份基准脚本，各自解析依赖后编译。每次执行校验公开摘要，输出加载和累计耗时（µs）、初始、结束和峰值 RSS（字节）。

```sh
dart compile exe test/transaction/sc_wasm_benchmark.dart -o .dart_tool/sc_bench
.dart_tool/sc_bench lib/src/transaction/sc/sc.wasm
```

两组使用 `687858d` 的 SC 启动与 V2 语义测试，均为 19/19。7 个公开入口的 1,166 个导出项按入口、名称、种类、来源库及定义文件对照一致。导入全部入口的最小调用方编译、执行通过。未执行全量测试。

后续在 [#134](https://github.com/fxwalletOfficial/fx-wallet-packages/issues/134) 补双端对照。若摘要、语义或释放行为变化，或移动端耗时、峰值出现回退，恢复 `^0.2.0` 及调用方原锁文件。
