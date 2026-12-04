# Loongbird CLI

Loongbird 是 [Shorebird](https://github.com/shorebirdtech/shorebird) 的 fork（自托管控制面与自建引擎网关）：**命令行、控制面、设备端协议保持上游兼容**，但服务端与引擎制品源可指向你自己的实例，国内可直连。

补丁机制保持与上游兼容（AOT 快照差分 + 兼容 `shorebird_code_push` updater）；本分支默认接入自建控制面与基于 Flutter 3.44.9 / Dart 3.12.2 fork 自建的引擎制品网关（未命中时 302 回源官方），并新增资源差量、灰度 rollout 与 API Key 鉴权。

---

## 和官方 CLI 的区别

| 项目 | 官方 `shorebird` | 本分支 `loongbird` |
|---|---|---|
| 二进制名 | `shorebird` | 源码入口 `bin/shorebird`（同上游）；编译/安装产物名 `loongbird` |
| 配置目录 | `~/.config/shorebird/` | 同左（与官方共用） |
| 服务地址 | 内置 `api.shorebird.dev` | **无内置默认**，读项目的 `shorebird.yaml` 或环境变量 |
| 引擎与制品源 | `shorebirdtech/flutter` + `download.shorebird.dev` | 默认 `loongbird_flutter` + 自托管引擎制品网关（可环境变量覆盖，未命中 302 回源） |
| 环境变量前缀 | `SHOREBIRD_*` | 同左（另支持 `FLUTTER_STORAGE_BASE_URL`、`LOONGBIRD_FLUTTER_GIT_URL`） |
| 鉴权 | OAuth 登录或 API Key | **仅 API Key**（`SHOREBIRD_TOKEN`） |
| 灰度 | 仅通道 | 通道 + 百分比 + 设备白名单 |
| 资源热更 | 首批支持 Android/iOS/macOS | 全平台支持引擎级 `ShorebirdAssetResolver`（含 Android APK、Linux、Windows、OHOS HAP/APP/HAR），协议与上游完全一致 |
| 默认服务器 | — | 缺失即报错，不会偷偷打到别的服务器 |

品牌化边界只有编译产物的文件名：源码入口与显示名仍是上游 `shorebird`，编译/安装产物叫 `loongbird`；环境变量、配置目录、`shorebird.yaml`、FFI 符号保持上游命名。CLI 只用 API Key 鉴权，与控制台 OAuth 会话互不影响。

---

## 安装

### 前置条件

- **git**（首次运行会克隆 Loongbird Flutter fork）
- 能访问 Loongbird Flutter fork（默认 `github.com/cyjaysong/loongbird_flutter`，可通过 `LOONGBIRD_FLUTTER_GIT_URL` 覆盖）与引擎制品网关（默认 `https://api.loongbird.cyjay.fun`，可通过 `FLUTTER_STORAGE_BASE_URL` 覆盖；网关未命中时 302 回源官方存储）
- 打包 `release`/`patch` 时另需：JDK 17+、Android SDK（iOS 需 macOS + Xcode）

### 方式一：源码运行

```bash
git clone <你的仓库地址> loongbird
cd loongbird
./bin/shorebird --version
```

首次运行会依次完成（约 5–20 分钟，取决于网络）：

1. 克隆 `github.com/cyjaysong/loongbird_flutter`（或 `LOONGBIRD_FLUTTER_GIT_URL`）到 `bin/cache/flutter/<revision>/`
2. 从自托管引擎制品网关（`FLUTTER_STORAGE_BASE_URL`，默认 `https://api.loongbird.cyjay.fun`）下载自建引擎与 Dart SDK
3. 用该 Dart 编译 `bin/cache/shorebird.snapshot`

成功时输出（以 3.44.9 基线为例）：

```
Shorebird 1.6.117 • git@github.com:shorebirdtech/shorebird.git
Flutter 3.44.9 • revision 7daf6c343f…
Engine • revision 8d81201fa1…
```

> **自定义源 / 镜像**：
> - `LOONGBIRD_FLUTTER_GIT_URL`：覆盖 Flutter fork git 仓库地址（默认 `https://github.com/cyjaysong/loongbird_flutter.git`），引导脚本与运行期均生效；
> - `FLUTTER_STORAGE_BASE_URL`：覆盖引擎制品网关地址；运行期优先级为 `FLUTTER_STORAGE_BASE_URL` → `SHOREBIRD_HOSTED_URL` → `shorebird.yaml` 的 `base_url` → 默认 `https://api.loongbird.cyjay.fun`。

### 方式二：编译安装为 `loongbird`

源码入口与引导脚本保持上游命名（`bin/shorebird`）；只有编译产物叫 `loongbird`。直接编译安装：

```bash
dart pub get
dart compile exe packages/shorebird_cli/bin/shorebird.dart -o /usr/local/bin/loongbird
```

`packages/shorebird_cli/pubspec.yaml` 的 `executables` 同步写成 `loongbird: shorebird`，`dart pub global activate` 暴露的命令名也是 `loongbird`。

> 不要把 `bin/shorebird` 软链成 `loongbird`：引导脚本只接受 `shorebird*` 调用名，否则报 `Executable name ... not recognized`。

### 方式三：Docker

本基线没有随附 `Dockerfile.selfhost`。需要容器化时按方式二的编译命令自建镜像即可；
仓库根目录的 `.dockerignore` 已排除 `bin/cache`、`build`、`.dart_tool`，不会把数 GB 的
引擎缓存送进构建上下文。

---

## 配置项目

控制面地址写在项目里，**CLI 没有内置默认域名**。

```bash
cd my_flutter_app

export SHOREBIRD_HOSTED_URL=https://api.example.com   # 必需：init 会把值写进 shorebird.yaml
export SHOREBIRD_TOKEN=sb_api_xxxxxxxx                # API Key（唯一鉴权方式）

loongbird init
```

`init` 生成的 `shorebird.yaml`：

```yaml
app_id: 3f92dc51-73d5-47f8-a1da-727b9b74ea11
base_url: https://api.example.com    # CLI 与设备共用
```

之后日常命令**不需要任何环境变量**——地址跟着项目走。设备端读的是同一个 `shorebird.yaml`。

### 认证

CLI 只以 `SHOREBIRD_TOKEN` 判定认证：`export SHOREBIRD_TOKEN=sb_api_…`（API Key 在控制台的账号设置里创建）。`loongbird login` 只提示 API Key 状态并成功返回；`loongbird logout` 打印“不支持”后成功返回。

---

## 日常使用

```bash
# 发版（完整安装包，走商店）
loongbird release android --artifact apk

# 打补丁（只改 Dart 代码）
loongbird patch android --release-version 1.0.0+1

# 查看状态
loongbird apps list
loongbird releases list
loongbird patches list --release-version 1.0.0+1

# 回滚 / 恢复（设备下次冷启动生效）
loongbird patches rollback   --release-version 1.0.0+1 --patch-number 1
loongbird patches rollforward --release-version 1.0.0+1 --patch-number 1

# 灰度：百分比或设备白名单
loongbird rollout set --patch <patch-id> --percentage 10
loongbird rollout set --patch <patch-id> --unique-ids 设备A,设备B
loongbird rollout get --patch <patch-id>

# 资源热更完全并入 patch：自动提取 release/patch 产物中的 flutter_assets，
# 按 SHA-256 去重上传并提交规范化 manifest（支持签名，默认上限 5 MiB），
# 设备经引擎 ShorebirdAssetResolver 在冷启动时透明加载（无需业务改代码）。
loongbird release --platforms android --artifact apk
loongbird patch   --release-version 1.0.1+2 --platforms android
# 如需只发代码不打包资源：
loongbird patch   --release-version 1.0.1+2 --platforms android --no-assets

# 环境体检
loongbird doctor
```

> `--patch` 用的是**补丁 id**（`loongbird patches list` 输出里的 `id`），不是补丁号。

### 补丁签名（代码与资源清单统一验签）

启用签名后，代码补丁与资源 `manifest.json` 均使用同一把私钥签名，设备端通过引擎 BoringSSL 强制验签。

```bash
# 1. 生成 RSA 密钥（私钥不要提交）
openssl genrsa -out patch_private.pem 3072
openssl rsa -in patch_private.pem -pubout -out patch_public.pem

# 2. 发版时把公钥写进安装包
loongbird release android --artifact apk --public-key-path patch_public.pem

# 3. 打补丁时用同一私钥签名；CI 推荐 --sign-cmd 调 KMS/HSM
loongbird patch android --release-version 1.0.0+1 \
  --public-key-path patch_public.pem \
  --private-key-path patch_private.pem

# 或者由外部命令提供公钥/签名
loongbird patch android --release-version 1.0.0+1 \
  --public-key-cmd 'cat patch_public.pem' \
  --sign-cmd 'your-kms-signer'
```

- 带公钥的 release，补丁**必须**签名；漏签或换钥不会被 CLI 提前拦截，但设备会拒绝。
- `patch_verification` 保持默认 `strict`。当前自建引擎（`8d81201fa1`）不含 `install_only`
  安装期验签修复，配置 `install_only` 等于不验签。
- 旧 release 没有公钥，仍然跳过验签；签名只对带公钥的新 release 生效。
- 不要把 `patch_public_key` 手工写进项目源 `shorebird.yaml`（CLI 会把它当未知字段）；公钥由 `--public-key-path` / `--public-key-cmd` 在构建时注入。需要显式声明验证模式时，只写 `patch_verification: strict`。
- 公钥随 release 固化，轮换需要发新 release；私钥放 KMS/HSM，不要放进仓库或镜像。
- `--public-key-path` / `--public-key-cmd` 二选一；`--private-key-path` / `--sign-cmd` 二选一。

---

## 环境变量一览

| 变量 | 必填性 | 作用 |
|---|---|---|
| `SHOREBIRD_HOSTED_URL` | 项目没有 `base_url` 时必填（`init` 必然需要） | 控制面 API |
| `SHOREBIRD_TOKEN` | 鉴权必填 | API Key，`sb_api_` 前缀（唯一有效凭证） |
| `FLUTTER_STORAGE_BASE_URL` | 可选 | 引擎制品网关地址（未设时依次回退 `SHOREBIRD_HOSTED_URL` → `shorebird.yaml` `base_url` → `https://api.loongbird.cyjay.fun`） |
| `LOONGBIRD_FLUTTER_GIT_URL` | 可选 | Loongbird Flutter fork git 地址（默认 `https://github.com/cyjaysong/loongbird_flutter.git`） |
| `AUTH_SERVICE_URL` | 可选 | 登录服务地址；本构建不发起登录 |
| `SHOREBIRD_BUNDLETOOL_URL` | 可选 | bundletool jar |

---

## 常见问题

**`No server is configured.`**
项目的 `shorebird.yaml` 没有 `base_url`，也没设 `SHOREBIRD_HOSTED_URL`。补其中一个即可。

**`You must be logged in to run this command.`**
没有设置 `SHOREBIRD_TOKEN`。设置成 `sb_api_` 开头的 API Key 即可。

**首次运行卡在下载**
默认拉取 `github.com/cyjaysong/loongbird_flutter` 与自托管网关 `https://api.loongbird.cyjay.fun`（未命中时 302 回源官方存储）。若网络受限或需切换自建实例，可设置 `LOONGBIRD_FLUTTER_GIT_URL` 与 `FLUTTER_STORAGE_BASE_URL`。

**`loongbird upgrade` 在开发工作区不要用**
它等价于 `git reset --hard @{upstream}`，会丢弃未提交改动，对 fork 没有意义

**`Unrecognized keys: [auth_url]`**
早期版本曾把 `auth_url` 写进 `shorebird.yaml`，该键已移除。删掉那一行即可。

**补丁不生效**
Dart 补丁在**冷启动**时加载：杀掉进程再启动一次。模拟器不支持 iOS AOT 补丁，必须真机。

---

## 相关文档

- 控制面部署与 API：服务端仓库（同工作区的 `server/`）
- 架构决策：`../docs/adr/`（协议兼容、fork 策略、无默认域名、环境变量前缀等）
- 当前状态与验收记录：`../docs/STATUS.md`
