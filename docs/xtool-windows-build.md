# 在 Windows 上用 xtool 打包未签名 IPA

本文档说明如何在 Windows 上通过 WSL 使用 [xtool](https://github.com/xtool-org/xtool) 构建本仓库的**未签名 IPA**。
不需要签名，不需要连接 iPhone，也不需要 `xtool auth` 登录 Apple 开发者服务。

> 适用范围：本仓库 `ios16-compat` 分支（最低 iOS 16.0）。
> 已在 macOS / Xcode 上的构建流程仍然走 `project.yml` + XcodeGen（见 `.github/workflows/build-ipa.yml`），本文档不替代它。

---

## 1. 原理：为什么打包未签名应用不需要登录

xtool 的相关行为（以 `xtool-org/xtool` 源码为准）：

| 命令 | 是否要求登录 | 说明 |
|---|---|---|
| `xtool setup` | **是** | 等价于 `xtool auth && xtool sdk`，强制走 Apple 登录 |
| `xtool auth` | 是 | 登录 Apple Developer Services（API Key 或 Apple ID 密码） |
| `xtool dev` | **是** | 默认子命令是 `run`：构建 + 签名 + 装到设备 |
| `xtool dev build` | **否** | 不传 `--sign` 时不读取 `AuthToken` |
| `xtool dev build --sign` | 是 | 显式签名，要求已登录 |
| `xtool sdk install <xip>` | **否** | 本地解包 Xcode.xip 生成 Darwin SDK |

结论：

- `xtool setup` 把「登录」和「安装 SDK」绑在一起，所以跑过 setup 就会要求登录。
- 打包未签名 IPA 只需 `xtool sdk install` + `xtool dev build --ipa`，全程不碰 Apple 登录。
- 唯一绕不开的登录：**在浏览器里下载 Xcode.xip**（developer.apple.com 要求 Apple ID 登录并接受许可），这是 Apple 的要求，不是 xtool 的。

---

## 2. 环境准备（一次性）

### 2.1 WSL2 + Ubuntu

在 Windows PowerShell 中执行：

```powershell
wsl --install -d Ubuntu
```

装完后重启，进入 Ubuntu。

> 不连设备，因此**不需要** usbmuxd、usbipd、libimobiledevice。

### 2.2 Swift 6.4 工具链（详细步骤）

先确认系统版本和 CPU 架构，后面的命令会用到：

```bash
grep PRETTY_NAME /etc/os-release   # 期望 Ubuntu 24.04 或 22.04
uname -m                           # 普通 PC 为 x86_64；ARM Windows 为 aarch64
```

截至本文档，Swift 6.4 系列最新为 **6.4.4**。以下两种方式二选一。

#### 方式 A：Swiftly（推荐，swift.org 官方安装器）

```bash
# 1) 下载 swiftly（按架构自动选包）
cd ~
curl -O "https://download.swift.org/swiftly/linux/swiftly-$(uname -m).tar.gz"

# 2) 解压（得到当前目录下的 swiftly 可执行文件）
tar zxf "swiftly-$(uname -m).tar.gz"

# 3) 初始化：配置 swiftly、自动安装最新 Swift 工具链，并写入 shell 环境
./swiftly init --quiet-shell-followup

# 4) 让当前终端立即生效
. "${SWIFTLY_HOME_DIR:-$HOME/.local/share/swiftly}/env.sh"
hash -r

# 5) 安装并切换到 6.4 系列（用 6.4.4 举例）
swiftly install 6.4.4
swiftly use 6.4.4
swiftly list          # 确认 6.4.4 已安装且为当前使用
# 若提示 6.4.4 不存在，用 swiftly list-available 查看 6.4 系列最新小版本号后替换

# 6) 验证
swift --version
# 期望：Swift version 6.4.4 (swift-6.4.4-RELEASE)
```

说明：

- `swiftly init` 会检查系统依赖，缺包时会直接打印对应的 `sudo apt install ...` 命令，照做后重新执行 `./swiftly init` 即可。
- 新开终端时环境脚本应自动加载；若 `swift` 仍找不到，把 `. "$HOME/.local/share/swiftly/env.sh"` 追加到 `~/.bashrc` 后 `source ~/.bashrc`。
- 后续切换版本只需 `swiftly use <版本号>`。

#### 方式 B：手动 tarball（不走 swiftly）

```bash
# 1) 安装依赖（Ubuntu 24.04；22.04 把 gcc-13/stdc++-13 换成 12，以 swiftly 提示为准）
sudo apt update
sudo apt install -y \
  binutils git gnupg2 libc6-dev libcurl4-openssl-dev libedit2 libgcc-13-dev \
  libpython3-dev libsqlite3-0 libstdc++-13-dev libxml2-dev libncurses-dev \
  libz3-dev pkg-config tzdata unzip zlib1g-dev

# 2) 下载并解压到主目录
cd ~
curl -fL -o swift-6.4.4-RELEASE-ubuntu24.04.tar.gz \
  https://download.swift.org/swift-6.4.4-release/ubuntu2404/swift-6.4.4-RELEASE/swift-6.4.4-RELEASE-ubuntu24.04.tar.gz
tar xzf swift-6.4.4-RELEASE-ubuntu24.04.tar.gz

# 3) 加入 PATH
echo 'export PATH="$HOME/swift-6.4.4-RELEASE-ubuntu24.04/usr/bin:$PATH"' >> ~/.bashrc
source ~/.bashrc

# 4) 验证
swift --version
# 期望：Swift version 6.4.4 (swift-6.4.4-RELEASE)
```

> Ubuntu 22.04 用户把下载地址中的 `ubuntu2404` 换成 `ubuntu2204`、`ubuntu24.04` 换成 `ubuntu22.04`。tarball 方式不会自动装依赖，必须先完成第 1 步，否则 `swift --version` 可能报缺少 libcurl、libxml2 等错误。

### 2.3 其他依赖

```bash
sudo apt update
sudo apt install -y curl ca-certificates unzip libfuse2
```

`libfuse2` 用于运行 AppImage；如果装不上，可用 `./xtool --appimage-extract-and-run` 代替（见第 3 节）。

---

## 3. 安装 xtool

```bash
curl -fL "https://github.com/xtool-org/xtool/releases/latest/download/xtool-$(uname -m).AppImage" -o xtool
chmod +x xtool
sudo mv xtool /usr/local/bin/
xtool --help
```

如果运行时报 FUSE 相关错误，可以改用：

```bash
./xtool --appimage-extract-and-run --help
```

或者安装 `libfuse2` 后再试。

---

## 4. 准备 Xcode.xip 并安装 Darwin SDK

1. 在 Windows 浏览器打开 <https://developer.apple.com/download/all/?q=Xcode>，登录 Apple ID，接受许可协议，下载 **Xcode 27.1** 的 `Xcode.xip`（几个 GB）。
   这一步必须用浏览器完成，`curl` 直接下会失败。
2. 在 WSL 中安装 SDK（本地解包，**不需要** `xtool auth`）：

```bash
xtool sdk install "/mnt/c/Users/liqing/Downloads/Xcode_27.1.xip"
swift sdk list      # 输出 darwin 即安装成功
```

> 不要运行 `xtool setup`，它会强制要求 Apple 登录。
> 如果之前已经 `xtool auth` 登录过，可以在 `xtool auth` 中退出。

---

## 5. 把本仓库适配为 xtool 可构建的工程

xtool 的构建输入是 **SwiftPM 包**（`Package.swift` + `xtool.yml`），而本仓库当前是 XcodeGen 工程（`project.yml`）。
需要在仓库根目录新增两个文件；`project.yml` 保留不动，CI 继续使用它。

### 5.1 `Package.swift`

```swift
// swift-tools-version: 6.0
import PackageDescription

let weakActivityKit: [LinkerSetting] = [
    .unsafeFlags(["-Xlinker", "-weak_framework", "-Xlinker", "ActivityKit"])
]

let package = Package(
    name: "FPSync",
    platforms: [.iOS(.v16)],
    products: [
        .library(name: "FPSync", targets: ["FPSync"]),
        .library(name: "FPSyncWidgets", targets: ["FPSyncWidgets"]),
        .library(name: "FPSyncTunnel", targets: ["FPSyncTunnel"]),
    ],
    targets: [
        .binaryTarget(name: "IDevice", path: "Vendor/IDevice.xcframework"),
        .target(name: "FPSyncShared", path: "Shared"),
        .target(
            name: "FPSync",
            dependencies: ["FPSyncShared", "IDevice"],
            path: "FPSync",
            resources: [.process("Assets.xcassets")],
            linkerSettings: [
                .linkedFramework("Security"),
                .linkedFramework("SystemConfiguration"),
                .linkedFramework("NetworkExtension"),
                .linkedLibrary("z"),
                .linkedLibrary("c++"),
            ] + weakActivityKit
        ),
        .target(
            name: "FPSyncWidgets",
            dependencies: ["FPSyncShared"],
            path: "FPSyncWidgets",
            linkerSettings: [.linkedFramework("WidgetKit")] + weakActivityKit
        ),
        .target(
            name: "FPSyncTunnel",
            dependencies: ["FPSyncShared"],
            path: "FPSyncTunnel",
            linkerSettings: [.linkedFramework("NetworkExtension")] + weakActivityKit
        ),
    ]
)
```

说明：

- `FPSyncShared` 把 `Shared/` 整体编成一个库；原 XcodeGen 工程里 `Shared` 的 exclude 规则（Widget 排除 `TunnelConstants.swift`、Tunnel 排除 `PairingActivityAttributes.swift`）在 SwiftPM 下不再区分，所以三个 target 都对 `ActivityKit` 做 weak link，保证 iOS 16.0 上不会因缺少符号启动崩溃。
- `Vendor/IDevice.xcframework` 用 `binaryTarget` 引入（要求包含 `ios-arm64` 切片）。
- `Assets.xcassets` 作为资源交给 SwiftPM 处理。

### 5.2 `xtool.yml`

```yaml
version: 1
bundleID: com.sociart.fpsync
product: FPSync
infoPath: Support/Info.plist
entitlementsPath: Support/FPSync.entitlements
resources:
  - Resources/LocalDevVPN_1.3.0.c1f2.ipa
extensions:
  - product: FPSyncWidgets
    bundleID: com.sociart.fpsync.widgets
    infoPath: FPSyncWidgets/Info.plist
  - product: FPSyncTunnel
    bundleID: com.sociart.fpsync.tunnel
    infoPath: FPSyncTunnel/Info.plist
    entitlementsPath: Support/FPSyncTunnel.entitlements
```

说明：

- `resources` 路径相对仓库根目录。
- `entitlementsPath` 可选。写了之后 xtool 会用 **ad-hoc 身份本地签名**（`identity: .adhoc`），不需要 Apple 账号；纯未签名打包可以删掉这两行。
- `iconPath` 只接受 `.png`；如果 `Assets.xcassets` 没被编译，就导出 1024×1024 PNG 并设置 `iconPath:`。

---

## 6. 打包未签名 IPA

```bash
cd "/mnt/d/Tools/IOS tools/3uFPSync-iOS"
xtool dev build --configuration release --ipa
```

结束时会打印产物路径：

```
Wrote to .../FPSync.ipa
```

注意事项：

- **不要传 `--sign`**；传了才会要求 `xtool auth`。
- **不要直接跑 `xtool dev`**；默认走 `run`，要求连接设备并登录。

### 6.1 验证产物

```bash
unzip -l FPSync.ipa | head -30
unzip -p FPSync.ipa Payload/FPSync.app/Info.plist \
  | python3 -c "import sys,plistlib; print(plistlib.loads(sys.stdin.buffer.read()))"
```

---

## 7. 首次运行检查点

1. **Info.plist 变量展开**：`Support/Info.plist`、`FPSyncWidgets/Info.plist`、`FPSyncTunnel/Info.plist` 里使用了 `$(EXECUTABLE_NAME)`、`$(PRODUCT_BUNDLE_IDENTIFIER)`、`$(PRODUCT_NAME)`、`$(MARKETING_VERSION)`、`$(CURRENT_PROJECT_VERSION)`、`$(PRODUCT_MODULE_NAME)` 等 Xcode 构建变量。
   如果 xtool 没有替换这些变量，需要为 xtool 单独准备一份写死值的 plist（例如 tunnel 的主类写成 `FPSyncTunnel.PacketTunnelProvider`）。
2. **资源与图标**：确认 `Assets.xcassets` 被编译进包；否则导出 PNG 并用 `iconPath:`。
3. **xcframework**：确认 `Vendor/IDevice.xcframework` 含 `ios-arm64` 切片。
4. **先跑通工具链**：可先用 `xtool new Hello && cd Hello && xtool dev build --ipa` 验证环境，再构建本仓库，便于区分是 xtool 问题还是工程配置问题。
5. 以上流程未在本机（Windows 侧无 WSL/工具链）实测；首次跑通后建议把 `Package.swift`、`xtool.yml` 提交到 `ios16-compat` 分支。

---

## 8. 参考链接

- xtool 仓库：<https://github.com/xtool-org/xtool>
- Linux/Windows 安装文档：<https://raw.githubusercontent.com/xtool-org/xtool/main/Documentation/xtool.docc/Installation-Linux.md>
- App Extension 配置：<https://raw.githubusercontent.com/xtool-org/xtool/main/Documentation/xtool.docc/Appex.md>
- Swift Linux 安装：<https://swift.org/install/linux>
- Swiftly 使用文档：<https://www.swift.org/install/linux/swiftly/>、<https://github.com/swiftlang/swiftly>
- Swift 6.4.4 工具链下载目录：<https://download.swift.org/swift-6.4.4-release/ubuntu2404/swift-6.4.4-RELEASE/>
- Xcode 下载：<https://developer.apple.com/download/all/?q=Xcode>
