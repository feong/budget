import BiteCore
import BiteSkins
import SwiftUI
import UIKit

/// 整个 App 的画布：中间是今天，右边露出明天，下面露出存放处。往上就是存放处，设置和消费历史从那里进。
struct CanvasView: View {
    @Environment(Budget.self) private var budget
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Screen { case today, store, settings, history, editMoney, editCount, currency, tags }

    /// 镜头对着今天往后第几天。
    @State private var focus = 0
    /// `focus` 是从哪天往后数的。账本一换日子，先照新的今天重新数（`recount`），再做别的。
    @State private var counted: Day?
    @State private var goHome: Task<Void, Never>?
    /// 正一页页退去哪（`retreat`）。只在 `goHome` 还等着下一步的时候算数。
    @State private var heading: Screen?
    /// 手指正在左右拖，或刚拖完一小会儿。这时两边露出的几天不当作被点了：快速一甩手指可能还停在旁边那块上，
    /// 按钮会以为是点，和拖动的换一天叠在一起，镜头就多跳一格。
    @State private var paging = false
    /// 往回滑的路上（点“‹ 今天”，或者用了以后的日子、停一会儿回今天），正看着的那天后面多摆出来的几天。滑完归零。
    @State private var homing = 0
    /// 往后滑的路上（点“能花的那天”），正看着的那天前面多摆出来的几天。滑完归零。
    @State private var leaping = 0
    /// 退到后台过，那时是哪天：再回到前台时算一次打开，镜头停到能花的那天（见 `land`）。拉下控制中心这种不算。
    @State private var backgrounded: Day?
    /// 往后去不了时，被拒的那一天轻轻晃一下。按哪一天各记各的次数，只有被拒的那块会晃。
    @State private var nudges: [Day: Int] = [:]
    /// 刚点了还没轮到的哪一天：份数下面那行写两三秒为什么花不掉，见 `refuse`。
    @State private var refused: Day?
    @State private var refusing: Task<Void, Never>?
    /// 点数字旁边的按钮回退了几次，只用来触发手感。
    @State private var undone = 0
    /// 这一次连着花的到点了（最后一份过了一分钟）就加一，让数字下面那行再看一次。账没变，画面不会自己重算。
    @State private var purchaseCheck = 0
    /// 回退按钮到点收起时让画面重看一次（见 `reading` 里的 `.task(id: budget.undoEnds)`）。
    @State private var undoCheck = 0
    /// 选好标签、过一小会儿收起来的那一次：它最后一份是什么时候点的。又花了就是新的一次，标签照样出来。
    @State private var tagsPutAway: Date?
    @State private var puttingTagsAway: Task<Void, Never>?
    /// 没有容器的几种：它们已经从标签那一排底下让开、标签摆出来了的那一次，它第一份是什么时候点的。
    @State private var tagsCleared: Date?
    /// 点了几次标签，只用来触发手感。
    @State private var tagged = 0
    /// 标签那一排放不下、能左右滑：从它上面左右拖不翻页。
    @State private var tagsSlide = false
    @State private var naming: TagNaming.Request?
    /// 回退按钮刚收起来，它的地方还占着接手指（见 `undoButton`）：从什么时候算起。不占了是 nil。
    @State private var undoResting: Date?
    /// 引导最后一步，剩下的都存进去了：底下摆出「开始用」。
    @State private var guideDone = false
    /// 设置的最后一步正在试的分法。今天的橘子先按它来画，点"开始"后还是同一个橘子。
    @State private var draft: Plan?
    /// 设置最后一步正在试的皮肤。点"开始"时才记进账本。
    @State private var draftSkin: SkinChoice?
    /// 长按今天的画面后，或者在设置里点了「样子」，正在挑皮肤。滑回去的路上还是真，走完才收掉。
    @State private var picking = false
    /// 镜头在打开换样子的那一页（今天或设置，0）和换样子（1）之间的位置。和点进改钱数一样：换样子从右边进来，
    /// 往右拖跟着手指走，打开它的那一页同时从后面跟出来。
    @State private var stage = Track()
    /// 这次在换样子页上的拖动不算返回。
    @State private var stageIgnored = false
    /// 镜头停在哪：今天、存放处、设置、消费历史、改每月能花多少、改分成几份、选货币、标签。
    @State private var screen = Screen.today
    /// 新一天第一次打开时正在播的那一段，见 `beginNewDay`。
    @State private var ceremony: Ceremony?
    @State private var ceremonyRun: Task<Void, Never>?
    /// 存放处的盖子（柜门）开着：新一天收昨天剩下的时候。
    @State private var lidOpen = false
    /// 盖子掀低一点：在存放处那一页掀开时，它上面紧挨着「照这样花，月底还能剩」那行字。
    @State private var lidLow = false
    /// 换月时上个月的罐子走开、这个月的罐子进来走到哪了：0 是还没换，1 是换好了。只在新一天那一段里有用。
    @State private var swap: CGFloat = 0
    /// 换月那一段播完以后，份数下面那行再写几秒上个月一共存下多少，换罐子那一下太快，来不及看。
    @State private var lastMonth: Rollover?
    /// 最近一次落进存放处的几份。播完了也留着：换成不落的画法时，罐口那几份会闪一下。
    @State private var landing: Arrival?
    /// 点了“提前存下”后，存放处开盖、接住、盖上的那一段，见 `closeEarly`。
    @State private var closingRun: Task<Void, Never>?
    /// 轮到了、镜头也去过的以后的日子。轮到了也先盖着，镜头移过去才打开；打开过的一直开着，又轮不到它时才盖回去。
    @State private var revealed: Set<Day> = []
    @State private var revealing: Task<Void, Never>?
    /// 镜头在今天（0）和存放处（1）之间的位置。今天、存放处和罐子都只看它。
    @State private var rise = Track()
    /// 镜头在存放处（0）和它右边那一页（1，设置或者消费历史）之间的位置，像镜头往右移：存放处整页往左走，那一页从右边跟进来。
    @State private var side = Track()
    /// 存放处右边现在是消费历史，不是设置。滑回存放处的路上也还是，走完才收掉。
    @State private var browsing = false
    /// 打开消费历史时停在哪天，nil 是从最近的看起。每打开一次换一页新的（`editID`）。
    @State private var browseFrom: Day?
    /// 打开消费历史的时候罐子里有几份。在那里退了款、多存下几份的，回到存放处看着它们落进去。
    @State private var storedBefore = 0
    /// 左右拖着看几天时，镜头离正看着的那天几格，往后为正。
    @State private var pan = Track(-1...1)
    /// 存放处、设置两页摆出来了没有，见 `setUpPages`。
    @State private var storeReady = false
    @State private var settingsReady = false
    /// 存放处画面里罐子该放的位置，由存放处报上来。
    @State private var storeSlot: CGRect?
    /// 这次在设置页的拖动先往别的方向走了，不算返回，一直到松手都不管它。
    @State private var swipeIgnored = false
    /// 镜头在设置（0）和设置里点进去的那一页（1，改每月能花多少、份数或选货币）之间的位置。和进设置一样像镜头往右移。
    @State private var deep = Track()
    /// 设置里点进去的是哪一页。滑回设置的路上 `screen` 已经是设置了，这一页还得画着，走完才收掉。
    @State private var editPart: SetupView.Editing.Part?
    /// 设置里「分成几份」那一页正在试的分法。还没点过是 nil，照现在的来。
    @State private var trying: Plan?
    /// 设置里点进去的是选货币那一页。和 `editPart` 一样，滑回设置走完才收掉。
    @State private var choosingCurrency = false
    /// 设置里点进去的是标签那一页。同上。
    @State private var editingTags = false
    /// 每点进去一次加一，换一页新的，上次没存的不会留下来。
    @State private var editID = 0
    /// 这次在点进去那一页的拖动先往别的方向走了，不算返回。
    @State private var diveIgnored = false
    /// 存放处里的东西跟着手机动：玻璃罐里的滚，水里的鱼、草地上的羊往低的那边去。
    @State private var tilt = Tilt()
    /// 锦鲤的那片水、小羊的那片草地：整块屏幕都是，今天的几只、存下的都在里面自己动。
    @State private var wilds = Wilds()

    private var skin: any Skin { Skins.skin((draftSkin ?? budget.ledger.skin).skin(on: budget.today)) }
    /// 正用着的那片活的地方。有容器的皮肤没有。
    private var wild: (any Habitat)? { skin.wild.map { wilds[$0] } }
    /// 今天、后面两天和昨天的份数。照片按它们提前读好：昨天的在新一天收剩下的时候露面。
    private var counts: [Int] { [0, 1, 2, -1].map { budget.ledger.portions(on: budget.today + $0) } }
    private var focusDay: Day { budget.today + focus }
    /// 存放处里存着几份：这一期里之前每天剩下的，今天提前存下了也算上。
    private var stored: Int {
        let ledger = budget.ledger, today = budget.today
        let period = ledger.plan(on: today)?.period(containing: today)
        return ledger.saved(since: period?.start, before: ledger.savedEnd(today: today)).portions
    }

    /// 正看着存放处时，罐子里装的是什么：这时候罐子里的东西（水里的鱼、草地上的羊）跟着手机动。在别处、退到后台、打开了“减弱动态效果”时是 nil。
    private var shaking: Lot? {
        guard screen == .store, phase != .background, !reduceMotion, !picking, ceremony == nil,
              !budget.needsSetup, !budget.unreadable else { return nil }
        return Lot(skin: skin.id, count: stored)
    }

    /// 一种皮肤的几份。
    private struct Lot: Equatable {
        var skin: SkinID
        var count: Int
    }

    /// 新的一个月第一次看到今天的画面时，上个月的回顾（见 `RecapCard`）。等新一天那一段播完、只在今天这一页、没在挑皮肤时出现。
    /// 点掉了这个月就是 nil。
    private var recap: MonthRecap? {
        guard screen == .today, !picking, ceremony == nil, !budget.unreadable else { return nil }
        return budget.recap
    }

