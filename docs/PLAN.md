# 留一口 / Leave a Bite：实施计划与交接

更新于 2026-12-16。这份文档面向接手开发的人或工具：产品决定、代码现状、剩下的每一步怎么做、怎样算完成。

## 1. 这是什么

一个开源的 iOS 省钱 App。把月薪分到每天，每天的钱再拆成 3–10 份，花钱时点掉一份。没花的过了零点就存下，不能再花；超支就用后面几天的。

- 名字：留一口 / Leave a Bite，副标题「每天的小预算」，口号「留一口，攒一罐」。
- 立意是简单预算：**不输入金额、没有分类、没有流水**。
- 玩法像小朋友数数一样简单，样子给大人看。动画参考 Things 的流畅自然，但**不能做成待办列表**。
- iPhone，最低 iOS 18。中文（简体）和英文。数据只存本机，不联网。

## 2. 进度

| 步骤 | 状态 |
| --- | --- |
| 1. 画风样张，选定「柔和光影」 | 完成 |
| 2. 工程骨架、预算规则 | 完成 |
| 3. 今天的画面（橘子 + 玻璃罐） | 完成；最后一轮手势修改等真机确认 |
| 5a. 第一次设置 | 完成（从第 5 步提前），还缺「挑皮肤」一步 |
| 4. 其余五种皮肤、羊圈、保险柜、换皮肤、App 图标 | **进行中**：五种皮肤、羊圈、保险柜、按皮肤选存放处已写，还没在 Mac 上编译和看样张；换皮肤、设置里挑皮肤、App 图标未做 |
| 5b. 存放处、零点结算、修改设置 | 未开始 |
| 6. 小组件、锁屏、控制中心、操作按钮、Siri | 未开始 |
| 7. 开源准备 | 未开始 |

## 3. 已经定下的规则

### 预算

- 日额 =（月薪 − 先留出来的）÷ 本发薪周期的天数。发薪日 1–31，短月取最后一天。
- 一份的面额从 1、2、5 × 10ⁿ 里选，只列出不论 28–31 天都能让每天落在 3–10 份的。
- 每天份数 = 日额 ÷ 面额取整，零头自动存下。
- 今天花完才能动明天的，明天花完轮到后天，可以跨发薪日。不弹警告，只写「已用明天 2 份」。
- 过去的日子锁定。存下的没有取出入口。
- 改设置从第一个还没动过的日子起生效。
- **皮肤只换样子，不影响账。**

### 手势

| 动作 | 结果 |
| --- | --- |
| 点一份 | 花掉。整块画面都能点，取最近的一份 |
| 往任何方向甩出去，在哪里松手都行 | 花掉，没有「滑出去算取消」 |
| 滑过几份 | 一起花掉；往回滑到上一份会松开最后那份 |
| 围成一圈的皮肤，往中心推 | 不花，弹回原位；进了中心，这次滑动作废 |
| 点空位 | 放回 |
| 今天没花完就点明天 | 镜头不过去，今天的轻轻晃一下 |
| 用了明天的 | 停 1.8 秒，自动回到今天 |

### 动画

- 手指碰到就有反应。东西从哪来、到哪去都看得见。
- 弹簧参数集中在 `App/Canvas/Motion.swift`，随时可打断、可反向。同一时间只有一个主角在动。
- 必要操作都能点按完成，滑动和长按只是捷径。减弱动态效果时改为淡入淡出。

### 画面

- 每样东西只用几个简单形状、两三种深浅，加柔和光影。大面积留白，不写实，不加表情。统一用 `Soft` 和 `Hollow` 画。
- 主画面只有一个大数字和一行金额。不用红色警告。
- **不画真钞**：钞票是自己设计的示意图案。国内《人民币图样使用管理办法》连局部图案也限制。
- **不做苹果**：Apple 商标指南不允许使用真实苹果的图像。
- 不用 Apple 表情符号当图形。

## 4. 代码地图

