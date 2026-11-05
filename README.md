# scrcpy_ssh

Mac 原生的 SSH 安卓投屏客户端。填写服务器 IP 或 SSH 别名，即可使用那台服务器连接的安卓设备。

应用负责建立 SSH 转发、准备远端 ADB、选择设备及启动本机 scrcpy；账号、SSH 端口和密钥沿用系统 SSH 配置。当前版本 **1.2**。

## 功能

- 保存多个服务器，默认内置 `192.168.92.116`。
- 打开应用后自动连接上次使用的服务器，也可关闭自动连接。
- 复用已有 ADB；缺少时自动安装官方工具到远端用户目录，无需 sudo 或远端联网。
- 自动分配投屏与本地转发端口，并显示 SSH、ADB、投屏的实际端口映射。
- 单个安卓设备自动选择，多设备时弹窗选择；支持指定序列号。
- 按服务器保存画质、码率和声音设置。
- 关闭投屏或退出应用时清理本次隧道及转发。

当前一次管理一个投屏会话。

## 快速开始

Mac 上需要 macOS 13+、scrcpy 和 ADB。使用 Homebrew 安装运行依赖：

```bash
brew install scrcpy
brew install --cask android-platform-tools
```

先在终端确认可以直接免密登录目标：

```bash
ssh your-server
```

然后打开 `scrcpy_ssh.app`，添加该 IP 或 SSH 别名，点击“连接设备”。首次主机指纹确认、SSH 免密及安卓 USB 调试授权需要提前完成。[SSH 配置与使用步骤](docs/USER_GUIDE.md)。

## 从源码构建

需要 Apple Command Line Tools（Swift 编译器）和 Python 3。构建默认使用本机架构，输出到 `dist/scrcpy_ssh.app`：

```bash
./build.sh
```

首次构建会下载固定版本的官方 ADB 安装包并校验 SHA-256；已有正确缓存时不访问网络。只验证缓存：

```bash
python3 scripts/fetch_adb.py --verify-only
```

退出当前运行的客户端后安装到 `/Applications`：

```bash
./scripts/install.sh
```

也可安装到当前用户目录：

```bash
SCRCPY_SSH_INSTALL_DIR="$HOME/Applications" ./scripts/install.sh
```

安装后也可使用项目内的终端入口 `./bin/scrcpy_ssh`；将本项目的 `bin` 加入 PATH 后可直接运行 `scrcpy_ssh`。

生成包含 `.app` 的 ZIP：

```bash
./scripts/package.sh
```

更多构建、签名、图标和版本更新说明见[开发指南](docs/DEVELOPMENT.md)。

## 项目文档

- [使用指南与故障排查](docs/USER_GUIDE.md)
- [架构及连接流程](docs/ARCHITECTURE.md)
- [开发与构建](docs/DEVELOPMENT.md)
- [验证记录与检查方法](docs/VALIDATION.md)
- [版本记录](CHANGELOG.md)
- [第三方工具和资源来源](THIRD_PARTY.md)

远端自动安装 ADB 支持 Linux x86_64 和 macOS。其他平台可复用已有 ADB；Linux ARM64 自动安装暂未提供。运行时的本机 scrcpy/ADB 不包含在应用中，远端 ADB 安装包会随构建产物打包。