    var body: some View {
        @Bindable var budget = budget
        GeometryReader { proxy in
            let size = proxy.size
            let side = min(size.width * 0.88, size.height * 0.46), boardBottom = size.height * 0.385 + side / 2
            // 今天和存放处上下错开整块屏幕的高度（连上下安全区）。只错开安全区里的高度时，
            // 回到今天后存放处的顶栏（返回和齿轮）还露在屏幕最底下的那条安全区里。
            // 两边错开得一样多，罐子的位置照样是 `rise` 的一次函数，算法不用变。
            let travel = size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom
            // 今天这一页在眼前，也没被上个月的回顾盖着：点得到，旁白读得到（12-25：原来旁白会读到卡片底下的板子，还能在那里花掉一份）。
            let recap = self.recap, home = !away && !picking && recap == nil
            ZStack {
                skin.palette.backdrop(scheme).ignoresSafeArea().zIndex(-2)
                if let wild, !budget.unreadable {
                    WildScene(place: wild, stock: stock, layout: places(side: side, in: size, top: proxy.safeAreaInsets.top, height: travel), focus: focusDay,
                              tracks: .init(pan: pan, rise: rise, side: self.side, deep: deep, stage: stage), tilt: tilt, picking: screen == .today)
                        // 锦鲤换成小羊：旧的那片淡掉，新的一片淡进来，不是把水改成草地。
                        .id(skin.wild)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .transition(.opacity)
                        // 排在哪一层要写明：不写的话，正淡掉的那片会沉到底色后面，看着是一下子没了。
                        .zIndex(-1)
                }
                if budget.unreadable {
                    Text("problem.unreadable")
                        .font(.system(size: 17, weight: .medium, design: .rounded))
                        .foregroundStyle(skin.palette.ink(scheme))
                        .multilineTextAlignment(.center)
                        .padding(40)
                } else {
                    ZStack { days(side: side, in: size) }
                        // 滑回今天走完了，多摆出来的几天收掉。
                        .onChange(of: pan.moving) { _, moving in
                            if !moving && (homing > 0 || leaping > 0) {
                                homing = 0
                                leaping = 0
                            }
                        }
                        // 镜头停到刚轮到的那天上，它才打开。又轮不到的（回退了前面的），下次轮到时也要等镜头过去。
                        .onChange(of: focus) { _, now in reveal(budget.today + now) }
                        .onChange(of: budget.ledger.openDay(today: budget.today)) { _, open in
                            revealed = revealed.filter { $0 <= (open ?? budget.today) }
                        }
                        // 挑皮肤时，今天的画面缩小退开，让位给一排卡片；往右拖返回时跟着手指一点点回来。
                        .modifier(Behind(track: stage))
                        .modifier(Page(rise: rise, side: self.side) { rise, _ in (CGSize(width: 0, height: -rise * travel), 1 - rise) })
                        .present(home)
                    // 存放处一直留着，平时就等在今天底下。手指一动才去摆的话，第一下会卡住。
                    if storeReady {
                        StoreScreen(skin: skin, rise: rise) { go(.today) } settings: { go(.settings) } history: { browse(from: $0) }
                            placed: { storeSlot = $0 }
                            .equatable()
                            // 点一下水面、草地，近处的鱼、羊吓一跳跑开。按钮、曲线照旧归它们自己。
                            .gesture(SpatialTapGesture(coordinateSpace: .global).onEnded { wild?.stir(at: $0.location, on: nil) }, isEnabled: wild != nil)
                            .modifier(Page(rise: rise, side: self.side) { rise, side in
                                (CGSize(width: -side * size.width, height: (1 - rise) * travel), rise * (1 - side))
                            })
                            .present(screen == .store, hushed: true) { go(.today) }
                            .zIndex(1)
                    }
                    // 设置页也一直等在存放处右边，点齿轮或往右拖返回时两页一起走。点进改钱数、改份数、选货币时往左走开，
                    // 往右拖返回时从左边跟出来。换样子也一样，那时 `stage` 管它。
                    if settingsReady {
                        let fromSettings = screen == .settings
                        SettingsView(skin: skin) { go(.editMoney) } editCount: { go(.editCount) } pickCurrency: { go(.currency) }
                            pickSkin: { pickSkin() } editTags: { go(.tags) } guide: { replayGuide() } close: { go(.store) }
                            .equatable()
                            // 点得到的范围和返回手势要放在位移和 present 里面：放在外面时，
                            // 按的是没挪开的整屏，等在画面外的设置页会把存放处（连齿轮）整个挡住。
                            .contentShape(Rectangle())
                            // 用整屏的坐标量手指走了多远：手势挂在设置页上，设置页又跟着手指移，
                            // 按设置页自己的坐标量的话，页面一挪，量出来的距离就变小，页面又被拉回去，来回抖。
                            .modifier(Dragging(space: .global) { swipeBack($0, width: size.width) } ended: { endSwipe($0) } broken: {
                                swipeIgnored = false
                                if self.side.held { turn(to: .settings) }
                            })
                            // 右边现在是消费历史的话，设置就一直等在画面外。
                            .modifier(Page(rise: rise, side: self.side) { _, side in
                                browsing ? (CGSize(width: size.width, height: 0), 0) : (CGSize(width: (1 - side) * size.width, height: 0), side)
                            })
                            .modifier(Shift(track: deep) { deep in (CGSize(width: -deep * size.width, height: 0), 1 - deep) })
                            // 从设置打开的换样子：设置往左走开，往右拖返回时从左边跟出来。从今天打开的，设置不动。
                            .modifier(Shift(track: stage) { stage in
                                guard fromSettings else { return (away: .zero, fade: 1) }
                                return (away: CGSize(width: -stage * size.width, height: 0), fade: 1 - stage)
                            })
                            .present(screen == .settings && !picking, hushed: true) { go(.store) }
                            // 进出存放处靠 `side`，进出改钱数、改份数、选货币靠 `deep`，进出换样子靠 `stage`。
                            .zIndex(1)
                    }
                    // 消费历史也在存放处右边，进出和设置一模一样。每次打开都是新的一页，滑回去走完就收掉。
                    if browsing {
                        HistoryView(skin: skin, start: browseFrom) { refocus() } close: { go(.store) }
                            .equatable()
                            .id(editID)
                            .contentShape(Rectangle())
                            .modifier(Dragging(space: .global) { swipeBack($0, width: size.width) } ended: { endSwipe($0) } broken: {
                                swipeIgnored = false
                                if self.side.held { turn(to: .history) }
                            })
                            .modifier(Page(rise: rise, side: self.side) { _, side in (CGSize(width: (1 - side) * size.width, height: 0), side) })
                            .present(screen == .history, hushed: true) { go(.store) }
                            .onChange(of: self.side.moving) { _, moving in if !moving && self.side.end == 0 { browsing = false } }
                            .transition(.identity)
                            .zIndex(1)
                    }
                }
                if budget.needsSetup {
                    SetupView(skin: skin, boardBottom: boardBottom, draft: $draft, skinDraft: $draftSkin)
                        .transition(.opacity.animation(.easeOut(duration: 0.18)))
                        .zIndex(1)
                } else if !budget.unreadable {
                    if picking {
                        SkinPicker(current: budget.ledger.skin, today: budget.today,
                                   count: budget.ledger.portions(on: budget.today),
                                   spent: budget.ledger.spentIndexes(on: budget.today), width: size.width,
                                   // 停在中间、或者点了一张，马上换上，页面不关，可以接着比。返回才回到打开它的地方。
                                   choose: { choice in withAnimation(Motion.camera) { budget.choose(choice) } },
                                   close: { unpick() },
                                   stage: stage,
                                   swipe: { value, strip in pickBack(value, from: strip, width: size.width) },
                                   ended: { value in endPickBack(value) },
                                   broken: {
                                       stageIgnored = false
                                       if stage.held { stage.go(to: 1) }
                                   })
                        // 和改钱数那一页一样从右边进来，往右拖跟着手指滑回去。
                        .modifier(Shift(track: stage) { stage in (CGSize(width: (1 - stage) * size.width, height: 0), stage) })
                        .present(stage.end == 1) { unpick() }
                        // 滑回去走完了，这一页收掉。
                        .onChange(of: stage.moving) { _, moving in if !moving && stage.end == 0 { picking = false } }
                        .transition(.identity)
                        .zIndex(2)
                    }
                    reading.position(x: size.width / 2, y: size.height * 0.385 + side / 2 + size.height * 0.115)
                        .modifier(Page(rise: rise, side: self.side) { rise, _ in (CGSize(width: 0, height: -rise * travel), 1 - rise) })
                        .modifier(Behind(track: stage))
                        // 等设置里的按钮退场了再出来。
                        .transition(.opacity.animation(Motion.camera.delay(0.16)))
                        .present(home)
                    // 刚花完的一小会儿，「这一次花了 ¥252」和罐子中间出来一排标签，点一个就记上（12-23 Feong）。
                    let bar = tagStrip(side: side, in: size)
                    tagBar(height: bar.height)
                        .position(x: size.width / 2, y: bar.midY)
                        .modifier(Page(rise: rise, side: self.side) { rise, _ in (CGSize(width: 0, height: -rise * travel), 1 - rise) })
                        .modifier(Behind(track: stage))
                        .present(home)
                    // 新用户的引导（12-24 Feong）：顶上两行字、底下一个按钮，练的就是中间真的今天。
                    guide(side: side, in: size)
                        .modifier(Page(rise: rise, side: self.side) { rise, _ in (CGSize(width: 0, height: -rise * travel), 1 - rise) })
                        .modifier(Behind(track: stage))
                        .present(home)
                    // 看着以后的日子时，左上角出现“‹ 今天”，点一下回到今天。放在顶上像返回，带着字，
                    // 和数字旁边只有图标的回退按钮（放回刚花的一份）分开：一个管看哪天，一个管钱。
                    todayButton
                        .padding(.leading, 20)
                        .padding(.top, topRow(side: side, in: size))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .modifier(Page(rise: rise, side: self.side) { rise, _ in (CGSize(width: 0, height: -rise * travel), 1 - rise) })
                        .modifier(Behind(track: stage))
                        .present(home)
                    // 看着今天时右上角出现“提前存下”，和“‹ 今天”在同一排、正好相反：一个只在看着今天时有，一个只在看着以后时有，
                    // 不会同时出现。带字，和数字旁边只有图标的回退按钮分开。
                    // 今天已经不能花、看着的又不是能花的那天时，同一个地方换成“能花的那天”。“提前存下”只在今天还能花时有，两个不会同时出现。
                    ZStack(alignment: .topTrailing) {
                        closeButton
                        openDayButton
                    }
                        .padding(.trailing, 20)
                        .padding(.top, topRow(side: side, in: size))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .modifier(Page(rise: rise, side: self.side) { rise, _ in (CGSize(width: 0, height: -rise * travel), 1 - rise) })
                        .modifier(Behind(track: stage))
                        .present(home)
                    if skin.wild != nil {
                        // 没有容器：今天底下漂着几片小荷叶、长着一丛高草，往上拖，跟着水和草地一起往上走，存下的就在底下那一段里。
                        way(covered: recap != nil)
                            .position(x: size.width / 2, y: size.height + proxy.safeAreaInsets.bottom)
                            .modifier(Page(rise: rise, side: self.side) { rise, side in (CGSize(width: -side * size.width, height: -rise * travel), 1 - rise) })
                            .modifier(Behind(track: stage, shrink: 0))
                            .transition(.asymmetric(insertion: .offset(y: 160), removal: .opacity))
                    } else {
                        // 只有一个罐子：今天底下露出的那截，和存放处里的是同一个，跟着手指从一个位置平滑移到另一个位置。
                        // 去设置时跟着存放处一起往左走。
                        jar(in: size, covered: recap != nil)
                            // 换样子时和今天一起退开。从设置打开时它跟着存放处在画面外，淡不淡都看不见。
                            .modifier(Behind(track: stage, shrink: 0))
                            .transition(.asymmetric(insertion: .offset(y: 160), removal: .opacity))
                            .zIndex(1.5)
                    }
                    // 设置里点进去的一页从右边进来，往右拖跟着手指滑回设置，和设置滑回存放处一样。
                    if let part = editPart {
                        let start = budget.ledger.nextPlanStart(today: budget.today)
                        if let plan = budget.ledger.plan(on: start) {
                            SetupView(skin: skin, boardBottom: boardBottom, draft: $trying, skinDraft: .constant(nil),
                                      editing: .init(plan: plan, part: part, count: plan.portions(on: start))) { go(.settings) }
                                .id(editID)
                                // 和设置页一样：点得到的范围和手势放在位移里面，手指的距离按整屏量。
                                .contentShape(Rectangle())
                                // 和今天一样：点一下空地方，水面荡开一圈，近处的羊抬头看过来。
                                .gesture(SpatialTapGesture(coordinateSpace: .global).onEnded { wild?.stir(at: $0.location, on: Wild.trial) }, isEnabled: wild != nil && part == .count)
                                .modifier(Dragging(space: .global) { diveBack($0, width: size.width) } ended: { endDive($0) } broken: {
                                    diveIgnored = false
                                    if deep.held { deep.go(to: 1) }
                                })
                                .modifier(Shift(track: deep) { deep in (CGSize(width: (1 - deep) * size.width, height: 0), deep) })
                                .present(diving) { go(.settings) }
                                // 滑回设置走完了，这一页收掉。
                                .onChange(of: deep.moving) { _, moving in if !moving && deep.end == 0 { editPart = nil } }
                                .transition(.identity)
                                .zIndex(1.6)
                        }
                    }
                    // 选货币也是设置里点进去的一页，进出和上面的一样。点一种就换上，滑回设置。
                    if choosingCurrency {
                        CurrencyPicker(skin: skin, selected: budget.ledger.currency ?? CurrencyPicker.regional, note: "currency.note") { code in
                            withAnimation(Motion.touch) { budget.useCurrency(code) }
                            go(.settings)
                        } close: { go(.settings) }
                            .id(editID)
                            .contentShape(Rectangle())
                            .modifier(Dragging(space: .global) { diveBack($0, width: size.width) } ended: { endDive($0) } broken: {
                                diveIgnored = false
                                if deep.held { deep.go(to: 1) }
                            })
                            .modifier(Shift(track: deep) { deep in (CGSize(width: (1 - deep) * size.width, height: 0), deep) })
                            .present(diving) { go(.settings) }
                            .onChange(of: deep.moving) { _, moving in if !moving && deep.end == 0 { choosingCurrency = false } }
                            .transition(.identity)
                            .zIndex(1.6)
                    }
                    // 标签也是，进出一样。
                    if editingTags {
                        TagsView(skin: skin) { go(.settings) }
                            .id(editID)
                            .contentShape(Rectangle())
                            .modifier(Dragging(space: .global) { diveBack($0, width: size.width) } ended: { endDive($0) } broken: {
                                diveIgnored = false
                                if deep.held { deep.go(to: 1) }
                            })
                            .modifier(Shift(track: deep) { deep in (CGSize(width: (1 - deep) * size.width, height: 0), deep) })
                            .present(diving) { go(.settings) }
                            .onChange(of: deep.moving) { _, moving in if !moving && deep.end == 0 { editingTags = false } }
                            .transition(.identity)
                            .zIndex(1.6)
                    }
                }
                if let ceremony, ceremony.dropped > 0, !budget.unreadable {
                    // 在罐子后面飞，进罐口时像是掉了进去。
                    strays(ceremony, in: size).zIndex(1.4)
                    catcher(ceremony).zIndex(3)
                }
                #if DEBUG
                if DebugLaunch.calm, let wild { WildMarks(place: wild, day: screen == .editCount ? Wild.trial : focusDay) }
                #endif
                // 新的一个月第一次回到今天：上个月的回顾盖在最上面，点一下收掉，这个月不再出现。
                ZStack {
                    if let recap {
                        RecapCard(recap: recap, currency: budget.ledger.currency ?? "CNY", skin: skin) {
                            withAnimation(.easeOut(duration: 0.25)) { budget.dismissRecap() }
                        }
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    }
                }
                .animation(.easeOut(duration: 0.3), value: recap?.month)
                .zIndex(4)
            }
            // 上下拖：今天往上拖出存放处，存放处往下拖回今天，画面跟着手指走，松手看拖了多远、甩得多快决定去留。
            // 在今天的板子上拖是花钱，所以上下只认板子以外开始的；左右只要没按在还能花的一份上就是翻页。
            .modifier(Dragging {
                drag($0, size: size, side: side, travel: travel)
            } ended: {
                endDrag($0, size: size, side: side)
            } broken: {
                // 被系统打断：从当时的位置退回原来的画面。
                paging = false
                if rise.held { move(to: screen) }
                if pan.held { pan.go(to: 0) }
            })
        }
        .ignoresSafeArea(.keyboard)
        .environment(\.quiet, skin.palette.quiet)
        .onChange(of: phase) { _, phase in
            guard phase == .active else {
                if phase == .background { backgrounded = budget.today; budget.putUndoAway() }
                return budget.sendWidgets()
            }
            budget.refresh()
            // 从后台回来算一次打开。跨过了零点的，会先播新一天的那一段，播完再停到能花的那天。
            if let left = backgrounded {
                backgrounded = nil
                // 隔了夜再打开，不停在存放处、设置那些页上：自己退回今天，看着昨天剩下的存进去（12-25）。
                if left != budget.today, !editing { retreat(to: .today) }
                // 在后台时没播的新一天，现在播。
                beginNewDay()
                land()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
            budget.refresh()
        }
        // App 开着时点了晚上提醒上的「存下」：账本在外面改了，读回来，今天的板子就锁上。
        .onReceive(NotificationCenter.default.publisher(for: .savedFromReminder).receive(on: RunLoop.main)) { _ in
            budget.refresh()
        }
        // 点了通知本身，或者桌面上的小组件：去它说的那一页。
        .onReceive(NotificationCenter.default.publisher(for: .openedReminder).receive(on: RunLoop.main)) { _ in enter(.today) }
        .onOpenURL { if let door = Doorway($0) { enter(door) } }
        .onChange(of: budget.today) {
            recount()
            revealed = revealed.filter { $0 > budget.today }
            beginNewDay()
            leaveOldDay()
            land()
        }
        .onAppear {
            // 没开着的时候在提醒上点「存下」，系统在后台把 App 叫起来，画面也摆出来了，只是没人看着：真的打开时才算打开（12-25）。
            if phase == .background { backgrounded = budget.today }
            beginNewDay(fromHere: false)
            land()
        }
        // 在存放处、设置里，或者正挑皮肤时跨过了零点：回到今天再播。
        .onChange(of: screen == .today && !picking) { _, back in
            if back {
                beginNewDay()
                leaveOldDay()
            } else {
                budget.putUndoAway()
            }
        }
        .onChange(of: guideReady, initial: true) { _, ready in if ready { beginGuide() } }
        .onChange(of: shaking, initial: true) { _, now in
            if let now { tilt.begin(Skins.skin(now.skin), count: now.count) } else { tilt.end() }
        }
        .modifier(Feel(picking: picking, undone: undone, landed: landing?.down ?? false, lidOpen: lidOpen))
        .sensoryFeedback(.selection, trigger: tagged)
        .modifier(TagNaming(request: $naming))
        // 退到后台时系统可能把读好的照片清掉，回来再读一遍；都还在的话几乎不花时间。
        .task(id: [skin.id.rawValue, "\(scheme)", "\(phase == .background)"] + counts.map(String.init)) {
            if phase != .background { await warmUp() }
        }
        .task(id: picking) { if picking { await warmUpCards() } }
        .task(id: ceremony == nil && !budget.needsSetup) { await setUpPages() }
        .task(id: budget.today) { await debugMidnight() }
        .alert("problem.title", isPresented: $budget.saveFailed) {
            Button("problem.ok") {}
        } message: {
            Text("problem.message")
        }
    }

    /// 在后台把照片读好：先读正在用的皮肤，歇一下再读卡片上挨着它的几种，长按换皮肤时一排卡片才能马上出来。
    /// 远的等卡片打开了再读（`warmUpCards`）：皮肤多，全读好要多占几十 MB。
    private func warmUp() async {
        let mine = skin, choice = draftSkin ?? budget.ledger.skin, counts = counts, scheme = scheme
        // 自己动的（`wild`）不用板子上的照片，只有卡片上要，和旁边几种一起晚点读。
        await Task.detached(priority: .userInitiated) {
            Skins.load(mine, counts: counts, scheme: scheme, store: true, covers: true, board: mine.wild == nil)
        }.value
        try? await Task.sleep(for: .seconds(1))
        // 「每天随机」时连明天轮到的一起读，开着 App 过零点，换上的那一下不卡。
        let near = [choice.skin(on: budget.today + 1)] + SkinPicker.nearest(to: choice).prefix(4)
        for id in (mine.wild == nil ? [] : [mine.id]) + near.filter({ $0 != mine.id }) where !Task.isCancelled {
            await Task.detached(priority: .utility) { Skins.load(Skins.skin(id), counts: [counts[0]], scheme: scheme, store: false) }.value
        }
        // 没有容器的几种，头一次用要现编译着色器，各要一两秒。趁闲着一种接一种先编好，换过去就不用等。
        for kind in Wild.Kind.allCases where kind != mine.wild && !Task.isCancelled { await Task.detached(priority: .utility) { kind.prepare() }.value }
    }

    /// 卡片一打开，就在后台从近到远把每种皮肤的板子读好，再读它们的存放处。平时不读，省内存；
    /// 等滑到了、点了卡片再读的话，那一下会卡住。
    private func warmUpCards() async {
        let near = SkinPicker.nearest(to: draftSkin ?? budget.ledger.skin), count = counts[0], scheme = scheme
        for store in [false, true] {
            for id in near where !Task.isCancelled {
                await Task.detached(priority: .userInitiated) { Skins.load(Skins.skin(id), counts: [count], scheme: scheme, store: store) }.value
            }
        }
    }

    /// 调试：`-now` 用的是假时钟，跨过它的零点系统不会通知。到点自己读一次，好在模拟器里看开着 App 过零点。
    private func debugMidnight() async {
        #if DEBUG
        guard DebugLaunch.faked else { return }
        // 日子一换，这个任务就被换掉；醒早了就再等。
        while !Task.isCancelled {
            let left = budget.seconds(until: (budget.today + 1).start())
            try? await Task.sleep(for: .seconds(max(left, 0) + 0.05))
            if !Task.isCancelled { budget.refresh() }
        }
        #endif
    }

    /// 刚打开时先只画今天，歇一会儿再摆存放处，再歇一会儿摆设置：不耽误打开，也不和设置流程、零点结算的动画抢时间。
    /// 还没摆好就要用到的，`drag`、`move`、`turn` 会马上摆。
    private func setUpPages() async {
        guard ceremony == nil, !budget.needsSetup else { return }
        for ready in [$storeReady, $settingsReady] where !ready.wrappedValue {
            repeat { try? await Task.sleep(for: .milliseconds(700)) } while rise.moving && !Task.isCancelled
            if Task.isCancelled { return }
            ready.wrappedValue = true
        }
    }

    // MARK: 几天并排

    private func days(side: CGFloat, in size: CGSize) -> some View {
        let settingUp = budget.needsSetup, today = budget.today, guided = self.guided
        // 平时过去的日子不显示。新一天那一段播着的时候，昨天也摆出来：有剩的收进存放处，没剩的跟着淡掉。
        // 按日子认每一块：午夜时正看着的那块原地不动，变成昨天；右边露出的明天变成今天。
        let first = ceremony == nil ? 0 : -1, saving = (ceremony?.dropped ?? 0) > 0
        return ForEach((max(first, focus - 1 - leaping)...(focus + 2 + homing)).map { today + $0 }, id: \.self) { day in
            let ahead = day - today
            DayBoard(skin: skin, day: day, side: side, lane: Self.beside...max(size.width - Self.beside, Self.beside),
                     active: ahead == focus && ahead >= 0 && !saving, spendable: spendable(day), draft: draft, settling: settingUp,
                     closed: sealed(day), stow: stow(day, side: side, in: size), wild: wild,
                     holds: ahead == focus && !guided, longPressed: pickSkin) {
                afterSpending(on: ahead)
            } blocked: {
                refuse()
            }
            .equatable()
            .phaseAnimator([0, -7, 6, -3, 0], trigger: nudges[day, default: 0]) { view, x in
                view.offset(x: x)
            } animation: { _ in .spring(duration: 0.14, bounce: 0) }
            .overlay {
                if abs(ahead - focus) == 1, ahead >= 0, ceremony == nil, !guided, !settingUp {
                    Button { if !paging { look(towards: ahead) } } label: { Color.clear.contentShape(Rectangle()) }
                        .allowsHitTesting(shows(day, beside: focusDay))
                        .accessibilityLabel(ahead > focus ? "day.next" : "day.previous")
                        .accessibilityIdentifier(ahead > focus ? "next-day" : "previous-day")
                        // 镜头一动就拿掉，不跟着镜头淡出：淡出的大半秒里它还盖在这一天上，刚移过来就点一份，会被它接走。
                        .transition(.identity)
                }
            }
            // 设置和引导的时候只摆今天。
            .opacity(settingUp && draft == nil || (settingUp || guided) && ahead > 0 ? 0 : 1)
            // 引导最后一步看着剩下的存进去，不能再点。
            .allowsHitTesting(!settingUp && budget.lesson != .save)
            .modifier(Berth(ahead: ahead - focus, pan: pan, step: peek(side: side, width: size.width), page: step(side: side, width: size.width),
                            middle: CGPoint(x: size.width / 2, y: size.height * 0.385)))
            .offset(x: settingUp && draft == nil ? size.width : 0)
            // 水里、草地上正看着的那天整块屏幕都点得到，垫在旁边露出的荷叶底下。
            .zIndex(wild != nil && ahead == focus ? -1 : 0)
        }
    }

    /// 正看着 `day` 时，旁边那天在屏幕边上露出一截，点得到。水里只有荷叶盖着的那天露出来，别的时候点在边上是点今天的鱼。
    /// 草地上、天上、雪地上、海里什么都不露；今天的都花完了，字上写着「点右边，先用明天的」，那时点得到。
    private func shows(_ day: Day, beside focused: Day) -> Bool {
        switch skin.wild {
        case nil: true
        case .water: sealed(day)
        default: day > focused && budget.ledger.usable(on: focused) == 0
        }
    }

    /// 屏幕两边各留这么宽给露出来的旁边那天，比露出的 30 点宽一点，手指偏一点也算。只在镜头还没停稳时管用（`DayBoard.passing`）。
    private static let beside: CGFloat = 40

    /// 相邻两天中心的距离。相邻的一天缩小后只露出约 30 点的边。
    private func peek(side: CGFloat, width: CGFloat) -> CGFloat {
        width / 2 + side * 0.33 - 30
    }

    /// 左右拖时，拖满这么远正好换一天：就是相邻两天隔开的距离。水和草地是整屏整屏地挪的，拖满一屏换一天，鱼和羊才跟手。
    private func step(side: CGFloat, width: CGFloat) -> CGFloat {
        wild != nil ? width : peek(side: side, width: width)
    }

    /// 这会儿水里、草地上该有哪些动物：镜头附近几天的，和存下的。
    private var stock: Wild.Stock {
        let ledger = budget.ledger, today = budget.today
        guard !budget.needsSetup else {
            // 设置的时候只有今天，照正在试的分法；还没选到分几份就一只都没有，选到了再从外面来。
            return .init(pages: [.init(day: today, count: draft?.portions(on: today) ?? 0, gone: [])], stored: 0)
        }
        // 新一天那一段：昨天剩下的几只「抛」的时候往下进存放处，昨天以前存下的从左边进来，也往下去。
        let tossed = ceremony?.tossed == true
        var pages = ((ceremony == nil ? 0 : -1)...(max(focus, 0) + 2 + homing)).map { ahead in
            let day = today + ahead
            return Wild.Stock.Page(day: day, count: ledger.portions(on: day), gone: ledger.spentIndexes(on: day), closed: sealed(day),
                                   stowed: ledger.isClosedEarly(day) || ahead < 0 && tossed)
        }
        // 设置里「分成几份」那一页开着：正在试的几只也在那里走来走去（12-24 Feong）。
        let start = ledger.nextPlanStart(today: today)
        if editPart == .count, let plan = trying ?? ledger.plan(on: start) {
            pages.append(.init(day: Wild.trial, count: min(max(plan.portions(on: start), Plan.portionRange.lowerBound), Plan.portionRange.upperBound), gone: []))
        }
        return .init(pages: pages, stored: ceremony.map { tossed ? $0.after : max($0.after - $0.arriving, 0) } ?? stored,
                     passing: tossed && !reduceMotion ? ceremony?.strays ?? 0 : 0)
    }

    /// 顶上那一排按钮离安全区上沿多远：板子和顶上之间的正中。
    private func topRow(side: CGFloat, in size: CGSize) -> CGFloat { max(8, (size.height * 0.385 - side / 2) / 2 - 18) }

    /// 右上角的「提前存下」连同右边的空，从屏幕右沿起占多宽。英文的字长，比中文宽出三十来点，不让开的话会停在按钮底下，点它就成了点按钮。
    private static let corner = wide(String(localized: "close.early"), size: 16) + 66
    /// 「每天分成几份？」占多宽，两边多让一点。
    private static let asking = wide(String(localized: "setup.count.title"), size: 24) + 40

    /// `size` 大的圆体半粗字写这一行占多宽。
    private static func wide(_ text: String, size: CGFloat) -> CGFloat {
        let plain = UIFont.systemFont(ofSize: size, weight: .semibold), font = plain.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? plain
        return ceil(text.size(withAttributes: [.font: font]).width)
    }

    /// 整块屏幕上哪里是什么，给水里的鱼、草地上的羊看，从屏幕左上角量起。
    private func places(side: CGFloat, in size: CGSize, top: CGFloat, height: CGFloat) -> Wild.Layout {
        let middle = CGPoint(x: size.width / 2, y: top + size.height * 0.385), slot = storeSlot ?? StoreScreen.estimatedSlot(in: size)
        // 数字和底下两三行小字。
        let reading = middle.y + side / 2 + size.height * 0.115, settingUp = budget.needsSetup
        // 挑分成几份的时候下半截是按钮，它们只在上半截；字是顶上的标题，左上角是返回。第一次设置、从设置里进来改，两处一样。
        let asking = Wild.Layout.Page(words: CGRect(x: middle.x - Self.asking / 2, y: top + 48, width: Self.asking, height: 46), signs: [CGRect(x: 0, y: top, width: 60, height: 48)],
                                      roof: top + 4, floor: middle.y + side / 2)
        let words = settingUp ? asking.words : CGRect(x: middle.x - 125, y: reading - 56, width: 250, height: 134)
        // 按钮：数字右边的回退；顶上右边「提前存下」「能花的那天」，看着以后时左边多一个「‹ 今天」。
        let row = top + topRow(side: side, in: size)
        var signs = [CGRect(x: middle.x + 120, y: reading - 50, width: 48, height: 48), CGRect(x: size.width - Self.corner, y: row, width: Self.corner, height: 36)]
        let back = CGRect(x: 0, y: row, width: 100, height: 36)
        if focus > 0 { signs.append(back) }
        // 刚花完时底下那一排标签：花掉第一只起它们就让开，过一小会儿才摆出来（`tagBar`）。
        let tags = tagStrip(side: side, in: size).offsetBy(dx: 0, dy: top)
        // 这些字和按钮底下不开花。第一次设置时下半截全是。
        let plain = settingUp ? [CGRect(x: 0, y: middle.y + side / 2 - 10, width: size.width, height: height)] : Array(signs.prefix(2)) + [back, tags]
        if tagging != nil { signs.append(tags) }
        // 引导顶上的两行字（连同它上面到屏幕边）、底下的按钮。引导等着走、还没开始时就让开，字出来时底下已经空了。
        if budget.lesson != nil || budget.guideDue {
            signs += [CGRect(x: 0, y: 0, width: size.width, height: middle.y - side / 2 - Self.guideLift), CGRect(x: middle.x - 100, y: tags.midY - 26, width: 200, height: 52)]
        }
        if settingUp { signs = asking.signs }
        return .init(size: CGSize(width: size.width, height: height), leaf: middle, leafRadius: side * 0.47, words: words,
                     signs: signs, later: settingUp ? [] : [tags], plain: plain,
                     clear: CGRect(x: 0, y: top + slot.minY, width: size.width, height: slot.height),
                     roof: asking.roof, floor: settingUp ? asking.floor : height, trial: asking)
    }

    /// 能不能从这里开始左右拖。两边露出的几天和板子上下的空白都算，板子上只有按在还能花的一份上不算。
    private func canSlide(from start: CGPoint, size: CGSize, side: CGFloat) -> Bool {
        guard screen == .today, homing == 0, leaping == 0, !picking, ceremony == nil, recap == nil, !guided,
              !budget.needsSetup, !budget.unreadable else { return false }
        // 标签多得一排放不下时，在那一排上左右拖是滑标签。
        if tagsSlide, tagging != nil, tagStrip(side: side, in: size).insetBy(dx: 0, dy: -4).contains(start) { return false }
        return !touchesPortion(start, size: size, side: side)
    }

    /// 这一点按在正看着的板子上一份还能花的东西上（橘子的一瓣、一张钞票……）。按在这里拖是花钱；
    /// 板子上的空白、已经花掉的空位、两边露出的几天都不算，从那里左右拖就是翻页。判断和板子自己的一样。
    private func touchesPortion(_ point: CGPoint, size: CGSize, side: CGFloat) -> Bool {
        // 还轮不到、或者已经过了能花的时候的日子只能看，整块板子都能拿来翻页。水里的鱼、草地上的羊到处都是，点一下才花，从它身上拖开也是翻页。
        guard wild == nil, onBoard(point, size: size, side: side), spendable(focusDay) else { return false }
        let scale = Board.side / side
        let local = CGPoint(x: (point.x - (size.width - side) / 2) * scale, y: (point.y - (size.height * 0.385 - side / 2)) * scale)
        let ledger = budget.ledger, day = focusDay
        let count = (ledger.plan(on: day) ?? draft)?.portions(on: day) ?? 0
        guard case .spend? = Touch.target(at: local, on: skin, count: count, spent: ledger.spentIndexes(on: day)) else { return false }
        return true
    }

    /// 这一点在正看着的那块板子上。
    private func onBoard(_ point: CGPoint, size: CGSize, side: CGFloat) -> Bool {
        abs(point.x - size.width / 2) < side / 2 && abs(point.y - size.height * 0.385) < side / 2
    }

    /// 往这个方向能不能真的换一天：往后哪天都能去看，没轮到的盖着、不能花；往回最多回到今天。过去的日子锁定，不显示。
    private func canMove(forward: Bool) -> Bool {
        forward || focus > 0
    }

    private func spendable(_ day: Day) -> Bool {
        budget.ledger.openDay(today: budget.today) == day
    }

    /// 这一天现在盖着：还没轮到的日子；轮到了、镜头还没去过的以后的日子；新的一天刚开始、还没打开的今天。
    /// 花过的就是打开过的（比如在小组件上花的），不再盖着。
    private func sealed(_ day: Day) -> Bool {
        guard !budget.needsSetup else { return false }
        let today = budget.today, ledger = budget.ledger, fresh = ledger.spentIndexes(on: day).isEmpty
        if ceremony != nil, day == today, fresh { return true }
        if day > (ledger.openDay(today: today) ?? today) { return true }
        return day > today && fresh && !revealed.contains(day)
    }

    /// 镜头移到一个轮到了、还盖着的日子上：等镜头差不多到了再打开，一次只动一样。还没到就又走开了，就不打开。
    private func reveal(_ day: Day) {
        revealing?.cancel()
        guard sealed(day), day > budget.today, day <= (budget.ledger.openDay(today: budget.today) ?? budget.today) else { return }
        revealing = Task {
            try? await Task.sleep(for: .seconds(0.35))
            guard !Task.isCancelled, focusDay == day else { return }
            revealed.insert(day)
        }
    }

    /// 点两边露出的一天：镜头就去那一天，和左右拖一样一次一天。
    private func look(towards ahead: Int) {
        goHome?.cancel()
        withAnimation(Motion.camera) { focus = ahead }
    }

    /// 点“‹ 今天”：从看着的哪一天都快速滑回今天。
    private func backToToday() {
        guard !paging, focus > 0 else { return }
        slide(to: 0)
    }

    /// 镜头快速滑到今天往后第 `target` 天，中间的几天从眼前一块块滑过去，和手指拖一样的走法。
    /// 镜头先换成从目的地量（画面不动），再走过去。离得很远时只滑最后几天：没轮到的日子都盖着，
    /// 提前用光的日子都是空的，看起来一样，先悄悄挪近几天看不出来，也不用一下摆出几十块板子。减弱动态效果时直接换。
    private func slide(to target: Int) {
        goHome?.cancel()
        let gap = target - focus
        guard gap != 0 else { return }
        guard !reduceMotion else {
            focus = target
            return
        }
        let far = min(abs(gap), Self.homeRun)
        if gap < 0 { homing = far } else { leaping = far }
        focus = target
        pan.rebase(by: gap < 0 ? CGFloat(far) : -CGFloat(far))
        pan.go(to: 0)
    }

    /// 最近还能花的那天在今天往后第几天：今天还能花就是 0。今天花完了（或提前存下了）就是后面最近一个还有剩的日子。
    /// 没设置好、往后一年都用光了是 nil。
    private var openAhead: Int? {
        budget.ledger.openDay(today: budget.today).map { $0 - budget.today }
    }

    /// 打开 App（刚启动、从后台回来、过了零点、新一天那一段播完）时：镜头直接停在最近还能花的那天。
    /// 今天还能花就是今天（12-25：原来停在离开时翻到的那天，盖着，花不了）；今天已经不能花了，就是后面那天，
    /// 不用一天天滑过去，要看今天点左上角的“‹ 今天”。
    /// 正在存放处、设置里、挑皮肤、播新一天的那一段、手指拖着时不动：回到今天的画面不算打开。
    private func land() {
        // 新一天那一段还没开始播的也不动：那一段从昨天出发，播完自己会停过去。
        guard screen == .today, !picking, ceremony == nil, budget.unsettled == nil, !guided, !budget.needsSetup, !pan.held, !paging,
              let target = openAhead, focus != target else { return }
        goHome?.cancel()
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet) { focus = target }
    }