```
project.yml                   XcodeGen 配置。生成的 .xcodeproj 不提交
Config/Shared.xcconfig        Bundle 前缀、App Group；Local.xcconfig 覆盖，不提交
Packages/BiteKit/
  Sources/BiteCore/           纯规则，不依赖 UI
    Day / Plan / Ledger       日期、分法、账本
    LedgerStore               App Group 里的 JSON，NSFileCoordinator 协调读写
    SkinChoice                固定皮肤或每天随机（只由日期决定，相邻两天不重复）
  Sources/BiteSkins/
    Skin.swift                皮肤协议、Palette、Exit、Hub、StoreKind
    Board.swift               画一天的几份；Touch 负责所有点击和滑动判定
    Soft.swift                共用的光影画法
    Skins/OrangeSkin.swift    目前唯一的皮肤，其余照着它写
    Stores/GlassJar.swift     玻璃罐
  Sources/SkinSheet/          把皮肤导出成图片检查
App/
  Budget.swift                界面看到的账本；调试启动参数也在这里
  Canvas/CanvasView.swift     整张画布：几天并排、数字、露出的罐子
  Canvas/DayBoard.swift       一天的板和手势
  Setup/SetupView.swift       第一次设置
UITests/                      手势和设置流程
Design/StyleStudy/            画风样张，羊、钞票、保险柜的「soft」画法可以直接参考
```

要点：

- 账本里只存「用过的分法」和「哪天第几份何时花掉」，其余数字都现算。不要另存汇总值。
- `Departure` 让每一份始终留在画面树里，所以花掉和放回是同一段动画的正反方向。不要改成插入和移除。
- 设置最后一步和今天的画面共用同一块板（`CanvasView.draft`），所以点「开始」时橘子不动。
- 账本打不开时显示提示，**不能**当成新用户进入设置，见 `Budget.unreadable`。

## 5. 构建和测试

需要 Xcode 和 XcodeGen 2.42 以上。

```sh
# 如果 xcode-select 指向命令行工具：
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer

cp Config/Local.xcconfig.example Config/Local.xcconfig   # 真机需要，填自己的团队和前缀；已有就跳过
xcodegen generate                                        # 增删文件后都要重新生成

cd Packages/BiteKit
swift test                                   # 规则和点击判定，约 20 秒
swift run SkinSheet <输出文件夹>              # 每种皮肤浅色、深色各一张
cd ../..

xcodebuild test -project LeaveABite.xcodeproj -scheme LeaveABite \
  -destination "id=<模拟器 UDID>" -derivedDataPath build/DerivedData CODE_SIGN_IDENTITY=-
```

模拟器构建用 `CODE_SIGN_IDENTITY=-`（不要关掉签名），App Group 才可用。

调试启动参数，只在 Debug 构建里有：

| 参数 | 作用 |
| --- | --- |
| `-ledger 名字` | 用独立的临时账本，不碰真实数据 |
| `-seed 1` | 重建示例数据，要和 `-ledger` 一起用 |
| `-reset 1` | 清空，要和 `-ledger` 一起用 |
| `-now 2026-12-16T12:00:00+08:00` | 指定现在的时刻，用来测换日 |

## 6. 剩下的步骤

### 第 4 步：皮肤

| 皮肤 | 一份是 | 怎么摆 | 花掉时 | 存到 |
| --- | --- | --- | --- | --- |
| blueberry 蓝莓 | 一颗 | 五颗一排 | 滚走 | 玻璃罐 |
| strawberry 草莓 | 一颗 | 五颗一排 | 拿走 | 玻璃罐 |
| pomegranate 石榴 | 一粒 | 剥开的石榴里，五粒一组 | 蹦出 | 玻璃罐 |
| sheep 数羊 | 一只 | 草地上，五只一排 | 跳过栅栏跑走 | 羊圈 |
| cash 钞票 | 一张 | 钱包里错开叠放 | 抽走 | 保险柜 |

