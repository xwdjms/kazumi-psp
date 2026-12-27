# kazumi-psp

**面向 PICO 空间窗口的 Kazumi 定制版：平板级展开视角，在番剧详情页选好播放源和集数后，直接交给外部播放器。**

[![Release](https://img.shields.io/github/v/release/xwdjms/kazumi-psp?include_prereleases&label=release)](https://github.com/xwdjms/kazumi-psp/releases/latest)
![Platform](https://img.shields.io/badge/platform-PICO%20%2F%20Android%20arm64-5B8FF9)
![Upstream](https://img.shields.io/badge/upstream-Kazumi%202.5.1-6f42c1)
![License](https://img.shields.io/badge/license-GPL--3.0-green)

> 这是个人维护的非官方分支，基于 [Predidit/Kazumi](https://github.com/Predidit/Kazumi) 的稳定版 `2.5.1`。不是上游官方版本，也不代表上游作者。

## 为什么改这个分支

上游版本在 PICO 的空间窗口里以偏手机竖屏的方式排版，页面显得窄而局促；想外播时，还得先进入软件自己的播放页，再在右下角找集数，操作顺序不适合 PICO 外播。

`kazumi-psp` 只围绕两件事做改造：**把界面真正展开成平板视角**，以及**让选集到外播少走两步**。

## 这个版本有什么不同

### 平板展开视角

- 为 PICO Spatial 声明平板式窗口：默认 `1536 × 900 dp`，支持调整大小并使用横屏宽屏布局。
- PICO 真机验证：窗口映射到 `3072 × 1800`，`320 dpi`，完整配置 `sw900dp / w1536dp / h900dp`。
- 不再把内容挤在手机宽度的竖向卡片里，列表、详情和外播选择区有更充裕的横向空间。

### 详情页直接选源、选集、外播

原来的流程：

> 点右下角开始播放 → 进入内置播放页 → 解析并开始播放 → 在右下角选择第几集或换源 → 再唤起外部播放器。

现在：

1. 打开番剧详情页。
2. 直接选择播放源和具体集数。
3. 解析到视频地址后直接调用外部播放器，**不进入内置播放页，也不先在内置播放器里播放一遍**。

相关实现位于 `lib/pages/info/external_episode_sheet.dart`、`lib/services/player/ext_external_player.dart` 和 `android/app/src/main/kotlin/com/example/kazumi/MainActivity.kt`。

### 默认交给 PICO 系统播放器

- 默认外部播放器为 `com.picoxr.videoplayer`，在 PICO 上点选集后优先直接交给系统播放器。
- 仍可在外播面板选择其他已安装播放器，或使用“每次询问”模式。
- 外部播放器能否处理某个源，仍取决于解析出的视频地址、格式以及播放器自身能力；失败时可以换源或换播放器再试。

### 独立的应用身份

- 显示名称：`kazumi-psp`
- 包名：`com.predidit.kazumi.ext`
- 可以和官方 Kazumi 同时安装；数据由各自的包名隔离。

## 下载与安装

请到本仓库的 [Releases](https://github.com/xwdjms/kazumi-psp/releases/latest) 下载，不要使用上游项目的安装包。

当前正式版：**`v2.5.1-psp.3`**

- `kazumi-psp-2.5.1-arm64.apk`：面向 PICO / Android arm64 的安装包。
- `SHA256SUMS.txt`：APK 的 SHA-256 校验值。

```powershell
adb install -r kazumi-psp-2.5.1-arm64.apk
```

也可以把 APK 传到 PICO 内直接打开安装。

**签名说明：**首版由 GitHub Actions 使用仓库配置的固定签名密钥构建，与已在本机 PICO 真机验证的测试版签名一致，可直接覆盖升级该测试版。它属于个人侧载版本，不是应用商店发布签名。若之前装的是其他密钥签名的重打包版本，需要先卸载旧版；卸载前请先备份需要的规则或数据。

## 怎么用

1. 安装并打开 `kazumi-psp`，按提示完成首次使用确认。
2. 像平时一样浏览或搜索番剧，进入番剧详情页。
3. 在详情页展开外播区域，先选播放源，再直接点想看的集数。
4. 解析完成后会直接唤起 PICO 系统播放器（或你在外播设置里指定的播放器）。
5. 某个源没有结果或播放器打不开时，换一个源或更换外部播放器。

### 应用内检查更新

- 内置更新检查直接读取本仓库的 GitHub Releases `latest` 接口，**不再查询上游 Kazumi 的更新接口或镜像后端**。
- 能识别 `v2.5.1-psp.3` 这类 PSP 版本标签，并按“上游版本号 + PSP 修订号”与当前安装包比较。
- 下载时使用 GitHub Release 提供的 SHA-256 摘要校验安装包，校验通过后才交给系统安装器；签名与已安装版本一致时可以覆盖升级。
- `v2.5.1-psp.1` 的内置更新仍指向上游，需要手动安装一次新版；`v2.5.1-psp.2` 的构建修订号误写为 `1`，会反复提示同一版本，安装 `v2.5.1-psp.3` 后已修正。

### 番剧搜索与网络加速

- 搜索默认使用 Bangumi 条目接口；本分支没有打包上游私有的镜像签名密钥，因此镜像模式的搜索会自动改用官方 API 的 ECH 加密通道，不再发送会被镜像拒绝的空签名请求。
- 搜索请求失败时会显示“搜索失败”并提供重试，不再把网络错误误报成“没有找到番剧”。

## 自动跟随上游更新

工作流：[`.github/workflows/kazumi-psp-upstream.yml`](.github/workflows/kazumi-psp-upstream.yml)

- **检查时间：**每天北京时间约 `11:17`；也可在 Actions 页面手动运行。
- **更新依据：**只追 `Predidit/Kazumi` 的纯数字稳定版本标签，按版本号取最新，例如 `2.5.1`。
- **更新方式：**把新稳定标签合并进本仓库 `kazumi-psp` 分支，原来的 `kazumi-psp` 改造提交保持在这条历史上。
- **冲突处理：**上游改动与定制改动冲突时，工作流直接失败并放弃本次合并，不覆盖、不强推、不发布半成品。
- **构建与发布：**合并成功后使用固定并实测过的 Flutter `3.50.3` 构建 arm64 APK。只有构建和校验都通过，才推送合并后的分支，并在 Actions Artifacts 以及本仓库 Releases 中发布新版本。
- **Release 命名：**后续新上游版本自动发布使用 `v<上游版本>-psp.1`。同一上游版本的修复版更新根目录 `PSP_REVISION` 并推送到 `kazumi-psp` 分支，工作流会按该修订号构建并发布 `v<上游版本>-psp.N`；构建参数和 Release 标签使用同一个修订号，避免安装后仍提示升级。手动 `force_build` 仍只上传 Artifacts，不创建 Release。
- **不会做什么：**本仓库不运行上游的多平台发布流水线，不推送上游仓库，也不创建上游那种全平台 Release。

### 构建签名

仓库 Actions 已使用固定签名密钥。工作流同样支持以下 Secrets 以重建或轮换签名：

| Secret | 用途 |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | keystore 文件单行 Base64 |
| `ANDROID_KEYSTORE_PASSWORD` | keystore 密码 |
| `ANDROID_KEY_ALIAS` | 密钥别名 |
| `ANDROID_KEY_PASSWORD` | 密钥密码 |

更换签名密钥后，已安装旧签名的设备需要卸载重装一次。

## 从源码构建

已验证环境：Flutter `3.50.3`、JDK 21、Android SDK。

```powershell
git clone --branch kazumi-psp https://github.com/xwdjms/kazumi-psp.git
cd kazumi-psp
flutter pub get
flutter build apk --release --target-platform android-arm64 --no-pub
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

构建时可通过环境变量 `KAZUMI_PSP_KEYSTORE`、`KAZUMI_PSP_KEYSTORE_PASSWORD`、`KAZUMI_PSP_KEY_ALIAS`、`KAZUMI_PSP_KEY_PASSWORD` 指定签名；未指定时 `android/app/build.gradle` 回退到本机调试签名。

## 许可证与来源

- 上游代码及本分支修改均按 **GNU GPL v3.0** 发布，完整条款见根目录 [`LICENSE`](LICENSE)，上游来源为 [Predidit/Kazumi](https://github.com/Predidit/Kazumi)。
- 分发本分支的 APK 或修改版时，请同时提供对应源码、保留许可证和版权声明，并说明已做修改。
- 上游美术资源：应用图标原作者为 [Yuquanaaa](https://www.pixiv.net/users/66219277)，上游声明该图标仅获授权在原项目中使用，不属于可自由再分发的素材；内嵌 Mi Sans 字体由 Xiaomi 开发并拥有版权。公开分发衍生版本前请自行确认素材授权或替换。
- 本项目不收集用户数据，也不包含遥测；实际使用请遵守所在地法律法规及内容来源的使用条款。