    /// 从外面点进来的：桌面小组件、晚上提醒的通知。去今天的，不管上次停在哪一页，都退回最近还能花的那天；
    /// 点月视图上的日历去存放处，曲线停在今天。新一天那一段、引导还没看完的，先看完。
    private func enter(_ door: Doorway) {
        budget.refresh()
        backgrounded = nil
        guard !budget.needsSetup, !budget.unreadable, !guided, !editing, ceremony == nil else { return }
        // 新一天那一段还没播：镜头归它管。人在今天这一页的话先看它，不接着去存放处。
        let pending = budget.unsettled != nil
        if screen == .today, !picking { land() } else if !pending { refocus() }
        retreat(to: door == .today || pending && screen == .today ? .today : .store)
    }

    /// 点右上角的“能花的那天”：从看着的哪一天都快速滑到最近还能花的那天。
    private func toOpenDay() {
        guard !paging, let target = openAhead, target > 0, focus != target else { return }
        slide(to: target)
    }

    /// 点“‹ 今天”时最多滑过几天。
    private static let homeRun = 6

    /// 打开换样子。正看着哪天就停在哪天，回来还是那天，和进出存放处一样（12-25：原来先换回今天，
    /// 从设置里换个样子出来，又得再找能花的那天）。
    private func pickSkin() {
        goHome?.cancel()
        picking = true
        stage.go(to: 1)
    }