- ~~每种皮肤一个文件，实现 `Skin`，再在 `Skins.skin(_:)` 里接上。~~ 已写：`Skins/` 下五个文件，`Skins.skin(_:)` 全部接上。排成行的共用 `Rows`（五个一排，第二排左对齐）；石榴按骰子上 1–5 的点位摆。
- ~~新增 `SheepPen` 和 `Safe`。`CanvasView.storePeek` 改成按 `StoreKind` 选择。~~ 已写：三种存放处一样大，共用 `Heap` 码放；`StoreView` 按 `StoreKind` 选，`CanvasView.storePeek` 和 `SkinSheet` 都改用它。
- 这批代码是在没有 Swift 的 Linux 上写的，只用脚本核对过每种皮肤 1–10 份的落点（都在画布里、彼此至少相距 20）。接手时先 `swift test`、`swift run SkinSheet` 逐张看图，再上模拟器试手势。钞票十张时每张只露 21.6 点高，滑动连花要在真机上试手感。
- 羊跑的是花掉的；存下的羊在零点结算时进羊圈。
- 换皮肤：长按今天的画面，缩成一排卡片滑动挑选，最后一张是「每天随机」。长按要和按住一份的手势区分开，并提供不靠长按的入口（设置里）。
- 设置流程最后加「挑皮肤」。
- App 图标：用橘子画，加进 `Assets.xcassets`，再把 `project.yml` 的 `ASSETCATALOG_COMPILER_APPICON_NAME` 改成 `AppIcon`。启动背景色目前是橘子皮肤的背景。

完成标准：每种皮肤 1–10 份的 `BoardTests` 通过（测试已按 `SkinID.allCases` 覆盖）；`SkinSheet` 导出的浅色、深色图逐张看过；换皮肤后份数和金额不变。`SkinSheet` 也要改成画各自的存放处。

### 第 5 步：存放处、结算、修改设置

- 存放处：今天的画面上滑或点罐口进入，下滑返回。显示存下总额、实物、每天存下几份的小月历，可翻以前的月份。数据用 `Ledger.saved` 和 `savedPortions`。
- 设置入口（齿轮）只放在存放处：改工资、发薪日、面额、皮肤。可复用 `SetupView`，保存用 `Budget.adopt`。现在还没有修改入口，填错只能删掉重装。
- 零点结算：新一天第一次打开时播放。昨天没花的落进存放处，然后盖盖子、关栅栏，或者关保险柜门转拨盘。3 秒以内，点一下跳过，隔了几天合并成一次。用 `Ledger.settledBefore` 记录播到哪天，目前只写了初值，还没有读取它的地方。

完成标准：UI 测试用 `-now` 覆盖换日、隔几天、跳过结算、改设置只影响未动过的日子。

### 第 6 步：各种入口

- `Intents/`（App 和扩展都编译）：SpendOne、PutBack、PortionsLeft、ShowToday，统一走 `LedgerStore.update`。
- `Widgets/` 扩展：App Group 权限，Info.plist 写 `com.apple.widgetkit-extension`。
  - 小号：点一下花一份，角落放回。中号：加上明天。小组件里只能用 Button 和 Toggle，没有滑动手势。
  - 锁屏圆形和矩形可点（系统要求先解锁），单行只显示。
  - 时间线预先排好后面几个零点，不打开 App 也会换日。
  - 控制中心和操作按钮：「花一份」控件，显示还剩几份。
- App 每次改账后刷新小组件和控件；小组件改账后，App 回到前台会重新读取。
- Siri：iOS 26 起弹出可点的今日画面；iOS 18–25 直接花一份并说出结果。版本分支只放在这里。
- 系统界面统一用中性的单位「份」。

完成标准：模拟器主屏实际添加并点击；锁屏、操作按钮、Siri 在真机确认。

### 第 7 步：开源准备

中英文 README、皮肤贡献指南（写明不画真钞、不做苹果）、issue 模板、MIT 许可证、隐私清单、CI。公开仓库的 CI 用 GitHub 托管机器，不要用自托管机器，否则外部 PR 能在上面执行代码。

## 7. 还没验证的

- 只在 iOS 27.2 模拟器（iPhone 18 Pro）上跑过。iOS 18 只保证能编译，没有实际运行过。
- 没检查过小屏 iPhone、超大字号、减弱动态效果、旁白的实际体验，也没看过英文界面和设置流程的深色模式。
- 震动和手感只能在真机判断。

## 8. 第一版不做

精确金额、分类、图表、iCloud 同步、Apple Watch、iPad 专门布局、音效、提醒通知、每个小组件单独选皮肤。

## 9. 工作约定

- 每一步做完提交一次，提交前测试要通过。
- 建远程仓库、推送、发布之前先征得项目所有者同意。
- 动画要看录屏逐帧检查，不能只看测试通过。
- 以后往 `SkinID` 里加新皮肤会改变每天随机的结果，`RulesTests` 里钉住的期望值要一起更新。
