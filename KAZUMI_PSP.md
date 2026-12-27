# Kazumi PSP

Kazumi PSP 是 [Predidit/Kazumi](https://github.com/Predidit/Kazumi) 的一个个人定制分支，主要服务于 PICO 空间环境中的横屏、外播场景。上游代码仍按 GNU GPL v3.0 授权，本分支的修改同样按 GPL-3.0 发布。

## 和上游的关系

- 基线是官方稳定标签，本分支目前为 `2.5.1`（上游提交 `3f28ae8b90579a71b5d28e3c7e588fb578c78566`）。
- 分支 `kazumi-psp` 在上游标签之上只追加本项目的定制提交；不删除上游的许可证、版权声明或 Git 历史。
- 上游继续更新时，通过 GitHub Actions 自动合并新的稳定标签、重新构建 APK。遇到上游改动冲突时不会强行覆盖，也不会推送半成品；需在本机解决冲突后再继续。

## 本分支的改动

1. **平板展开视角**：Android Manifest 为 PICO Spatial 声明 `1536x900 dp` 的默认窗口、可调整大小和横屏，Flutter 使用宽屏布局。
2. **详情页直接外播**：在番剧详情页即可选择播放源和集数，解析到视频直链后直接交给外部播放器；无需先打开内置播放页。核心代码位于 `lib/pages/info/external_episode_sheet.dart`、`lib/services/player/ext_external_player.dart` 和 `android/app/src/main/kotlin/com/example/kazumi/MainActivity.kt`。
3. **默认使用 PICO 系统播放器**：默认目标为 `com.picoxr.videoplayer`，不再内置 AoLei 包名或优先逻辑；仍可在外播面板选择其他已安装播放器，或每次弹出系统选择器。
4. **独立安装身份**：应用显示名为 `kazumi-psp`，`applicationId` 为 `com.predidit.kazumi.ext`，可以和官方 Kazumi 同时安装。
5. **搜索网络回退**：本分支不携带上游私有的 Bangumi 镜像签名密钥；镜像模式下遇到需要签名的搜索请求时改走官方 API 的 ECH 通道，其它镜像加速路径保持不变。

## 自动跟随上游更新

工作流：[`.github/workflows/kazumi-psp-upstream.yml`](.github/workflows/kazumi-psp-upstream.yml)。

它每天定时检查上游标签，也可在 Actions 页面手动运行：

1. 拉取 `Predidit/Kazumi` 的最新版本标签。
2. 如果该标签已经在本分支历史中，则不重复构建（手动运行可勾选 `force_build`）。
3. 否则把上游标签合并进 `kazumi-psp` 分支；出现冲突则失败并保留远端原状。
4. 在合并结果上运行 `flutter pub get` 并构建 arm64 release APK；构建成功才推送合并结果并上传 APK artifact。

APK 同时出现在该次 Actions 运行的 Artifacts（`kazumi-psp-<上游版本>-arm64`）和本仓库 Releases（`v<上游版本>-psp.1`）中。只有确实合并了新上游稳定标签，或推送了 `PSP_REVISION` 修订提交的运行才会发布 Release；手动 `force_build` 仅验证构建。上游继承的多平台发布工作流已在本仓库禁用。

工作流目前固定使用已经通过实际构建验证的 Flutter `3.50.3`。上游 `pubspec.yaml` 的 `flutter_native_splash` 在本分支的 Android 构建中不参与运行时，但它的开发插件会在 CI 发布构建里被误注册，因此本分支移除了这个开发依赖。以后升级 Flutter 或上游调整这些依赖时，需要重新跑一次带 `force_build` 的手动构建验证。

应用内更新只读取本仓库的 GitHub Releases `latest`。构建修订号必须和 Release 标签里的 `-psp.N` 一致：自动合并新上游版本固定使用 `1`（`v<上游版本>-psp.1`）；同一上游版本的修复版把根目录 `PSP_REVISION` 改为新的数字并推送到 `kazumi-psp` 分支，工作流会用该数字同时作为 `--dart-define=FORK_REVISION` 和 Release 标签发布。当前 `PSP_REVISION` 为 `3`，源码默认修订号也是 `3`（对应 `v2.5.1-psp.3`）。

### 自动构建签名

未配置密钥时，工作流和本机一样使用 Android debug 签名，可直接测试，但 CI 每次新建的 debug 密钥与手机/头显上已安装的本地 debug 签名 APK 不一致，无法覆盖升级。要得到固定签名的自动构建，在本仓库的 **Settings → Secrets and variables → Actions** 添加：

| Secret | 含义 |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | release keystore 文件的 Base64（单行） |
| `ANDROID_KEYSTORE_PASSWORD` | keystore 密码 |
| `ANDROID_KEY_ALIAS` | 密钥别名 |
| `ANDROID_KEY_PASSWORD` | 密钥密码 |

配置后工作流把 keystore 解码到 runner 的临时目录，`android/app/build.gradle` 自动使用该 release 签名；首次切换签名需要卸载旧 debug 版再安装一次。

## 本地构建

已验证工具链为 Flutter `3.50.3`、Android SDK 和 JDK 21：

```powershell
flutter pub get
flutter build apk --release --target-platform android-arm64 --no-pub
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

产物为 arm64 单 ABI。修改 Dart 代码后如遇增量构建异常，先 `flutter clean` 再构建。

## 许可证与第三方资源

- 根目录 `LICENSE` 是 GNU GPL v3.0；修改、使用、再分发代码均允许，分发修改后的 APK 或源码时须遵守 GPL-3.0：提供对应源码、保留许可证及版权声明、标明改动，且不得对接收者追加限制。
- 上游 README 的“美术资源”说明项目图标与 Mi Sans 字体的权利人和授权范围，它们不因代码采用 GPL 而自动变成可任意使用的自由素材；公开分发衍生版前请确认这些素材的授权，或替换为自己的素材。
- 本文件不是法律意见；对外发布时建议同时保留上游 README、许可证和来源链接。
