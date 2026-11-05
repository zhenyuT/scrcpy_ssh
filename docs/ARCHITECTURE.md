# 架构与连接流程

## 模块

| 文件 | 职责 |
| --- | --- |
| `src/App.swift` | AppKit 窗口、服务器列表、只读端口信息、日志和设备选择 |
| `src/Model.swift` | 配置持久化、输入校验、本地端口分配、会话上下文 |
| `src/Connection.swift` | SSH 主连接、远端准备、转发、scrcpy 进程与清理 |
| `src/RemoteADBInstaller.swift` | 复用远端 ADB，或校验并安装内置官方工具 |
| `src/Icon.swift.script` | 使用 AppKit 生成应用图标源图 |
| `resources/Info.plist` | 应用标识、版本、最低系统版本和描述 |
| `resources/adb/manifest.json` | 固定安装包地址、大小与校验值 |

## 数据链路

```mermaid
flowchart LR
    S[Mac scrcpy / adb] --> A[Mac SSH 本地回环端口]
    A -->|SSH 加密连接| H[服务器 sshd]
    H --> D[服务器回环 ADB / 投屏端口]
    D --> U[USB 安卓设备]
```

Mac 运行原生 scrcpy 窗口和视频解码，服务器通过 ADB 访问安卓设备。应用自身不实现视频编解码或安卓控制协议，也不需要在服务器运行桌面环境。

## 一次连接

1. 校验服务器地址，查找本机 `scrcpy` 与 `adb`。
2. 用 `ssh -G` 读取展示用的目标地址与 SSH 端口；实际登录仍由 OpenSSH 读取系统配置。
3. 建立独立 SSH ControlMaster，启用保活、BatchMode 和严格主机密钥检查。
4. 检查服务器 PATH 及用户目录内的 ADB。缺少时校验内置 ZIP，解压到本机临时目录，通过 SCP 上传到远端独立暂存目录，验证后安装到用户目录。
5. 启动或复用远端 ADB，读取可用设备；单台自动选择，多台交给界面选择。
6. 通过 `adb forward tcp:0` 为本次会话预留远端端口。本机分别申请 ADB 与投屏转发端口。
7. 通过 SSH 控制连接添加仅绑定 `127.0.0.1` 的本地转发。
8. 设置本机 scrcpy 的 `ADB_SERVER_SOCKET`，并传入远端 `--port` 与本机 `--tunnel-port`；二者可以不同。
9. 将实际映射同步到只读端口区和日志，监控 scrcpy 与 SSH 进程。

## 生命周期与清理

连接工作在串行后台队列运行；界面更新回到主线程。每次会话使用独立 ID，旧会话回调不会覆盖新会话状态。

结束时先停止本次 scrcpy，移除本次使用的远端转发和未完成的安装暂存目录，再退出 SSH 主进程，最后删除本机临时目录。不会调用全局 `adb kill-server` 或删除其他工具的转发。

本地端口先通过绑定 0 由系统选择，再交给 SSH 绑定；释放与再次绑定间仍有短暂竞争窗口。若端口被抢占，连接会报错，可重新连接。远端转发预留则由 ADB 原子分配。

## 配置与权限边界

- SSH 账号、密钥、端口、ProxyJump 等由用户的 OpenSSH 配置管理。
- 应用不会自动信任新 SSH 主机；用户先在终端完成免密与指纹确认。
- 用户目录安装不需要管理员权限；系统 ADB 可用时不更改它。
- 默认只连接服务器回环端口，不要求将 ADB 暴露给网络。
- 本地服务器列表为权限 600 的 JSON，保存在 Application Support 中。
- 远端安装支持 Linux x86_64 和 macOS；其他架构只有在已有可运行 ADB 时才能复用。