    /// 离开换样子，回到打开它的那一页：点返回、往右拖松手都走这里，从镜头现在的位置出发。走完了 `picking` 才变假。
    private func unpick() {
        stageIgnored = false
        stage.go(to: 0)
    }

    /// 在换样子页往右拖返回，和设置页、改钱数那一页一样：先横着往右走才算，页面跟着手指走，打开它的那一页从后面跟出来。
    /// 卡片那一排里左右滑是挑卡片，从那里开始的不算。
    private func pickBack(_ value: DragGesture.Value, from strip: CGRect, width: CGFloat) {
        guard picking, stage.end == 1, !stageIgnored else { return }
        let dx = value.translation.width
        if !stage.held {
            guard !strip.contains(value.startLocation), dx > abs(value.translation.height) else { return stageIgnored = true }
        }
        stage.drag(-dx, of: width, at: value.time)
    }

    private func endPickBack(_ value: DragGesture.Value) {
        stageIgnored = false
        guard stage.held else { return }
        if stage.release(from: 1, at: value.time) == 0 { unpick() } else { stage.go(to: 1) }
    }

    /// 镜头离开了今天。
    private var away: Bool { screen != .today }

    /// 能不能从这里开始上下拖。今天的板子上是花钱的地方，不算。
    private func canPull(from start: CGPoint, size: CGSize, side: CGFloat) -> Bool {
        guard !picking, ceremony == nil, recap == nil, !budget.needsSetup, !budget.unreadable else { return false }
        switch screen {
        case .today:
            let center = size.height * 0.385
            if wild != nil { return true }
            return start.y < center - side / 2 || start.y > center + side / 2
        case .store:
            return true
        case .settings, .history, .editMoney, .editCount, .currency, .tags:
            return false
        }
    }

    private func drag(_ value: DragGesture.Value, size: CGSize, side: CGFloat, travel: CGFloat) {
        guard !confined else { return }
        let start = value.startLocation, dx = value.translation.width, dy = value.translation.height
        if !paging && abs(dx) > 8 { paging = true }
        // 一次拖动只走一个方向：先竖着走就是上下，先横着走就是左右看几天。
        if rise.held || !pan.held && abs(dy) > abs(dx) && canPull(from: start, size: size, side: side) {
            if !rise.held {
                goHome?.cancel()
                storeReady = true
            }
            rise.drag(-dy, of: travel, at: value.time)
        } else if pan.held || abs(dx) > abs(dy) && canSlide(from: start, size: size, side: side) {
            pan.drag(-dx, of: step(side: side, width: size.width), ahead: canMove(forward: true) ? 1 : 0.25,
                     back: canMove(forward: false) ? 1 : 0.25, at: value.time)
        }
    }

