# 开发与构建

## 环境

- macOS 13 或更新版本。
- Apple Command Line Tools：`xcode-select --install`。
- Python 3：用于构建时下载、验证官方 ADB ZIP，不是远端运行依赖。
- 本地实际投屏还需要 `scrcpy` 与 `adb`，参见 README 的 Homebrew 命令。

当前实际验证环境为 Apple Silicon、macOS 26.6.1、Swift 6.3.3；源码使用 Swift 5 语言模式，最低部署目标为 macOS 13。

## 构建

```bash
./build.sh
```

脚本会验证或补齐 `resources/adb/` 的安装包，在 `build/` 临时目录编译，再将完整且已通过签名校验的应用放入 `dist/scrcpy_ssh.app`。失败时不会替换已有的 `dist` 应用。

默认按 `uname -m` 选择架构；可显式设置：

```bash
SCRCPY_SSH_ARCH=arm64 ./build.sh
SCRCPY_SSH_ARCH=x86_64 ./build.sh
```

Intel 目标尚未在真实 Intel Mac 上测试。构建产物是单架构应用，不是 Universal Binary。

## ADB 安装包

仓库只跟踪 `resources/adb/manifest.json`，下载的 ZIP 被 Git 忽略。首次构建需要能够访问 Google 官方下载站点；`fetch_adb.py` 沿用 Python 的代理环境配置，不关闭 HTTPS 校验。

```bash
python3 scripts/fetch_adb.py
python3 scripts/fetch_adb.py --verify-only
```

离线构建可以提前将与 manifest 匹配的两个 ZIP 放入 `resources/adb/`；验证通过后构建不会重新下载。构建出的 `.app` 会带上安装包，因此目标服务器安装 ADB 时不需要外网。

升级 Platform-Tools 时：

1. 从 Android 官方 SDK 仓库核对稳定版本的归档 URL 和原始校验信息。
2. 更新 manifest 中的 URL、大小、SHA-256 及来源校验值。
3. 重新下载并校验，构建应用。
4. 验证缺少 ADB 时的安装路径，以及已有 ADB 时的复用路径。

不要关闭校验来适配未知安装包。官方归档内的 NOTICE 和许可文件会随归档保留。

## 安装与打包

```bash
./scripts/install.sh
./scripts/package.sh
```

安装脚本要求先退出正在运行的客户端。默认安装到 `/Applications`，可通过 `SCRCPY_SSH_INSTALL_DIR` 指定目录。它只覆盖 bundle identifier 为 `local.scrcpy-ssh.desktop` 的同名应用，旧版本备份保留在 `build/install-backups/`。

打包脚本重新构建后输出 `dist/scrcpy_ssh-版本号.zip`。

构建使用本地 ad-hoc 签名，不是 Developer ID 签名或 Apple 公证发布流程。面向其他机器正式分发时，需要由维护者安排对应签名和发布方式。

## 图标与版本

重新生成图标：

```bash
./scripts/build_icon.sh
```

图标源代码是 `src/Icon.swift.script`，产物是跟踪到 Git 的 `resources/AppIcon.icns`。

升级应用版本需要同步：

- `resources/Info.plist` 的短版本号和构建号；
- `src/App.swift` 的“关于”版本；
- `CHANGELOG.md` 和 README 的当前版本。

## 开发范围

- 保持连接参数来自系统 SSH 配置，界面只展示端口。
- 进程参数尽量使用 `Process.arguments`；远端 shell 参数通过 `shellQuote` 处理。
- 清理仅针对当前会话创建的进程、目录和转发。
- 调整端口或清理逻辑时，必须复核真实 SSH 监听与 scrcpy 参数；只看到“已连接”文案不足以证明视频正常。
- 设备识别、画面和控制的端到端检查需要真实安卓设备，步骤见[验证文档](VALIDATION.md)。
