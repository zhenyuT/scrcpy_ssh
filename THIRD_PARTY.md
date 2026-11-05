# 第三方工具与资源

项目调用已有工具完成连接和投屏，界面及连接管理代码位于本仓库 `src/`。

| 组件 | 使用方式 | 来源 |
| --- | --- | --- |
| Swift、AppKit、Foundation、CryptoKit | 编译及 Mac 原生界面、文件和校验功能 | Apple 开发工具与系统框架 |
| OpenSSH / SCP | 调用 Mac 系统 `/usr/bin/ssh` 和 `/usr/bin/scp` | macOS 自带工具 |
| scrcpy | 调用本机已安装的客户端；不将其可执行文件嵌入应用 | [Genymobile/scrcpy](https://github.com/Genymobile/scrcpy) |
| Android Platform-Tools | ADB 运行依赖及可选的远端用户目录安装包 | [Android Developers](https://developer.android.com/tools/releases/platform-tools) |

scrcpy 的许可文本以其[上游 LICENSE](https://github.com/Genymobile/scrcpy/blob/master/LICENSE) 为准。

## 固定 ADB 资源

构建目前使用 Google 官方 Platform-Tools 37.0.1，来源为 `https://dl.google.com/android/repository/`。归档名称、固定 URL、大小和校验值保存在 `resources/adb/manifest.json`。

下载的 ZIP 不进入 Git；构建脚本按 manifest 获取并校验后，将原始归档放入应用。远端安装时再次检查 SHA-256。官方归档中的 NOTICE 和许可文件随原包保留，不裁剪这些文件。

更换版本或重新分发构建产物时，应查阅对应上游项目及归档内的许可文本。