    private func endDrag(_ value: DragGesture.Value, size: CGSize, side: CGFloat) {
        if paging {
            // 等按钮那边的松手也过去了，再让两边的几天能点。
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(350))
                paging = false
            }
        }
        if rise.held {
            return move(to: rise.release(from: screen == .today ? 0 : 1, at: value.time) == 0 ? .today : .store)
        }
        guard pan.held else { return }
        let (way, flung) = pan.release(at: value.time), step = step(side: side, width: size.width)
        // 从板子上开始的，至少要拖开 24 点：按在空位上短于这个，板子会当作点空位放回一份，两件事不能一起发生。
        let brief = wild == nil && onBoard(value.startLocation, size: size, side: side) && abs(value.translation.width) < 24
        guard !brief, abs(way + flung) * step > size.width * 0.25 || abs(way) * step > size.width * 0.4 else { return pan.go(to: 0) }
        // 拖只走一天，往后哪天都能去，往回最多到今天。
        let turn = way + flung > 0 ? 1 : -1
        if canMove(forward: turn > 0) {
            goHome?.cancel()
            withAnimation(Motion.camera) {
                focus += turn
                pan.rebase(by: -CGFloat(turn))
            }
        }
        pan.go(to: 0)
    }

    /// 在今天和存放处之间走一段：松手、被打断、点按钮都走这里，都从镜头现在的位置出发。
    /// 看着哪天进的存放处，回来还是那天，不换回今天（12-21 Feong：提前用了几天，回来又得再找能花的那天）。
    private func move(to next: Screen) {
        goHome?.cancel()
        storeReady = true
        screen = next
        rise.go(to: next == .store ? 1 : 0)
    }

    private func go(_ next: Screen) {
        if (screen == .today && next == .store) || (screen == .store && next == .today) {
            return move(to: next)
        }
        if (screen == .store && next == .settings) || ((screen == .settings || screen == .history) && next == .store) {
            return turn(to: next)
        }
        if screen == .settings && (next == .editMoney || next == .editCount || next == .currency || next == .tags) { return dive(to: next) }
        if diving && next == .settings { return surface() }
        goHome?.cancel()
        withAnimation(Motion.camera) { screen = next }
    }

    // MARK: 存放处和右边那一页（设置、消费历史）之间

    /// 在存放处和右边那一页之间走一段：点齿轮、点返回、往右拖松手、被打断都走这里，都从镜头现在的位置出发。
    private func turn(to next: Screen) {
        goHome?.cancel()
        // 引导最后一步去存放处看了一眼，又从那里进设置、消费历史：那里都是真的账，引导就到这里。
        if next != .store { finishGuide() }
        if next == .settings {
            settingsReady = true
            browsing = false
        }
        let leaving = screen == .history && next == .store
        screen = next
        side.go(to: next == .store ? 0 : 1)
        if leaving { dropRefund() }
    }

    /// 打开消费历史：点存放处右上角那个进来从最近的看起，点曲线上面某天的明细进来直接停在那天。
    private func browse(from day: Day?) {
        guard screen == .store else { return }
        // 正在引导的最后一步：先换回真的账，下面记的才是罐子里真有的。
        finishGuide()
        editID += 1
        browseFrom = day
        browsing = true
        storedBefore = stored
        turn(to: .history)
    }

    /// 在消费历史里退了款（或者又撤销了）：能花的那天变了的话，今天那一页的镜头先挪过去，回到今天时正看着它。那一页在画面外，直接换。
    private func refocus() {
        let open = max(openAhead ?? 0, 0)
        guard focus != open else { return }
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet) { focus = open }
    }

    /// 在消费历史里退了款、这个月多存下几份的，回到存放处，盖子掀开，看着它们落进罐子里。水里、草地上没有罐子，它们自己进来。
    private func dropRefund() {
        let count = stored - storedBefore
        guard count > 0, !reduceMotion, wild == nil else { return }
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet) {
            landing = Arrival(count: count, down: false, falls: true)
            lidLow = true
        }
        closingRun?.cancel()
        closingRun = Task {
            // 等这一页滑到了再掀。中途又走开了，也得让它们落下去，不然罐子里少几份。
            try? await Task.sleep(for: .seconds(0.45))
            if !Task.isCancelled { withAnimation(Motion.close) { lidOpen = true } }
            try? await Task.sleep(for: .seconds(0.3))
            landing?.down = true
            guard !Task.isCancelled else { return }
            try? await Task.sleep(for: .seconds(max(Arrival.duration(count) - 0.25, 0)))
            if !Task.isCancelled { withAnimation(Motion.close) { lidOpen = false } }
        }
    }

    /// 设置页、消费历史往右拖返回，像系统里的返回手势：先横着往右走才算，那一页跟着手指往右走，存放处从左边跟出来；
    /// 松手看拖了多远、甩得多快决定回存放处还是留下。先往别的方向走的这一次就不管了，按钮照常能点。
    private func swipeBack(_ value: DragGesture.Value, width: CGFloat) {
        guard screen == .settings || screen == .history, !picking, !swipeIgnored else { return }
        let dx = value.translation.width
        if !side.held {
            guard dx > abs(value.translation.height) else { return swipeIgnored = true }
            goHome?.cancel()
        }
        side.drag(-dx, of: width, at: value.time)
    }

    private func endSwipe(_ value: DragGesture.Value) {
        swipeIgnored = false
        if side.held { turn(to: side.release(from: 1, at: value.time) == 0 ? .store : screen) }
    }

    // MARK: 设置和点进去的那一页之间

    /// 镜头在设置里点进去的那一页：改钱数、改份数、选货币或标签。
    private var diving: Bool { screen == .editMoney || screen == .editCount || screen == .currency || screen == .tags }

    /// 从设置点进改钱数、改份数、选货币或标签：设置往左走开，那一页从右边进来。每次都是新的一页。
    private func dive(to next: Screen) {
        goHome?.cancel()
        editID += 1
        editPart = next == .editMoney ? .money : next == .editCount ? .count : nil
        trying = nil
        choosingCurrency = next == .currency
        editingTags = next == .tags
        screen = next
        deep.go(to: 1)
    }

    /// 回到设置：点返回、存好、往右拖松手都走这里，从镜头现在的位置出发。键盘先收起来，不跟着页面一起滑走。
    private func surface() {
        goHome?.cancel()
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        screen = .settings
        deep.go(to: 0)
    }

    /// 在点进去的那一页往右拖返回，和设置页的一样：先横着往右走才算，页面跟着手指走，设置从左边跟出来；
    /// 松手看拖了多远、甩得多快决定回设置还是留下。不管走到第几步，都是回设置。
    private func diveBack(_ value: DragGesture.Value, width: CGFloat) {
        guard diving, !diveIgnored else { return }
        let dx = value.translation.width
        if !deep.held {
            guard dx > abs(value.translation.height) else { return diveIgnored = true }
            goHome?.cancel()
        }
        deep.drag(-dx, of: width, at: value.time)
    }

    private func endDive(_ value: DragGesture.Value) {
        diveIgnored = false
        guard deep.held else { return }
        if deep.release(from: 1, at: value.time) == 0 { surface() } else { deep.go(to: 1) }
    }

    // MARK: 新的一天

    /// 新一天第一次打开时的那一段：镜头从昨天开始，昨天剩下的几份一份接一份抛进存放处，盖子盖上，镜头回到今天，
    /// 今天的这一份打开（橘子切开、皮夹打开……）。隔了几天才打开的，昨天以前存下的从屏幕左边飞进来，合起来只播一次。
    /// 3 秒以内播完，点一下就跳过。什么都没存下的，今天的直接打开。
    /// 跨过了 1 号（12-19）：每个月一个罐子。上个月的罐子装好最后几份、盖好，往左边走开，这个月的空罐子从右边进来，
    /// 份数下面那行写上个月一共存下多少；上个月的罐子以后摆在存放处的架子上（`Shelf`）。
    /// 昨天已经是这个月的（隔了几天、1 号没打开），先换罐子，这个月的几份再落进新罐子；上个月的几份跟着旧罐子走了，不再抛。
    ///
    /// 12-21 Feong：按昨天（旧的那天）有没有剩分开播。有剩的，不管镜头停在哪（比如正看着以后的某天），先滑回旧的那天，
    /// 看着剩下的存进去，再滑到新的一天，旧的那天淡掉。没剩的，镜头不先回去，旧的那天直接淡掉，新的一天打开。
    /// 之后照打开 App 的规矩：新的一天已经提前用光了，接着滑到最近还能花的那天。
    private struct Ceremony {
        /// 这次收进去几份，合并了几天，收完以后存放处里（这一期）有几份，这几天存下的钱。
        var dropped: Int
        var days: Int
        var after: Int
        var amount: String
        /// 其中昨天板子上还剩的几份。
        var left: Int
        /// 已经往存放处抛了。
        var tossed = false
        /// 落进罐子里的几份。平时就是 `dropped`；先换罐子时只有这个月的几份。
        var arriving: Int
        /// 跨过了 1 号，要换罐子。
        var rollover: Rollover?
        /// 镜头还在路上（从别的日子滑回旧的那天，或者正从存放处下来），到了再开始。
        var approach = false

        var caption: Text {
            days == 1 ? Text("settle.yesterday \(dropped)") : Text("settle.days \(days) \(dropped)")
        }

        /// 从左边飞进来的：昨天以前存下的，最多画这么多。
        var strays: Int { min(max(arriving - left, 0), 12) }
    }

    /// 换月要换的罐子：上个月的。
    private struct Rollover {
        /// 上个月的 1 号。
        var month: Day
        /// 上个月一共存下多少钱，和收完以后罐子里有几份。
        var amount: String
        var old: Int
        /// 昨天还是上个月的：这次的几份落进上个月的罐子，落完、盖好再换。不然先换罐子。
        var intoOld: Bool
        /// 已经开始换了：份数下面那行写上个月一共存下多少。
        var swapped = false

        /// 「12月一共存下 ¥1,244.23」
        var caption: Text {
            Text("settle.month \(Text(month.utcDate, format: Date.FormatStyle(timeZone: .gmt).month())) \(amount)")
        }
    }

    /// 新一天第一次看到今天的画面时开始。在存放处、设置里，或者正挑皮肤时先不播，回到今天再播；在后台没人看着，也先不播。
    /// `fromHere`：镜头从现在看着的那天滑回旧的那天。刚启动时画面还没出来，直接从旧的那天开始。
    private func beginNewDay(fromHere: Bool = true) {
        recount()
        guard phase != .background, ceremony == nil, screen == .today, !picking, let pending = budget.unsettled else { return }
        let ledger = budget.ledger, today = budget.today, plan = ledger.plan(on: today)
        // 什么都没存下，今天也已经在小组件上花过（不用打开）：没什么可播的，直接记下。
        guard pending.portions > 0 || ledger.spentIndexes(on: today).isEmpty else { return budget.settle() }
        let start = plan?.period(containing: today).start
        goHome?.cancel()
        // 提前存下的那几天存的时候已经看着落进去了，这次不再抛、不再算进“存下几份”，罐子里本来就有。
        let early = ledger.closedEarlySaving(since: pending.since, before: today)
        let currency = plan?.currency ?? "CNY"
        // 跨过了 1 号：上个月的罐子要换下来。
        var rollover: Rollover?, arriving = pending.portions
        if let start, pending.since < start, let last = ledger.plan(on: start - 1) {
            let month = last.period(containing: start - 1).start, old = ledger.saved(since: month, before: start)
            rollover = Rollover(month: month, amount: old.amount.money(currency), old: old.portions, intoOld: today - 1 < start)
            // 昨天已经是这个月的：只有这个月的几份落进新罐子。
            if today - 1 >= start {
                arriving = ledger.saved(since: start, before: today).portions - ledger.closedEarlySaving(since: start, before: today).portions
            }
        }
        // 有存下的，镜头要在旧的那天（昨天）。已经在那里（零点时正看着今天）就不用动；手指正拖着时直接换过去；
        // 正从存放处下来、板子还在屏幕外面的也直接换，不一边下来一边横着滑（12-25）。
        let drops = pending.portions > 0 && !reduceMotion
        let slides = drops && fromHere && focus != -1 && !pan.held && rise.at < 0.6
        var next = Ceremony(dropped: pending.portions, days: today - pending.since,
                            after: ledger.saved(since: start, before: today).portions,
                            amount: (ledger.saved(since: pending.since, before: today).amount - early.amount).money(currency),
                            left: ledger.isClosedEarly(today - 1) ? 0 : min(ledger.left(on: today - 1), pending.portions),
                            arriving: arriving, rollover: rollover)
        next.approach = slides || drops && rise.at > 0.05
        // 不带动画：罐子里要落进去的几份先藏起来，上一次落进去的不会再飞回罐口。
        // 有存下的、刚启动（或减弱动态效果），镜头直接从昨天开始；没存下的，镜头留在原处。
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet) {
            ceremony = next
            swap = 0
            if next.dropped > 0, !slides { focus = -1 }
            if next.arriving > 0 { landing = Arrival(count: next.arriving, down: false, falls: !reduceMotion) }
        }
        // 镜头正看着别的日子：先滑回旧的那天，和点“‹ 今天”一样一块块滑过去，滑到了才开始抛（`Self.approachTime`）。
        if slides { slide(to: -1) }
        ceremonyRun?.cancel()
        ceremonyRun = Task { await playNewDay() }
    }

    /// 板子按日子认：跨过零点时镜头还看着原来那天，零点时看着今天的，现在看着的就是昨天（12-21 Feong）。
    /// 新一天那一段从这里出发，最远只留到昨天，再早的日子不摆。
    /// 换日子和回到今天可能是同一下的事（隔夜再打开），哪个先来都从这里数起。
    private func recount() {
        let today = budget.today
        if let old = counted, old != today, ceremony == nil { focus = max(old + focus - today, -1) }
        if counted != today { counted = today }
    }

    private func playNewDay() async {
        #if DEBUG
        guard await wait(DebugLaunch.hold) else { return }
        #endif
        // 水、草地还没画出来（刚打开，着色器正在编译）：等一等，不然看见的时候昨天的几只已经走了。
        if let wild, !wild.ready {
            for _ in 0..<40 where !wild.ready { guard await wait(0.05) else { return } }
            guard await wait(0.3) else { return }
        }
        guard let start = ceremony else { return }
        let rollover = start.rollover
        guard start.dropped > 0 else {
            // 什么都没存下：停一下，让人看见今天还盖着，再打开。换了月的，先换罐子，让人看清上个月一共存下多少。
            if rollover != nil {
                guard await wait(0.2) else { return }
                swapJars()
                guard await wait(1.2) else { return }
            } else {
                guard await wait(0.35) else { return }
            }
            return finishNewDay()
        }
        if reduceMotion {
            // 减弱动态效果：不抛、不落、不开盖子。昨天的几份原地淡掉，罐子里的淡入，换月时旧罐子淡掉、新罐子淡入，镜头直接换到今天。
            withAnimation(.easeOut(duration: 0.3)) {
                ceremony?.tossed = true
                landing?.down = true
                if rollover != nil {
                    ceremony?.rollover?.swapped = true
                    swap = 1
                }
            }
            guard await wait(rollover == nil ? 0.9 : 1.6) else { return }
            return finishNewDay()
        }
        // 盖子掀开一点就开始抛。第一份快到罐口时，罐子里接着往下落，一份份接上。
        // 最后一份进了罐口（水里、草地上是最后一只走了），镜头回今天；罐子里落得差不多了盖上盖子；镜头快到了，今天的打开。
        // 换月：昨天还是上个月的，落完、盖好再换罐子，换完再回今天；昨天已经是这个月的，先换罐子（`lead`），再往新罐子里抛。
        // 镜头还在路上的，到了再开始。
        let ready = start.approach ? Self.approachTime : 0
        let lead = ready + (rollover.map { $0.intoOld ? 0 : Motion.swapTime } ?? 0)
        let toss = lead + 0.25, fall = toss + Stow.flight * 0.85
        let thrown = toss + Stow.duration(max(start.left, start.strays)) + (wild?.trek ?? 0), fallen = fall + Arrival.duration(start.arriving)
        let shut = max(thrown + 0.05, fallen - 0.25)
        let swapAt = rollover.map { $0.intoOld ? shut + 0.1 : ready }
        let pan = swapAt.map { rollover?.intoOld == true ? $0 + 0.5 : thrown + 0.1 } ?? thrown + 0.1
        let open = max(pan + 0.35, shut)
        var steps: [(at: Double, run: () -> Void)] = [
            (lead, { withAnimation(Motion.close) { (lidLow, lidOpen) = (false, true) } }),
            (toss, { ceremony?.tossed = true }),
            (fall, { landing?.down = true }),
            (shut, { withAnimation(Motion.close) { lidOpen = false } }),
            (pan, { withAnimation(Motion.camera) { focus = 0 } }),
        ]
        if let swapAt { steps.append((swapAt, swapJars)) }
        var now = 0.0
        for step in steps.sorted(by: { $0.at < $1.at }) {
            guard await wait(step.at - now) else { return }
            now = step.at
            step.run()
        }
        guard await wait(open - now) else { return }
        finishNewDay()
    }

    /// 跨过零点后镜头还在旧的那天，却没有要播的（还在存放处、设置里，或者新的一天已经在小组件上花过）：
    /// 不播的时候昨天不摆出来，镜头不能停在那里，直接换到今天。
    private func leaveOldDay() {
        guard ceremony == nil, focus < 0 else { return }
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet) { focus = 0 }
    }

    /// 镜头从别的日子滑回旧的那天、从存放处下来，要等多久再开始抛：0.5 秒差不多都停稳了。
    private static let approachTime = 0.5

    /// 等一会儿。被跳过了就返回 false。
    private func wait(_ seconds: Double) async -> Bool {
        if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) }
        return !Task.isCancelled && ceremony != nil
    }

    /// 换罐子：上个月的往左边走开，这个月的从右边进来；份数下面那行写上个月一共存下多少。
    private func swapJars() {
        withAnimation(.easeOut(duration: 0.3)) { ceremony?.rollover?.swapped = true }
        withAnimation(Motion.swap) { swap = 1 }
    }

    /// 播完了，或者被点掉：盖子盖上，镜头回到今天，今天的打开，昨天的淡掉，记下播过了。换月的，罐子换好。
    private func finishNewDay() {
        guard ceremony != nil else { return }
        ceremonyRun?.cancel()
        if var rollover = ceremony?.rollover {
            if swap < 1 { withAnimation(reduceMotion ? .easeOut(duration: 0.3) : Motion.swap) { swap = 1 } }
            rollover.swapped = true
            // 上个月的回顾卡片马上要出来，上面也写着存下多少，份数下面那行就不再写一遍。
            if budget.recap == nil { lastMonth = rollover }
        }
        if lidOpen { withAnimation(Motion.close) { lidOpen = false } }
        if landing?.down == false { withAnimation(.easeOut(duration: 0.3)) { landing?.down = true } }
        // 镜头回到新的一天，旧的那天淡掉。新的一天已经不能花了（以前就提前用光了）：不停在今天，接着滑到最近还能花的那天。
        // 镜头正看着以后的哪天（没剩、不先回旧的那天时），也照打开 App 的规矩滑过去。
        let open = max(openAhead ?? 0, 0)
        withAnimation(.easeOut(duration: 0.3)) { ceremony = nil }
        if focus != open { slide(to: open) }
        budget.settle()
    }

    /// 一天剩下的几份往存放处抛。昨天的在新一天开始时抛；今天的在点了“提前存下”时抛，取回来时原路飞回板子上。
    /// 提前存下过的日子一直是抛走了的样子，新一天开始时不会再出现一遍。别的日子不抛。
    private func stow(_ day: Day, side: CGFloat, in size: CGSize) -> Stow? {
        let today = budget.today, early = budget.ledger.isClosedEarly(day)
        if day < today {
            // 没剩的那天也摆着（跟着淡掉），提前存下了就是抛走了的样子。
            guard let ceremony else { return nil }
            return stow(gone: ceremony.tossed || early, side: side, in: size)
        }
        return day == today && !budget.needsSetup ? stow(gone: early, side: side, in: size) : nil
    }

    /// 往哪里抛：存放处的入口（罐子只露出一截时），换成那块板子自己的坐标。抛的时候它在正中间。
    private func stow(gone: Bool, side: CGFloat, in size: CGSize) -> Stow {
        let entry = StoreView.entry(for: skin)
        let mouth = jarPoint(entry.point, in: size), scale = side / Board.side
        let corner = CGPoint(x: (size.width - side) / 2, y: size.height * 0.385 - side / 2)
        return Stow(target: CGPoint(x: (mouth.x - corner.x) / scale, y: (mouth.y - corner.y) / scale),
                    size: entry.size * Haul.peek / scale, gone: gone, still: reduceMotion)
    }

    // MARK: 提前存下

    /// 点“提前存下”：今天不再花了，剩下的几份马上算存下，一份接一份抛进底下露出的存放处，和零点结算一样，
    /// 盖子掀开、接住、盖上。账马上就改；抛和落是板子、罐子自己的动画。回退按钮能原路取回来。
    private func closeEarly() {
        guard !paging, focus == 0, ceremony == nil, screen == .today, !picking, budget.canCloseEarly else { return }
        goHome?.cancel()
        let count = budget.ledger.left(on: budget.today)
        // 罐子里要落进去的几份先藏起来，不带动画；账一改，板子上剩下的就开始往罐口抛。
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet) { landing = Arrival(count: count, down: false, falls: !reduceMotion) }
        // 没存成（写文件失败）：藏起来的那几份放回来，罐子照旧。
        guard budget.closeEarly() > 0 else { return withTransaction(quiet) { landing?.down = true } }
        closingRun?.cancel()
        closingRun = Task { await playClosing(count) }
    }

    /// 存放处接住提前存下的几份：时间和零点结算的一样，只是不用等盖子掀开就抛，也不用换镜头。
    private func playClosing(_ count: Int) async {
        func wait(_ seconds: Double) async -> Bool {
            if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) }
            return !Task.isCancelled
        }
        if reduceMotion {
            withAnimation(.easeOut(duration: 0.3)) { landing?.down = true }
            return
        }
        withAnimation(Motion.close) { (lidLow, lidOpen) = (false, true) }
        let fall = Stow.flight * 0.85, thrown = Stow.duration(count), fallen = fall + Arrival.duration(count)
        guard await wait(fall) else { return }
        landing?.down = true
        guard await wait(max(thrown + 0.05, fallen - 0.25) - fall) else { return }
        withAnimation(Motion.close) { lidOpen = false }
    }

    /// 右上角的“提前存下”：只在看着今天、今天还有剩、还没存过时出现，什么时候都摆，第一次设置的那天也摆。
    /// 12-19 试过只在傍晚 6 点以后、设置当天不摆，又改回来：点错了用回退按钮就能取回，不用限制。
    /// 用点按手势而不用 Button，理由同回退按钮。
    private var closeButton: some View {
        let shown = focus == 0 && ceremony == nil && !picking && !guided && budget.canCloseEarly
        let ink = skin.palette.ink(scheme)
        return ZStack {
            if shown {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.down.to.line")
                        .font(.system(size: 14, weight: .semibold))
                    Text("close.early")
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(ink.opacity(0.7))
                .padding(.leading, 12)
                .padding(.trailing, 14)
                .frame(height: 36)
                .background { Capsule().fill(skin.palette.plate(scheme)) }
                .contentShape(Capsule())
                .onTapGesture(perform: closeEarly)
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { closeEarly() }
                .accessibilityLabel("close.early.label")
                .accessibilityHint("close.early.hint")
                .accessibilityIdentifier("close-early")
                .transition(.opacity.combined(with: .move(edge: .trailing)))
            }
        }
        .animation(Motion.camera, value: shown)
    }

    /// 右上角的“能花的那天”：今天已经不能花了、镜头又不在最近还能花的那天时出现，点一下快速滑过去。
    /// 能花的那天在右边时箭头朝右，翻过头了在左边时箭头朝左。用点按手势而不用 Button，理由同回退按钮。
    private var openDayButton: some View {
        let open = openAhead ?? 0
        let shown = open > 0 && focus != open && ceremony == nil && !picking && !guided && !budget.needsSetup
        let ahead = open > focus
        let ink = skin.palette.ink(scheme)
        return ZStack {
            if shown {
                HStack(spacing: 3) {
                    if !ahead {
                        Image(systemName: "chevron.backward")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    Text("open.day")
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                    if ahead {
                        Image(systemName: "chevron.forward")
                            .font(.system(size: 15, weight: .semibold))
                    }
                }
                .foregroundStyle(ink.opacity(0.7))
                .padding(.leading, ahead ? 14 : 10)
                .padding(.trailing, ahead ? 10 : 14)
                .frame(height: 36)
                .background { Capsule().fill(skin.palette.plate(scheme)) }
                .contentShape(Capsule())
                .onTapGesture(perform: toOpenDay)
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { toOpenDay() }
                .accessibilityLabel("open.day.label")
                .accessibilityIdentifier("open-day")
                .transition(.opacity.combined(with: .move(edge: .trailing)))
            }
        }
        .animation(Motion.camera, value: shown)
    }

    /// 存放处画布上的一点，镜头停在今天、罐子只在底下露出一截时，在屏幕上的哪里。
    private func jarPoint(_ point: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: size.width / 2 + (point.x - StoreView.size.width / 2) * Haul.peek,
                y: size.height + Haul.drop + (point.y - StoreView.size.height / 2) * Haul.peek)
    }

    /// 隔了几天才打开：昨天以前存下的从屏幕左边飞进存放处。减弱动态效果时不飞，罐子里照样淡入。
    private func strays(_ ceremony: Ceremony, in size: CGSize) -> some View {
        let count = reduceMotion || wild != nil ? 0 : ceremony.strays
        let entry = StoreView.entry(for: skin)
        let mouth = jarPoint(entry.point, in: size), token = entry.size * Haul.peek
        return ZStack {
            ForEach(0..<count, id: \.self) { index in
                let from = CGPoint(x: -token, y: size.height * (0.22 + 0.05 * CGFloat(index % 6)))
                let to = CGPoint(x: mouth.x + CGFloat(index % 3 - 1) * token * 0.3, y: mouth.y)
                TokenView(skin: skin, size: token, variant: index)
                    .position(from)
                    .tossed(ceremony.tossed, from: from, to: to, scale: 1, spin: index % 2 == 0 ? 40 : -40, still: false,
                            delay: Stow.gap(count) * Double(index))
            }
        }
        .colorMultiply(skin.palette.light(scheme))
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// 播的时候盖在最上面：点哪里都是跳过。旁白读出这几天存下多少。
    private func catcher(_ ceremony: Ceremony) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .ignoresSafeArea()
            .onTapGesture(perform: finishNewDay)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(ceremony.caption)
            .accessibilityValue(ceremony.rollover.map { Text(verbatim: ceremony.amount + ", ") + $0.caption } ?? Text(verbatim: ceremony.amount))
            .accessibilityHint("settle.skip")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, finishNewDay)
            .accessibilityIdentifier("settlement")
    }

    /// 点了一天里的一份，可这一天现在不能花（还没轮到）：它轻轻晃一下，镜头不动。
    /// 份数下面那行写一会儿「先花完前面的，才轮到这天」（12-25）：只晃一下，头一次碰到的人看不出为什么点不动。
    private func refuse() {
        let day = focusDay
        nudges[day, default: 0] += 1
        refusing?.cancel()
        withAnimation(Motion.portion) { refused = day }
        AccessibilityNotification.Announcement(String(localized: "hint.wait")).post()
        refusing = Task {
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled { withAnimation(Motion.portion) { refused = nil } }
        }
    }

    /// 花了一份。用的是后面的日子时，镜头就停在那天，不再自己回今天（12-21 Feong：要接着花，回了今天还得再找回来）。
    /// 要看今天点左上角的“‹ 今天”。
    private func afterSpending(on ahead: Int) {
        goHome?.cancel()
    }

    /// 看着今天回退了后面日子的一份：停一会儿让人看清它回来了，再回到今天。
    private func returnLater(from ahead: Int) {
        goHome?.cancel()
        (goHome, heading) = (nil, nil)
        guard ahead > 0 else { return }
        goHome = Task {
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            goHome = nil
            // 隔着几天就和“‹ 今天”一样快速滑回去，不然几块板子一下子跳过去。
            if focus > 1, !paging, !pan.held { return slide(to: 0) }
            withAnimation(Motion.camera) { focus = 0 }
        }
    }

    /// 回退一份：最近花掉的那份回到原处。它在以后的某天时，镜头先过去，看着它回来。
    /// 看着今天点的，停一会儿再回今天；本来就看着以后的日子点的，就停在它回来的那天（12-25）：今天早花完了，
    /// 接着要花的就是那天的，回了今天又得再找回来，和花掉一份以后不自己回今天（12-21 Feong）是一个道理。
    /// 最近一步是提前存下的话，退的是它：存进去的几份从罐口原路飞回今天的板子上，今天又能花了。
    private func undo() {
        guard !paging, undoShown, let step = budget.lastStep else { return }
        guard case .spend(let last) = step else {
            closingRun?.cancel()
            // 一份都还没落进罐子就退回来了：再藏着的就是罐子里原来的几份，马上露出来。
            if landing?.down == false { landing = nil }
            if lidOpen { withAnimation(Motion.close) { lidOpen = false } }
            if focus != 0 { withAnimation(Motion.camera) { focus = 0 } }
            withAnimation(Motion.portion) { budget.undo() }
            undone += 1
            return
        }
        let ahead = last.day - budget.today, far = ahead != focus
        // 看着今天连点几下：第一下镜头就过去了，后面几下还算看着今天点的（正等着回去）。
        let fromToday = focus == 0 || goHome?.isCancelled == false
        if far { withAnimation(Motion.camera) { focus = ahead } }
        // 账马上就改，连着点几下也不会算错；只是要换一天时画面晚一点，等镜头快到了那份再回来。
        withAnimation(far ? Motion.portion.delay(0.25) : Motion.portion) { budget.undo() }
        undone += 1
        returnLater(from: fromToday ? ahead : 0)
    }

    // MARK: 数字

    /// 大字写的不是还剩多少，是刚存下多少的时候。
    private struct Saving {
        var portions: Int
        var amount: String
        /// 大字下面那行：「昨天存下 7 份」。
        var caption: Text
    }

    /// 新一天收昨天剩下的时候（镜头还在昨天），读的是这几天存下的；引导最后一步演的就是它，也这样读。
    private var saving: Saving? {
        if focus < 0, let ceremony, ceremony.dropped > 0 {
            return Saving(portions: ceremony.dropped, amount: ceremony.amount, caption: ceremony.caption)
        }
        guard budget.lesson != nil, budget.ledger.isClosedEarly(budget.today) else { return nil }
        let kept = budget.ledger.closedEarlySaving(since: budget.today, before: budget.today + 1)
        return Saving(portions: kept.portions, amount: kept.amount.money(budget.ledger.currency ?? "CNY"), caption: Text("guide.saved \(kept.portions)"))
    }

    private var reading: some View {
        let ledger = budget.ledger, saving = self.saving
        // 提前存下了的今天还剩 0 份能花，0 元。
        let left = saving?.portions ?? ledger.usable(on: focusDay)
        let money = ledger.leftAmount(on: focusDay)
        // 水里的鱼会游到字底下，草地上的羊会走到字边上，手指要穿过字点得到。回退按钮照样点得到。
        let ink = skin.palette.ink(scheme), purchase = self.purchase, solid = wild == nil
        // 大字写还剩多少钱，下面一行写还剩几份、一份多少钱。旁白已经在板子上读过份数和金额，这里只读板子上没有的：一份多少钱、这一次花了多少，还有回退按钮。
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                // 左边空出和按钮一样宽的地方，大字才在正中间。大字占的宽度固定，金额变长变短时按钮不动；
                // 太长放不下就缩小。
                Color.clear.frame(width: 48, height: 48)
                Text(verbatim: saving?.amount ?? money.money(ledger.plan(on: focusDay)?.currency ?? "CNY"))
                    .font(.system(size: 72, weight: .semibold, design: .rounded))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .contentTransition(saving == nil ? .numericText(value: NSDecimalNumber(decimal: money).doubleValue) : .numericText())
                    .frame(width: 220, height: 104)
                    .accessibilityHidden(true)
                    .allowsHitTesting(solid)
                undoButton(ink)
            }
            countLine(left: left, saving: saving, ink: ink)
                .allowsHitTesting(solid)
            // 这一行没字的时候也占着地方。收起来的话，整块是按中间摆的，大字会跟着上下跳。
            Color.clear
                .frame(height: 22)
                .overlay {
                    caption(purchase: purchase)
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                        .foregroundStyle(ink.opacity(purchase == nil && refused != focusDay ? skin.palette.quiet : 0.8))
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .fixedSize()
                        // 这一次花了多少、为什么点不动，板子上没有读，这里读出来；别的提示照旧不读。
                        .accessibilityHidden(purchase == nil && refused != focusDay)
                }
                .padding(.top, 6)
                .allowsHitTesting(solid)
        }
        .animation(Motion.portion, value: left)
        .animation(Motion.portion, value: saving == nil)
        .animation(Motion.portion, value: purchase)
        // 换月以后上个月一共存下多少写几秒就收起来。
        .task(id: lastMonth?.month) {
            guard lastMonth != nil else { return }
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.3)) { lastMonth = nil } }
        }
        // 刚花完、刚退过的那一小会儿过了，回退按钮收起来。又花了、退了一份，收起时间就变了，重新等。
        .task(id: budget.undoEnds) {
            guard let ends = budget.undoEnds else { return }
            try? await Task.sleep(for: .seconds(max(0, budget.seconds(until: ends)) + 0.05))
            if !Task.isCancelled { undoCheck += 1 }
        }
        // 最后一份过了一分钟，到点再看一次，那一行就收起来。又花了、退了一份，账一变就重新等。
        .task(id: budget.currentPurchase?.ends) {
            guard let ends = budget.currentPurchase?.ends else { return }
            try? await Task.sleep(for: .seconds(max(0, budget.seconds(until: ends)) + 0.05))
            if !Task.isCancelled { purchaseCheck += 1 }
        }
    }

    /// 刚才这一次连着点掉的一共多少钱，看着今天、或者看着正在提前用的那天时显示。一次花钱常常要连着点好几份：
    /// 离上一份不到一分钟就算同一次（`Ledger.purchaseGap`），提前用了明天的也接着算。回退一份就少一份的钱，全退完就没有了。
    /// 只写金额，不写几份。
    private var purchase: String? {
        _ = purchaseCheck
        let ledger = budget.ledger, today = budget.today
        guard focus >= 0, ceremony == nil, !guided, let current = budget.currentPurchase else { return nil }
        // 今天花完接着用以后的日子时，镜头在那一天，这一次也照样写，不让给日期：看着的是今天到正在花的那天之间就写。
        // 再往后、还没轮到的日子只是翻过去看看，照旧写日期。
        guard focus == 0 || focusDay <= (ledger.openDay(today: today) ?? today) else { return nil }
        // 花完以后才提前存下的，这一次到此为止，那一行让给“已存下”。存下以后又用了明天的，那是新的一次，照样写。
        if let closed = ledger.closedEarly?[today], closed > current.last { return nil }
        return current.amount.money(ledger.currency ?? "CNY")
    }

    // MARK: 标签

    /// 这会儿能给哪一次记标签：数字底下写着「这一次花了 ¥252」的那一次。选好了过一小会儿就收起来，要改去消费历史。
    private var tagging: Purchase? {
        guard purchase != nil, let current = budget.currentPurchase, current.last != tagsPutAway else { return nil }
        return current.purchase
    }

    /// 最后一行小字和底下露出的罐子中间空着的一条，从哪到哪。
    private func gap(side: CGFloat, in size: CGSize) -> (top: CGFloat, height: CGFloat) {
        // 78 是大字中心到最后一行小字底下，10 是罐子的画从上边到盖子留的空。
        let words = size.height * 0.385 + side / 2 + size.height * 0.115 + 78
        return (words, size.height + Haul.drop - StoreView.size.height * Haul.peek / 2 + 10 - words)
    }

    /// 那一排标签在哪：最后一行小字和底下露出的罐子中间。小屏幕上中间很窄，标签跟着矮一点。
    private func tagStrip(side: CGFloat, in size: CGSize) -> CGRect {
        let gap = gap(side: side, in: size), height = min(max(gap.height - 14, 26), 34)
        return CGRect(x: 0, y: gap.top + (gap.height - height) / 2, width: size.width, height: height)
    }

    /// 没有容器的几种到处走，标签一下子摆出来会盖在它们身上，接着点下一只就点到了标签：先等 1.2 秒，它们让开了、手也停了再摆。
    /// 摆出来以后，这一次接着花就一直摆着。
    private func tagBar(height: CGFloat) -> some View {
        let current = tagging, shown = current != nil && (wild == nil || current?.start == tagsCleared)
        return ZStack {
            if let current, shown {
                TagBar(tags: budget.ledger.tagChoices, chosen: current.tag, skin: skin, height: height, slides: $tagsSlide) { tag($0) }
                    add: { naming = .new(mark: current) }
                    .transition(.opacity.combined(with: .offset(y: 8)))
            }
        }
        .animation(Motion.portion, value: shown)
        .task(id: current?.end) {
            guard wild != nil, let current, current.start != tagsCleared else { return }
            try? await Task.sleep(for: .seconds(max(budget.seconds(until: current.end) + 1.2, 0)))
            if !Task.isCancelled { tagsCleared = current.start }
        }
        // 选好了（点的，或者刚加了一个新的），过一小会儿收起来，点错了来得及换；又拿掉了就先不收。
        .onChange(of: current?.tag, initial: true) { _, tag in putTagsAway(after: tag == nil ? nil : current?.end) }
    }

    /// 给刚花的这一次记上标签，再点一下拿掉。记上了这一次就算记完，接着花的是下一次。
    private func tag(_ id: String) {
        guard let current = budget.currentPurchase?.purchase else { return }
        withAnimation(Motion.touch) { budget.mark(current, as: current.tag == id ? nil : id) }
        tagged += 1
    }

    private func putTagsAway(after last: Date?) {
        puttingTagsAway?.cancel()
        guard let last else { return }
        puttingTagsAway = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { tagsPutAway = last }
        }
    }

    /// 大字（还剩多少钱）下面那行：还剩几份，后面是那天一份多少钱；一份都不剩了就不写一份多少钱。
    /// 新一天收昨天剩下的时候，大字是这几天存下的钱，这行写这几天存下几份（「昨天存下 7 份」），下面那行空着，不再写一遍份数。
    private func countLine(left: Int, saving: Saving?, ink: Color) -> some View {
        let plan = budget.ledger.plan(on: focusDay)
        let currency = plan?.currency ?? "CNY"
        // 一份的钱。月底只剩最后一份时写它真正的钱（含这个月的零头），和大字一样（12-21 Feong）。
        let next = budget.ledger.nextPortion(on: focusDay)
        let each = saving != nil || left == 0 || next <= 0 ? nil : next.money(currency)
        return Group {
            if let saving {
                saving.caption
            } else if let each {
                Text("reading.count \(left) \(each)")
            } else {
                Text("reading.portions \(left)")
            }
        }
        .font(.system(size: 19, weight: .medium, design: .rounded))
        .foregroundStyle(ink.opacity(skin.palette.quiet))
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .contentTransition(.numericText())
        // 还剩几份板子上已经读过，这里只读一份多少钱。
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(each.map { Text("reading.portion \($0)") } ?? Text(verbatim: ""))
        .accessibilityHidden(each == nil)
        .accessibilityIdentifier("portion")
    }

    /// 左上角的“‹ 今天”：只在看着以后的日子时出现。用点按手势而不用 Button，理由同回退按钮：
    /// 从这里开始往下拖时按钮跟着画面走，Button 会在松手时当成点了一下。
    private var todayButton: some View {
        let shown = focus > 0 && ceremony == nil && !picking && !budget.needsSetup
        let ink = skin.palette.ink(scheme)
        return ZStack {
            if shown {
                HStack(spacing: 3) {
                    Image(systemName: "chevron.backward")
                        .font(.system(size: 15, weight: .semibold))
                    Text("today.back")
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(ink.opacity(0.7))
                .padding(.leading, 10)
                .padding(.trailing, 14)
                .frame(height: 36)
                .background { Capsule().fill(skin.palette.plate(scheme)) }
                .contentShape(Capsule())
                .onTapGesture(perform: backToToday)
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { backToToday() }
                .accessibilityLabel("today.back.label")
                .accessibilityIdentifier("today")
                .transition(.opacity.combined(with: .move(edge: .leading)))
            }
        }
        .animation(Motion.camera, value: shown)
    }

    /// 回退按钮在不在：刚花完、刚提前存下或刚退过一步的十秒里（`Ledger.undoWindow`），还没离开过今天这一页、没退到后台。
    /// 过了很久再点到它多半是误触，所以过时就收起来（12-21 Feong）。
    private var undoShown: Bool {
        _ = undoCheck
        // 引导教放回的那一步一直留着，别的时候都不要。
        if guided { return budget.lesson == .putBack }
        return ceremony == nil && budget.canUndo
    }

    /// 数字旁边的回退按钮：点一下，最近花掉的那份放回去，再点再退一份，把刚花的这几份退完就收起来，更早的不归它管
    /// （`Ledger.lastStep`，12-25 Feong）。只在刚花完的一小会儿里出现（`undoShown`），不出现时地方照样留着。
    private func undoButton(_ ink: Color) -> some View {
        let step = budget.lastStep, shown = undoShown
        let reopen: Bool = if case .close? = step { true } else { false }
        return ZStack {
            if shown {
                // 和罐口一样用点按手势而不用 Button：从这里开始往上拖时，按钮跟着画面一起走，一直在手指底下，
                // Button 会在松手时当成点了一下。
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(ink.opacity(0.7))
                    .frame(width: 48, height: 48)
                    .background { Circle().fill(skin.palette.plate(scheme)) }
                    .contentShape(Circle())
                    .onTapGesture(perform: undo)
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { undo() }
                    .accessibilityLabel(reopen ? "undo.reopen" : "undo")
                    .accessibilityIdentifier("undo")
                    .transition(.opacity.combined(with: .scale(scale: 0.6)))
            } else if undoResting != nil {
                // 退完了按钮马上就没了，手常常还在接着点：那几下不能穿过去，点到底下正游过的鱼，又花掉一份。手停了一秒才让开。
                Color.clear
                    .contentShape(Circle())
                    .onTapGesture { undoResting = .now }
                    .accessibilityHidden(true)
            }
        }
        .frame(width: 48, height: 48)
        .animation(Motion.portion, value: shown)
        .onChange(of: shown) { _, shown in undoResting = shown ? nil : .now }
        .task(id: undoResting) {
            guard undoResting != nil else { return }
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { undoResting = nil }
        }
    }

    @ViewBuilder private func caption(purchase: String?) -> some View {
        let ledger = budget.ledger
        let used = ledger.borrowed(today: budget.today), ahead = ledger.daysAhead(today: budget.today)
        if guided {
            Text("guide.practice")
        } else if let rollover = ceremony?.rollover, rollover.swapped {
            // 换月：换罐子的时候写上个月一共存下多少，一直到播完。
            rollover.caption
        } else if focus < 0, ceremony != nil {
            // 新一天收昨天剩下的时候，这几天存下几份已经写在上面一行了。
            EmptyView()
        } else if let purchase {
            // 刚花完的这一次比“已提前用了几天”“点右边”这些提示要紧，先占着这一行，过一分钟再让回去。
            // 标记只挂在这一句上：没有这一次时那一行还占着地方，标记挂在外面的话，测试会以为它在。
            // 记了标签的写「网购花了 ¥252」。
            Group {
                if let tag = ledger.title(ofTag: budget.currentPurchase?.purchase.tag) {
                    Text("purchase.tagged \(tag) \(purchase)")
                } else {
                    Text("purchase.now \(purchase)")
                }
            }
            .accessibilityIdentifier("purchase")
        } else if refused == focusDay {
            Text("hint.wait").accessibilityIdentifier("wait")
        } else if focus == 0, let lastMonth {
            // 换月那一段播完了，上个月一共存下多少再留几秒（花了钱就让给这一次花了多少）。
            lastMonth.caption
        } else if focus > 0, focus == openAhead {
            // 看着最近还能花的那天（打开时镜头直接停在这里）：写明是哪天、这天能花，提前用过的再写提前用了几天。
            // 12-21 Feong：只写「已提前用了 3 天」看不出到底哪天能花。
            if ahead > 0 {
                Text("open.on \(dayName(focusDay))") + Text("ahead.after \(ahead)")
            } else {
                Text("open.on \(dayName(focusDay))")
            }
        } else if focus == 1 {
            Text("day.tomorrow")
        } else if focus > 1 {
            Text(focusDay.utcDate, format: Date.FormatStyle(timeZone: .gmt).month().day().weekday())
        } else if used > 0 {
            // 提前用了几天、一共多少钱、哪天起能花（12-21：原来写「已用明天 2 份」「已用后面几天 12 份」，
            // 后来写「共 20 份」，Feong 要写钱）。
            let money = ledger.borrowedAmount(today: budget.today).money(ledger.currency ?? "CNY")
            let open = Text("ahead.days \(ahead)") + Text("ahead.money \(money)")
            if let day = ledger.openDay(today: budget.today), day > budget.today {
                open + Text("open.from \(dayName(day))")
            } else {
                open
            }
        } else if ledger.isClosedEarly(budget.today) {
            Text("closed.early \(ledger.left(on: budget.today))")
        } else if ledger.left(on: budget.today) == 0, ledger.portions(on: budget.today) > 0 {
            Text("hint.next")
        } else if focus == 0, !ledger.hasSpent {
            // 刚开始用、还一份都没花过：提示花了钱就点掉一份。花过一次就再也不出现。
            Text("hint.first")
        }
    }

    /// 一天怎么叫：明天，或者「12月25日」。
    private func dayName(_ day: Day) -> Text {
        day == budget.today + 1 ? Text("day.tomorrow.inline") : Text(day.utcDate, format: Date.FormatStyle(timeZone: .gmt).month().day())
    }

    // MARK: 引导

    /// 该走引导了：有一遍等着走，人在今天这一页，新一天那一段、上个月的回顾都看完了。
    private var guideReady: Bool {
        budget.guideDue && screen == .today && !picking && ceremony == nil && !budget.unreadable && budget.unsettled == nil && budget.recap == nil
    }

    /// 引导正在走，或者这就开始：今天这一页只留练得到的东西。连开始前的头一帧也算，免得「提前存下」、明天先露一下又收起来。
    private var guided: Bool { budget.lesson != nil || guideReady }

    /// 跟着引导练、剩下的还没存进去的时候：只能点份，翻不了页，也去不了存放处。存进去了，就能照那句话往上拖去看。
    private var confined: Bool { budget.lesson != nil && !budget.ledger.isClosedEarly(budget.today) }

    /// 顶上两行字的底边离板子上沿多高。皮夹比别的都高，会从板子上沿再冒出去 8 点。
    private static let guideLift: CGFloat = 20

    /// 顶上两行字和底下的按钮（`Guide.swift`）。每一步的字从右边进来、往左边走，和第一次设置那几步一样，接着往下说。
    private func guide(side: CGFloat, in size: CGSize) -> some View {
        let lesson = budget.lesson, gap = gap(side: side, in: size)
        return ZStack(alignment: .top) {
            if let lesson {
                GuideWords(lesson: lesson, skin: skin)
                    .allowsHitTesting(false)
                    // 贴着板子上沿往上排：小屏幕、大字号时往上长，不压到板子上。
                    .frame(height: max(size.height * 0.385 - side / 2 - Self.guideLift, 0), alignment: .bottom)
                    .id(lesson)
                    .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                                                      removal: .move(edge: .leading).combined(with: .opacity)))
                if lesson != .save || guideDone {
                    GuideButton(done: guideDone, skin: skin, height: min(max(gap.height - 20, 34), 52), tap: finishGuide)
                        .position(x: size.width / 2, y: gap.top + gap.height / 2)
                        .id(guideDone)
                        .transition(.opacity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(Motion.camera, value: lesson)
        .animation(Motion.camera, value: guideDone)
        .task(id: lesson) {
            guideDone = false
            guard lesson == .save else { return }
            // 先让人读完那句话，再看着剩下的一份接一份存进去，和真的零点一样。都进去了才摆出「开始用」。
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            let count = budget.ledger.left(on: budget.today)
            closeEarly()
            try? await Task.sleep(for: .seconds(Stow.duration(count) + (wild?.trek ?? 0) + 0.6))
            if !Task.isCancelled { guideDone = true }
        }
    }

    private func beginGuide() {
        goHome?.cancel()
        // 从设置里来的，今天那一页的镜头可能还停在以后的哪天。那一页在画面外，直接换。
        if focus != 0 {
            var quiet = Transaction()
            quiet.disablesAnimations = true
            withTransaction(quiet) { focus = 0 }
        }
        budget.beginGuide()
    }

    /// 走完了，或者点了跳过：回到真的账。抛进存放处的几份原路飞回板子上，和回退提前存下一样。
    private func finishGuide() {
        guard budget.lesson != nil else { return }
        withAnimation(Motion.portion) { budget.endGuide() }
        // 早就在用的人重看一遍，今天可能已经不能花了：照打开 App 的规矩，停到最近还能花的那天。
        guard screen == .today else { return refocus() }
        let open = max(openAhead ?? 0, 0)
        if focus != open { slide(to: open) }
    }

    /// 设置右上角的问号：原路退回今天，到了那里引导自己开始（`guideReady`）。
    private func replayGuide() {
        budget.askForGuide()
        retreat(to: .today)
    }

    /// 正在改每月能花多少、分成几份：可能有填好还没存的，隔了夜、从外面点进来都不动它。别的几页点了就算，没有没存的。
    private var editing: Bool { screen == .editMoney || screen == .editCount }

    /// 原路退回今天，或者存放处，一次只退一页：换样子、货币、标签先回到打开它的那一页，设置、消费历史回到存放处，再往上。
    private func retreat(to target: Screen) {
        // 已经在退了（隔了夜从通知、小组件点进来：回到前台那一下就开始退）：等眼前这一页走完再接着去那里。
        // 从头再退的话，这一页还没走完就走下一页，两样一起动。
        if heading != nil, goHome?.isCancelled == false { return heading = target }
        goHome?.cancel()
        if stage.end == 1 {
            unpick()
        } else if diving {
            surface()
        } else if screen == .settings || screen == .history {
            turn(to: .store)
        } else {
            return screen == target ? () : go(target)
        }
        let here = screen
        heading = target
        goHome = Task {
            // 等这一页快走完了再退下一页，一次只动一样。中途点了别的，就留在那里。
            try? await Task.sleep(for: .seconds(0.4))
            guard !Task.isCancelled, let next = heading else { return }
            (goHome, heading) = (nil, nil)
            if screen == here { retreat(to: next) }
        }
    }

    // MARK: 存放处露出的一截

    /// 去存放处的入口：水面上漂着的几片小荷叶。别的地方跟着那片地方一起画（一丛高草，或者露着头的几只存下的热气球、企鹅、水母、螃蟹、水豚、刺猬），
    /// 这里只有点得到的一块（`Wild.gate`）。
    /// 点一下进存放处。用点按手势而不用 Button，理由同罐子。`covered`：上个月的回顾正盖着，旁白不读它。
    private func way(covered: Bool) -> some View {
        ZStack {
            if skin.wild == .water { Lilies(skin: skin) } else { Color.clear.frame(width: Wild.gate.width, height: Wild.gate.height) }
        }
            .contentShape(Rectangle())
            .onTapGesture { go(.store) }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { if !confined { go(.store) } }
            .allowsHitTesting(screen == .today && !confined)
            .accessibilityLabel("store.open")
            .accessibilityIdentifier("store")
            .accessibilityHidden(away || confined || covered)
    }

    /// 存放处的罐子（保险柜）。镜头在今天时只在画面底下露出一截，在存放处时停在那一页的空位里，中间按比例走。`covered` 同上。
    private func jar(in size: CGSize, covered: Bool) -> some View {
        // 点罐口也能进存放处。用点按手势而不用 Button：从罐子上开始拖时，Button 会在松手时再算一次点按，
        // 又调一次 `go(.store)`，打断松手后那段动画；按下时还会变暗。点按手势一拖动就不算了。
        // 正赶上新的一期时，这一期里还没有收进来的几份，也照样先看着它们落进去。
        // 跟着手机动时，罐子里的东西照它算出来的样子画。正在收进新的几份时，照码好的画。
        // 换月时（12-19）：上个月的罐子盖好往左边走开，这个月的从右边进来（减弱动态效果时原地淡掉、淡入）。
        // 落进来的几份和掀开的盖子只在接东西的那个罐子上。
        // 盖子还没盖好罐子就走开了：`geometryGroup` 让两段位移各算各的。少了它，SwiftUI 把罐子的位移并进盖子自己正在走的那一段，
        // 盖子（荷叶）会比罐子先跑出去一截。
        let rollover = ceremony?.rollover, intoOld = rollover?.intoOld == true
        let travel = size.width / Haul.peek, slides = rollover != nil && !reduceMotion
        return ZStack {
            if let rollover {
                StoreView(skin: skin, portions: rollover.old, open: lidOpen && intoOld && !reduceMotion, arrival: intoOld ? landing : nil)
                    .geometryGroup()
                    .offset(x: slides ? -swap * travel : 0)
                    .opacity(reduceMotion ? 1 - swap : 1)
                    .transition(.opacity)
            }
            StoreView(skin: skin, portions: rollover == nil ? ceremony.map { max($0.after, $0.dropped) } ?? stored : ceremony?.after ?? stored,
                      open: lidOpen && !intoOld && !reduceMotion, arrival: intoOld ? nil : landing, jostle: tilt.jostle, lift: lidLow ? 12 : 20)
                .geometryGroup()
                .offset(x: slides ? (1 - swap) * travel : 0)
                .opacity(rollover != nil && reduceMotion ? swap : 1)
        }
            .contentShape(Rectangle())
            .onTapGesture { go(.store) }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { if !confined { go(.store) } }
            .modifier(Haul(rise: rise, side: side, size: size, slot: storeSlot ?? StoreScreen.estimatedSlot(in: size)))
            .allowsHitTesting(screen == .today && !confined)
            .accessibilityLabel("store.open")
            .accessibilityIdentifier("store")
            .accessibilityHidden(away || confined || covered)
    }
}

/// 两片活的地方，用到哪片才建哪片。换成别的样子再换回来，还是原来那片。
@MainActor private final class Wilds {
    private var made: [Wild.Kind: any Habitat] = [:]

    subscript(kind: Wild.Kind) -> any Habitat {
        if let ready = made[kind] { return ready }
        let fresh = kind.habitat()
        made[kind] = fresh
        return fresh
    }
}

/// 手感：长按打开挑皮肤时重一点，回退时轻一点；新一天收昨天剩下的时候，落进存放处轻轻一下，盖子盖上重一点。
private struct Feel: ViewModifier {
    var picking: Bool
    var undone: Int
    var landed: Bool
    var lidOpen: Bool

    func body(content: Content) -> some View {
        content
            .sensoryFeedback(.impact(weight: .medium), trigger: picking) { _, now in now }
            .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.6), trigger: undone)
            .sensoryFeedback(.impact(weight: .light), trigger: landed) { _, now in now }
            .sensoryFeedback(.impact(weight: .medium), trigger: lidOpen) { was, now in was && !now }
    }
}

