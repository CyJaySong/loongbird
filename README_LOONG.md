# Loongbird CLI

Loongbird 是 [Shorebird](https://github.com/shorebirdtech/shorebird) 的 fork（自托管控制面）：**命令行、控制面、设备端协议都是同一套**，但服务端换成了你自己的实例，国内可直连。

补丁能力本身没有改：仍然用官方引擎的 AOT 快照差分，设备端仍是官方 `shorebird_code_push` updater。这个分支改的是"和谁通信"以及"多出来的管理命令"。

---

## 和官方 CLI 的区别

| 项目 | 官方 `shorebird` | 本分支 `loongbird` |
|---|---|---|
| 二进制名 | `shorebird` | 源码入口 `bin/shorebird`（同上游）；编译/安装产物名 `loongbird` |
| 配置目录 | `~/.config/shorebird/` | 同左（与官方共用） |
| 服务地址 | 内置 `api.shorebird.dev` | **无内置默认**，读项目的 `shorebird.yaml` 或环境变量 |
| 环境变量前缀 | `SHOREBIRD_*` | 同左（与官方同名） |
| 鉴权 | OAuth 登录或 API Key | **仅 API Key**（`SHOREBIRD_TOKEN`） |
| 灰度 | 仅通道 | 通道 + 百分比 + 设备白名单 |
| 资源热更 | 无 | `assets` 命令 + `shorebird_code_push` 插件里的资源差量同步 |
| 默认服务器 | — | 缺失即报错，不会偷偷打到别的服务器 |

品牌化边界只有编译产物的文件名：源码入口与显示名仍是上游 `shorebird`，编译/安装产物叫 `loongbird`；环境变量、配置目录、`shorebird.yaml`、FFI 符号保持上游命名。CLI 只用 API Key 鉴权，与控制台 OAuth 会话互不影响。

---

## 安装

### 前置条件

- **git**（首次运行会克隆 Flutter fork）
- 能访问 `github.com` 与 `download.shorebird.dev`（本基线没有镜像环境变量，见下方“镜像”说明）
- 打包 `release`/`patch` 时另需：JDK 17+、Android SDK（iOS 需 macOS + Xcode）

### 方式一：源码运行

```bash
git clone <你的仓库地址> loongbird
cd loongbird
./bin/shorebird --version
```

首次运行会依次完成（约 5–20 分钟，取决于网络）：

1. 克隆 `github.com/shorebirdtech/flutter` 到 `bin/cache/flutter/<revision>/`
2. 从 `download.shorebird.dev` 下载对应引擎与 Dart SDK
3. 用该 Dart 编译 `bin/cache/shorebird.snapshot`

成功时输出：

```
Shorebird 1.6.117 • git@github.com:shorebirdtech/shorebird.git
Flutter 3.44.9 • revision 0cae2fc0a…
Engine • revision 27bc06032…
```

> **镜像**：本基线（Flutter 3.44.9）没有镜像环境变量。fork 的 git 地址与制品下载域
> 写死在 `third_party/flutter/bin/internal/shared.sh`（引导）和
> `packages/shorebird_cli/lib/src/shorebird_flutter.dart`、
> `packages/shorebird_cli/lib/src/shorebird_process.dart`（运行期安装 Flutter / 调用
> flutter）里；要走镜像需要改这几处常量后再首次运行。
> `SHOREBIRD_DOWNLOAD_URL` / `SHOREBIRD_FLUTTER_GIT_URL` 是上游 1.6.13x 才加的变量，
> 本基线不生效。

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

# 资源热更完全并入 patch：对比已上传的 release 安装包，
# 只上传变更/新增的资源；设备按当前补丁号加载覆盖。
loongbird release --platforms android --artifact apk
loongbird patch   --release-version 1.0.1+2 --platforms android

# 查看某个版本已发布的资源差量
loongbird assets list --release-version 1.0.1+2

# 环境体检
loongbird doctor
```

> `--patch` 用的是**补丁 id**（`loongbird patches list` 输出里的 `id`），不是补丁号。

### 代码补丁签名

代码补丁签名是可选启用的；**资源补丁不签名**，资源仍由控制面 / HTTPS 信任。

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
- `patch_verification` 保持默认 `strict`。当前发布引擎（`27bc060`）不含 `install_only`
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
| `AUTH_SERVICE_URL` | 可选 | 登录服务地址；本构建不发起登录 |
| `SHOREBIRD_BUNDLETOOL_URL` | 可选 | bundletool jar |

---

## 常见问题

**`No server is configured.`**
项目的 `shorebird.yaml` 没有 `base_url`，也没设 `SHOREBIRD_HOSTED_URL`。补其中一个即可。

**`You must be logged in to run this command.`**
没有设置 `SHOREBIRD_TOKEN`。设置成 `sb_api_` 开头的 API Key 即可。

**首次运行卡在下载**
本基线写死 `github.com/shorebirdtech/flutter` 与 `download.shorebird.dev`，没有镜像变量；
要换源需改上面“镜像”里列出的常量。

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
- 真机验收记录：`../docs/STATUS.md`、`../docs/ohos-code-push-status.md`
