# TestFlight CI

公开仓库用 GitHub 托管的机器打 TestFlight 包。工作流只手动运行，上传到 App Store Connect 做 TestFlight 处理；不会提交 App Store 审核，也不会改测试员或测试组。

## 需要的 6 个 GitHub Secrets

在仓库 **Settings → Secrets and variables → Actions** 里添加。值只放在 Secrets 里，不要写进仓库。

| Secret | 用途 |
| --- | --- |
| `APP_STORE_CONNECT_KEY_ID` | App Store Connect API Key 的 Key ID |
| `APP_STORE_CONNECT_ISSUER_ID` | 同一页上的 Issuer ID |
| `APP_STORE_CONNECT_API_PRIVATE_KEY` | 下载的 `.p8` 私钥全文（含 `BEGIN` / `END` 行） |
| `APP_STORE_CONNECT_APP_ID` | App Store Connect 里这款 App 的 Apple ID（数字） |
| `APP_STORE_TEAM` | 开发者 Team ID |
| `BUNDLE_PREFIX` | Bundle ID 前缀。运行时写入 `Config/Local.xcconfig`，与 `Config/Local.xcconfig.example`、`Config/Shared.xcconfig` 一致 |

工作流会检查这 6 项是否都在，但不会把值打到日志里。`.p8` 写到 runner 临时目录，权限 `600`，结束时删除（失败也会删）。`Config/Local.xcconfig` 同样在结束时删除。`.ipa`、`.xcarchive` 和密钥不会作为 GitHub Artifacts 上传。

## 如何手动触发

1. 打开 GitHub 的 **Actions** 页，选 **TestFlight**。
2. 点 **Run workflow**。
3. 按需填写：
   - `build_number`：可空。空则向 App Store Connect 查询已有构建（刚上传、还在处理的也算），取 `max(最新构建号 + 1, project.yml 里的 CURRENT_PROJECT_VERSION)`。
   - `marketing_version`：可空。空则用 `project.yml` 的 `MARKETING_VERSION`。
   - `upload`：默认开启。开启时把包装到 App Store Connect，交给 TestFlight 处理；关掉则只在 runner 上 archive / export，不上传。
4. 确认运行。同一时间只会跑一个 TestFlight 任务，进行中的不会被新的一次取消。

本机也可以先看环境是否齐：

```sh
scripts/archive-testflight.sh --check
```

再 archive。需要本机已有 `Config/Local.xcconfig`，并设好环境变量 `APP_STORE_CONNECT_KEY_ID`、`APP_STORE_CONNECT_ISSUER_ID` 和 `APP_STORE_CONNECT_AUTH_KEY_PATH`（`.p8` 文件的绝对路径）：

```sh
scripts/archive-testflight.sh
scripts/archive-testflight.sh --upload
```

`--upload` 和工作流一样会先查下一个构建号，所以还要设 `APP_STORE_CONNECT_APP_ID`；也可以用 `CURRENT_PROJECT_VERSION` 自己指定。不上传时用 `project.yml` 里的构建号。

`LeaveABite` 和 `LeaveABiteWidgets` 共用同一个 marketing version 和 build number。Archive 时不签名。导出只认 archive 里的签名带着的 entitlements，所以脚本先给小组件和 App 补一个 ad-hoc 签名，把 App Group（`group.$(BUNDLE_PREFIX).leaveabite`，也就是 `group.$(APP_BUNDLE_ID)`）写进去，导出时再用 Automatic signing 和 App Store Connect API Key 重签。

## 为什么用 GitHub 托管 runner，而不用 self-hosted

这是公开仓库。GitHub 托管的标准 macOS runner（本工作流用 `xcode-27`，arm64）每次都是干净的虚拟机，外面的 fork 和 PR 拿不到你自己的 Mac，也跑不到你本机上的密钥。

Self-hosted runner 会在仓库能触发的机器上执行工作流。公开仓库里，不受信任的代码一旦跑上这台机器，就可能读到磁盘、钥匙串或同一网络里的东西。所以这里不用 self-hosted，也不用付费的 larger runner。

工程按 iOS 27 / Xcode 27 验证（`project.yml` 的 `LastUpgradeCheck` 为 2700，文档和模拟器记录是 iOS 27.2）。`macos-26` 和当前的 `macos-latest` 带的是 Xcode 26，没有 iOS 27 SDK，所以选用标准标签 `xcode-27`。