/// 几天并排时每一天的位置：离镜头几格就往旁边挪几格，远一点的小一点、淡一点。
/// 左右拖时只有它跟着镜头重算，板子本身不动。
private struct Berth: ViewModifier {
    /// 是正看着的那天往后第几天。
    var ahead: Int
    var pan: Track
    /// 停稳时相邻两天的中心隔多远；手指拖满多远换一天。水里、草地上两样不一样：荷叶在边上只露一点，走到中间时跟着水一起走。
    var step: CGFloat
    var page: CGFloat
    var middle: CGPoint

    func body(content: Content) -> some View {
        let place = CGFloat(ahead) - pan.at, near = min(1, abs(place))
        content
            .scaleEffect(1 - 0.34 * near)
            .opacity(1 - 0.2 * near)
            .position(x: middle.x + place * (page + (step - page) * near), y: middle.y)
    }
}

/// 罐子跟着镜头从今天底下走到存放处的空位里。露出的位置随今天往上走，空位随存放处从下面升上来，
/// 两者的差是固定的，所以它的位置和大小都是 `rise` 的一次函数，和两边的画面始终对得上。
private struct Haul: ViewModifier {
    var rise: Track
    var side: Track
    var size: CGSize
    /// 存放处里的空位。
    var slot: CGRect

