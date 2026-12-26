# #134 · protobuf 生成与版本选择

**维持 SDK 与 UR 的 `protobuf ^4.2.0`。** Dart 3.13.7、protoc 29.3、protoc_plugin 21.1.2 可逐字节复现 UR 的 28 个文件。[UR 生成和检查命令](../../bc_ur_dart/proto/readme.md) 包含版本约束及 54 项编解码对照。SDK 内另有经过修改的 Cosmos 绑定，必须独立核对。

## 在临时目录生成 Cosmos 对照

`611df79` 未收录 Cosmos 原始 schema。[Alan 0.41.4+1](https://pub.dev/packages/alan/versions/0.41.4%2B1) 归档包含 76 个主 schema 和 20 个第三方 schema。其已生成的 Dart 文件中，SDK 现有 288 个 `*.pb*.dart` 路径全部匹配，192 个文件内容相同。该归档用于对照，无法据此确认历史 fork 的精确提交。

以下命令在空目录执行。`protoc` 需为 29.3。分别用 `21.1.2` 和 `25.1.0` 两个生成器，避免调用上游下载脚本或覆盖仓库文件。

```bash
set -eo pipefail
export LC_ALL=C
curl -fsSL https://pub.dev/api/archives/alan-0.41.4%2B1.tar.gz -o alan.tar.gz
echo '5c4af4ccff43491c17f471299b925c82ee18e8b833b195b296a5f982659f994a  alan.tar.gz' | shasum -a 256 -c -
tar -xzf alan.tar.gz proto third_party/proto
for version in 21.1.2 25.1.0; do
  export PUB_CACHE="$PWD/cache-$version"
  dart pub global activate protoc_plugin "$version"
  mkdir -p "out-$version"
  protoc --plugin="protoc-gen-dart=$PUB_CACHE/bin/protoc-gen-dart" -Ithird_party/proto -Iproto \
    --dart_out="grpc:out-$version" $(find third_party/proto proto -name '*.proto' | sort)
done
```

## 实测差异与回退

- 两版各产出 317 个文件。相对 SDK，288 个同名文件均有差异，另有 29 个 `.pbgrpc.dart`。本地 44 个 `export.dart` 不属于 protoc 产物。
- 直接试升 `protobuf 6.1.0`，SDK 和 UR 的旧代码均调用了不可用的 `PbList` 构造函数。只更新 Keystone 绑定后仍被 Cosmos 阻塞。
- 在副本用 25.1.0 同时重生成 Keystone 并替换 288 个同路径的 Cosmos 绑定。SDK 公开入口与 UR 消费者仍无法编译，涉及 `CosmosCoin` 本地命名、`Params` 导出冲突以及 `Any` 类型来源。未将候选代码写入仓库。

[后续跟踪 #134](https://github.com/fxwalletOfficial/fx-wallet-packages/issues/134) 先复核本地类型和导出，再评估两包同步迁移。公开类型、交易字节、UR 向量或调用方编译出现差异时，回退到两包原约束、4.2.0 锁文件和对应生成物。未执行全量测试或旧设备互操作。