    /// 镜头在今天时罐子缩到多大，中心在屏幕底下多远。
    static let peek: CGFloat = 0.86, drop: CGFloat = 78

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        // 减弱动态效果时，点按钮进出不移动，直接换位置。
        let at = reduceMotion && !rise.riding ? rise.end : rise.at
        let aside = reduceMotion && !side.riding ? 0 : side.at * size.width
        let peek = Self.peek, full = slot.height / StoreView.size.height
        content
            // 罐子里的每一份、玻璃、盖子合成一层来挪，和 `Page` 一样。
            .compositingGroup()
            .scaleEffect(peek + (full - peek) * at)
            .position(x: size.width / 2, y: size.height + Self.drop)
            .transformEffect(CGAffineTransform(translationX: (slot.midX - size.width / 2) * at - aside,
                                               y: (slot.midY - Self.drop - size.height) * at))
            .opacity(reduceMotion ? 1 - side.at : 1)
    }
}

/// 换样子时退在后面的今天：镜头往换样子走到 `track`，它就缩小、变淡几成。往右拖返回时跟着手指一点点回来。
/// 和 `Shift` 一样只读 `track`，拖动时画面里的东西不用重算。减弱动态效果时只变淡。
private struct Behind: ViewModifier {
    var track: Track
    var shrink: CGFloat = 0.18

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let at = track.at, still = reduceMotion && !track.riding
        content
            .scaleEffect(still ? 1 : 1 - shrink * at)
            .opacity(1 - at)
    }
}

/// 一页画面跟着一条镜头的线整页地挪，和 `Page` 一样，只是看的是别的线（设置和点进去的那一页之间的 `deep`、进出换样子的 `stage`）。
/// 减弱动态效果时，手指拖出来的移动照常跟手，点按钮进出只变淡到 `fade`。
private struct Shift: ViewModifier {
    var track: Track
    var place: (_ at: CGFloat) -> (away: CGSize, fade: CGFloat)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let (away, fade) = place(track.at)
        let still = reduceMotion && !track.riding
        content
            .compositingGroup()
            .transformEffect(CGAffineTransform(translationX: still ? 0 : away.width, y: still ? 0 : away.height))
            .opacity(reduceMotion ? fade : 1)
    }
}
