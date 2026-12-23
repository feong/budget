import BiteCore
import CoreGraphics
import Foundation
import simd

/// 锦鲤的那片水：没有盆，也没有池塘的岸，今天的画面、存放处，整块屏幕都是水，鱼哪里都能去。
///
/// 今天和存放处是同一片水的上下两段：往上拖，镜头顺着水往下走，存下的鱼就在那里游。往后翻一天，镜头往右走。
/// 每一天的几条只在那天的一段里游，这样正看着的总是能花的；存下的都在存放处那一段。
/// 花掉一条，它往前一蹿潜下去；存下的，自己往下游进存放处；取回来，再游上来。
///
/// 这里只算鱼怎么游、镜头底下看到什么，不管画（`LagoonPaint`），也不管账：该有哪些鱼由 App 照账本给（`Stock`）。
@MainActor public final class Lagoon {
    /// 水里该有哪些鱼。
    public struct Stock: Equatable, Sendable {
        public struct Page: Equatable, Sendable {
            public var day: Day
            public var count: Int
            /// 花掉的几份。
            public var gone: Set<Int>
            /// 荷叶还盖着：底下的鱼看不见。
            public var closed: Bool
            /// 剩下的已经存下了。
            public var stowed: Bool

            public init(day: Day, count: Int, gone: Set<Int>, closed: Bool = false, stowed: Bool = false) {
                self.day = day
                self.count = count
                self.gone = gone
                self.closed = closed
                self.stowed = stowed
            }
        }

        /// 镜头附近的几天。不在里面的那几天，鱼就不留着。
        public var pages: [Page]
        /// 存放处里一共几条。
        public var stored: Int
        /// 新多出来的里面，有几条从左边游进来、再往下去存放处：隔了几天才打开，昨天以前存下的。
        public var passing: Int

        public init(pages: [Page], stored: Int, passing: Int = 0) {
            self.pages = pages
            self.stored = stored
            self.passing = passing
        }
    }

    /// 屏幕上哪里是什么，都按整块屏幕的坐标（连上下安全区）。
    public struct Layout: Equatable, Sendable {
        public var size: CGSize
        /// 荷叶的中心：没轮到的那天，鱼都躲在它底下。
        public var leaf: CGPoint
        public var leafRadius: CGFloat
        /// 今天的数字那一块。鱼可以从底下游过去，但不在那里歇着。
        public var words: CGRect
        /// 今天那一页上的按钮（回退、提前存下……）。鱼绕着走：在按钮底下的话，想点鱼会点到按钮。
        public var signs: [CGRect]
        /// 过一会儿会出来按钮的地方（花完以后的那排标签）。平时照常游过去，只是刚打开时不摆在那里：
        /// 减弱动态效果时鱼一直待在原处，按钮出来就把它盖住了，点不到。
        public var later: [CGRect]
        /// 存放处里空着的那一块，存下的鱼多半在这里转。
        public var clear: CGRect
        /// 鱼的肩膀最高、最低能到哪里。上面让开刘海；下面平时到屏幕底，第一次设置时下半截是按钮，只到板子底边。
        public var roof: CGFloat
        public var floor: CGFloat

        public init(size: CGSize, leaf: CGPoint, leafRadius: CGFloat, words: CGRect, signs: [CGRect] = [], later: [CGRect] = [],
                    clear: CGRect, roof: CGFloat = 40, floor: CGFloat) {
            self.size = size
            self.leaf = leaf
            self.leafRadius = leafRadius
            self.words = words
            self.signs = signs
            self.later = later
            self.clear = clear
            self.roof = roof
            self.floor = floor
        }
    }

    /// 镜头：左右正看着哪天（`Day.number`，拖着时带小数），上下从今天（0）到存放处（1），再往右走开了几个屏幕（设置、换样子这些页）。
    /// 用绝对的日子，不用「今天往后第几天」：跨过零点时今天换了，看着的那天没换，画面就不会跳。
    public struct Lens: Equatable, Sendable {
        public var along: Double
        public var rise: Double
        public var aside: Double
        /// 减弱动态效果、又不是手指拖着走：两段水都不挪，今天的鱼淡掉，存下的淡入。
        public var flat: Bool

        public init(along: Double = 0, rise: Double = 0, aside: Double = 0, flat: Bool = false) {
            self.along = along
            self.rise = rise
            self.aside = aside
            self.flat = flat
        }
    }

    public var lens = Lens() { didSet { if epoch == nil { epoch = lens.along } } }
    /// 0 是白天，1 是夜里。
    public var night = 0.0
    /// 今天那几条有多实：换样子时跟着今天的画面一起淡掉。
    public var fade = 1.0
    /// 减弱动态效果：都停在原处，水也不动，花掉、放回只是淡出、淡入。
    public private(set) var still = false
    /// 鱼都待在原处，只摆尾。UI 测试用：到处游的话，找到它再去点，它已经不在那里了。
    public var calm = false
    /// 手指按着的几条，是正看着的那天的。
    public var held: Set<Int> = []
    /// 画出来了，看得见。刚打开 App 时着色器还在编译，新一天那一段要等它。
    public var ready = false

    private(set) var fish: [Carp] = []
    private(set) var stock: Stock?
    private(set) var layout: Layout?
    private(set) var time = 0.0
    private var rings: [Ring] = []
    private var clock: Double?
    private var spare = 0.0
    private var dice = Dice(state: 0x5EA)
    /// 水底挪了多远从哪天量起：从头一次看的那天，数字小，着色器里才算得准。
    private var epoch: Double?
    private var sense = Sense()

    private struct Ring {
        var home: Carp.Home
        var at: SIMD2<Double>
        var born: Double
        var force: Double
    }

    public init() {}

    /// 一小步多长，秒。
    static let step = 1.0 / 60
    /// 存放处里一条多长，最多画几条。装满了再存下的照样游下去，只是不再多。
    static let kept = 68.0
    static let capacity = 60

    /// 一天 `count` 条时每条多长：少的画得大。按 402 × 874 的屏幕量，别的屏幕跟着放大缩小。
    static func length(of count: Int, in size: CGSize) -> Double {
        let count = min(max(count, 3), 10)
        return (112 + Double(10 - count) * 8) * (size.width * size.height / (402 * 874)).squareRoot()
    }

    // MARK: 该有哪些鱼

    public func arrange(_ next: Layout) {
        guard next != layout else { return }
        layout = next
        if stock != nil, fish.contains(where: { $0.at == .zero }) { fish = [] }
        if let stock { fill(stock, fresh: fish.isEmpty) }
    }

    /// 换成这些鱼。花掉的潜下去，放回的浮上来，存下的游进存放处，荷叶漂开的从底下游出来；头一次直接都在水里。
    public func fill(_ next: Stock) {
        let fresh = stock == nil
        fill(next, fresh: fresh)
    }

    private func fill(_ next: Stock, fresh: Bool) {
        let old = stock
        stock = next
        guard let layout else { return }
        // 没人看着的那几天，鱼不留着。
        let days = Set(next.pages.map(\.day))
        fish.removeAll { if case .day(let day) = $0.home { !days.contains(day) } else { false } }
        // 那天已经过去了，取不回来了，就是存放处里普通的一条。
        for index in fish.indices { if let tag = fish[index].tag, !days.contains(tag.day) { fish[index].tag = nil } }
        for page in next.pages {
            let before = old?.pages.first { $0.day == page.day }
            let length = Self.length(of: page.count, in: layout.size)
            // 份数变了，那天整个换掉；已经存下的就当成存放处里的鱼。
            if let before, before.count != page.count {
                fish.removeAll { $0.home == .day(page.day) }
                for index in fish.indices where fish[index].tag?.day == page.day { fish[index].tag = nil }
            }
            // 取回来，可是认不出是哪几条（存下以后重开过 App）：从存放处里随便领几条上来。
            if before?.stowed == true, !page.stowed {
                for slot in 0..<page.count where !page.gone.contains(slot) && !fish.contains(where: { $0.tag == .init(day: page.day, slot: slot) }) {
                    guard let any = fish.firstIndex(where: { $0.home == .store && $0.tag == nil }) else { break }
                    fish[any].tag = .init(day: page.day, slot: slot)
                }
            }
            // 荷叶刚漂开：从底下游出来。镜头不在那里时没人看见，直接都在水里。
            let opening = !fresh && before?.closed == true && !page.closed && sees(.day(page.day))
            var order = 0
            let homes = spots(page.count, on: page.day, length: length)
            for slot in 0..<max(page.count, 0) {
                let tag = Carp.Tag(day: page.day, slot: slot)
                var index = fish.firstIndex { $0.tag == tag }
                if page.closed {
                    // 盖回去：荷叶漂回来，还在的鱼躲到底下。镜头不在那里，或者还没画过一帧，就不用演，直接没有。
                    if let index {
                        if !sees(.day(page.day)) || time < 0.3 { fish.remove(at: index) } else if fish[index].alive { dive(index, quiet: true) }
                    }
                    continue
                }
                if index == nil {
                    if page.stowed && !page.gone.contains(slot) { continue }
                    fish.append(born(.day(page.day), tag: tag, coat: slot % Specimen.coats, length: length, at: homes[slot]))
                    index = fish.count - 1
                    if page.gone.contains(slot) {
                        fish[index!].act = .under
                        fish[index!].seen = 0
                        fish[index!].deep = 1
                        continue
                    }
                    if opening, !still { emerge(index!, to: homes[slot].at, after: 0.15 + 0.07 * Double(order)) }
                    order += 1
                    continue
                }
                guard let index else { continue }
                if page.gone.contains(slot) {
                    if fish[index].act != .dive, fish[index].act != .under { dive(index) }
                } else if page.stowed {
                    if fish[index].home != .store { send(index, to: .store, after: 0.06 * Double(order)); order += 1 }
                } else if fish[index].home == .store {
                    send(index, to: .day(page.day), after: 0.05 * Double(order))
                    fish[index].goal = homes[slot].at
                    order += 1
                } else if opening {
                    if still { fish[index].place(at: homes[slot].at, heading: homes[slot].heading) } else { emerge(index, to: homes[slot].at, after: 0.15 + 0.07 * Double(order)) }
                    order += 1
                } else if fish[index].act == .dive || fish[index].act == .under {
                    surface(index)
                }
            }
        }
        // 存放处：不够的添上，多了的拿掉早先的。刚游下来的几条已经算在里面了。
        let mine = fish.indices.filter { fish[$0].home == .store }, target = min(max(next.stored, 0), Self.capacity)
        if mine.count < target {
            for _ in mine.count..<target {
                let spot = open(in: page(.store), length: Self.kept, among: .store)
                fish.append(born(.store, tag: nil, coat: Int(dice.next() * Double(Specimen.coats)), length: Self.kept,
                                 at: (spot, dice.between(-.pi, .pi))))
            }
        } else if mine.count > target {
            var extra = mine.count - target
            fish = fish.filter { one in
                guard extra > 0, one.home == .store, one.tag == nil else { return true }
                extra -= 1
                return false
            }
        }
        if still { settle() } else if !fresh, next.passing > 0, old?.passing == 0 { pass(next.passing) }
    }

    /// 打开、关上「减弱动态效果」。
    public func hush(_ on: Bool) {
        guard on != still else { return }
        still = on
        if on { settle() }
    }

    /// 都停在该在的样子上，不播动画：该潜下去的淡出（`fadeStill`），正往别处游的直接到了。
    private func settle() {
        for index in fish.indices {
            switch fish[index].act {
            case .dive, .under: fish[index].act = .under
            case .rush:
                fish[index].place(at: fish[index].goal, heading: fish[index].heading)
                fish[index].length = whole(fish[index])
                fish[index].act = .swim
            default: fish[index].act = .swim
            }
            fish[index].deep = 0
            fish[index].sway = 0.35
            fish[index].speed = 0
            fish[index].turning = 0
            fish[index].age = 0
        }
        rings = []
    }

    private func born(_ home: Carp.Home, tag: Carp.Tag?, coat: Int, length: Double, at spot: (at: SIMD2<Double>, heading: Double)) -> Carp {
        var one = Carp(home: home, tag: tag, coat: coat, layer: dice.next(), length: length, at: spot.at, heading: spot.heading, beat: dice.next())
        one.cruise = home == .store ? dice.between(0.28, 0.5) : dice.between(0.17, 0.29)
        one.speed = one.cruise * length * 0.8
        one.pushing = dice.next() < 0.5
        one.phase = dice.between(0.2, 1.8)
        one.goal = open(in: page(home), length: length, among: home)
        one.patience = dice.between(5, 12)
        return one
    }

    // MARK: 一条鱼要做的几件事

    /// 花掉：往前一蹿，潜下去，水面荡开几圈。`quiet` 是躲到荷叶底下，不起涟漪。
    private func dive(_ index: Int, quiet: Bool = false) {
        fish[index].act = .dive
        fish[index].age = 0
        fish[index].speed = max(fish[index].speed, fish[index].length * (quiet ? 0.8 : 2.4))
        if !quiet { ring(fish[index].home, at: fish[index].at, force: 1) }
    }

    /// 放回来：从潜下去的地方后面一点浮上来，往前游。
    private func surface(_ index: Int) {
        // 还没潜到底就放回：就地浮上来。
        if fish[index].act == .dive, fish[index].seen > 0.5 {
            fish[index].act = .rise
            fish[index].age = 0.9 * (1 - fish[index].deep)
            return
        }
        let length = fish[index].length, room = page(fish[index].home).insetBy(dx: length * 0.35, dy: length * 0.35)
        var at = fish[index].at - fish[index].ahead * (length * 0.9)
        var heading = fish[index].heading
        // 潜下去时已经冲到边上了：换到里面来，朝着中间。
        if !room.contains(CGPoint(x: at.x, y: at.y)) || !room.contains(CGPoint(x: fish[index].at.x, y: fish[index].at.y)) {
            at = SIMD2(min(max(fish[index].at.x, room.minX), room.maxX), min(max(fish[index].at.y, room.minY), room.maxY))
            heading = atan2(room.midY - at.y, room.midX - at.x)
        }
        fish[index].place(at: at, heading: heading)
        rise(index, after: 0)
    }

    /// 荷叶漂开：从它底下游出来，各往各的地方（`home`）去。头两三秒游得快一点，不然一群挤在中间，半天散不开。
    private func emerge(_ index: Int, to home: SIMD2<Double>, after wait: Double) {
        guard let layout else { return }
        let middle = SIMD2(Double(layout.leaf.x), Double(layout.leaf.y)), out = home - middle, far = simd_length(out)
        let way = far > 1 ? atan2(out.y, out.x) : dice.between(-.pi, .pi)
        let at = middle + SIMD2(cos(way), sin(way)) * min(Double(layout.leafRadius) * dice.between(0.15, 0.5), far * 0.5)
        fish[index].place(at: at, heading: way + dice.between(-0.4, 0.4))
        rise(index, after: wait, quiet: true)
        fish[index].goal = home
        fish[index].patience = 4
        fish[index].cruise = 0.75
        (fish[index].pushing, fish[index].phase) = (true, 2.4)
    }

    private func rise(_ index: Int, after wait: Double, quiet: Bool = false) {
        fish[index].act = .rise
        fish[index].age = -wait
        fish[index].deep = 1
        fish[index].seen = 0
        fish[index].speed = fish[index].length * 1.0
        fish[index].turning = 0
        fish[index].goal = open(in: page(fish[index].home), length: fish[index].length, among: fish[index].home)
        fish[index].patience = 8
        if !quiet { ring(fish[index].home, at: fish[index].at + fish[index].ahead * (fish[index].length * 0.45), force: 0.55, after: 0.35) }
    }

    /// 游到另一页去：屏幕上看着的位置不变，换成那一页的坐标，再自己游过去。
    private func send(_ index: Int, to home: Carp.Home, after wait: Double) {
        let from = origin(fish[index].home), to = origin(home)
        fish[index].home = home
        fish[index].move(by: from - to)
        fish[index].act = .rush
        fish[index].age = -wait
        fish[index].goal = open(in: page(home), length: fish[index].length, among: home)
    }

    /// 从左边游进来，再往下去存放处。
    private func pass(_ count: Int) {
        guard let layout else { return }
        for index in 0..<min(count, 12) {
            guard let who = fish.lastIndex(where: { $0.home == .store && $0.tag == nil && $0.act == .swim && $0.at.y > 0 }) else { return }
            let y = Double(layout.size.height) * (0.16 + 0.05 * Double(index % 6))
            fish[who].place(at: SIMD2(-Self.kept * 1.6, y) - origin(.store), heading: 0.5)
            fish[who].act = .rush
            fish[who].age = -0.07 * Double(index)
            fish[who].speed = 260
        }
    }

    /// 手指点了一下水：水面荡开一圈。`point` 是屏幕上的位置，`day` 是正看着的那天，看着存放处时是 nil。
    /// 存放处里挨得近的几条吓一跳，往外蹿开，越近蹿得越远。今天的不躲：手指多半是想点它，没点准。
    public func stir(at point: CGPoint, on day: Day?) {
        let home = day.map { Carp.Home.day($0) } ?? .store, at = SIMD2(Double(point.x), Double(point.y)) - origin(home)
        ring(home, at: at, force: 0.5)
        guard home == .store, !still else { return }
        for index in fish.indices where fish[index].home == .store && fish[index].act == .swim {
            let away = fish[index].at - at, far = simd_length(away), reach = 105.0
            guard far < reach else { continue }
            fish[index].flee = atan2(away.y, away.x) + dice.between(-0.5, 0.5)
            fish[index].fright = max(fish[index].fright, 0.20 + 0.36 * (1 - far / reach))
        }
    }

    private func ring(_ home: Carp.Home, at: SIMD2<Double>, force: Double, after: Double = 0) {
        guard !still else { return }
        rings.append(Ring(home: home, at: at, born: time + after, force: force))
    }

    // MARK: 手指

    /// 按在这天的哪一条上：离它的脊背不远就算，几条叠在一起取最近的。点在水上是 nil。
    public func touch(_ point: CGPoint, on day: Day) -> Int? {
        let at = SIMD2(Double(point.x), Double(point.y)) - origin(.day(day))
        var best: (slot: Int, far: Double)?
        for one in fish where one.home == .day(day) && one.alive {
            guard let tag = one.tag else { continue }
            let far = one.distance(to: at)
            // 身子一半宽 13，再多给一点。
            guard far <= max(26, 13 * one.unit + 8), far < best?.far ?? .infinity else { continue }
            best = (tag.slot, far)
        }
        return best?.slot
    }

    /// 这天的第 `slot` 条现在在屏幕上哪里，花掉了、还盖着就没有。测试用。
    public func place(of slot: Int, on day: Day) -> CGPoint? {
        guard let one = fish.first(where: { $0.home == .day(day) && $0.tag?.slot == slot && $0.alive }) else { return nil }
        let at = one.at + origin(one.home)
        return CGPoint(x: at.x, y: at.y)
    }

    // MARK: 镜头

    private var width: Double { Double(layout?.size.width ?? 0) }
    private var height: Double { Double(layout?.size.height ?? 0) }

    /// 一页的左上角这会儿在屏幕上哪里。
    func origin(_ home: Carp.Home) -> SIMD2<Double> {
        switch home {
        case .day(let day): SIMD2((Double(day.number) - lens.along - (lens.flat ? 0 : lens.aside)) * width, lens.flat ? 0 : -lens.rise * height)
        case .store: lens.flat ? .zero : SIMD2(-lens.aside * width, (1 - lens.rise) * height)
        }
    }

    /// 镜头里看得见这一页的一部分。
    func sees(_ home: Carp.Home) -> Bool {
        let at = origin(home)
        return abs(at.x) < width && abs(at.y) < height && shown(home) > 0
    }

    /// 这一页的鱼这会儿有多实。
    private func shown(_ home: Carp.Home) -> Double {
        switch home {
        case .day: fade * (lens.flat ? 1 - lens.rise : 1)
        // 存放处的也跟着淡：它们的尾巴会从屏幕底下探上来一截。
        case .store: fade * (lens.flat ? lens.rise * (1 - min(lens.aside, 1)) : 1)
        }
    }

    /// 鱼的肩膀能到的地方，那一页自己的坐标。身子可以伸出屏幕一截，肩膀一直在画面里，点得到。
    private func page(_ home: Carp.Home) -> CGRect {
        guard let layout else { return .zero }
        let low = home == .store ? layout.size.height - 24 : min(layout.floor, layout.size.height - 74)
        return CGRect(x: 14, y: layout.roof, width: layout.size.width - 28, height: max(low - layout.roof, 80))
    }

    // MARK: 去哪

    /// 挑一个空一点的地方：随便挑几处，取离别的鱼、和它们要去的地方最远的。数字底下少去；存放处里多去空着的那一块。
    private func open(in page: CGRect, length: Double, among home: Carp.Home, for mine: Int? = nil) -> SIMD2<Double> {
        guard let layout else { return .zero }
        var best = SIMD2(Double(page.midX), Double(page.midY)), most = -Double.infinity
        for _ in 0..<(home == .store ? 3 : 6) {
            let room = home == .store && dice.next() < 0.6 ? layout.clear.insetBy(dx: -20, dy: -10) : page
            let spot = SIMD2(dice.between(room.minX, room.maxX), dice.between(room.minY, room.maxY))
            var near = 400.0
            for other in fish.indices where other != mine && fish[other].home == home && fish[other].act != .under {
                near = min(near, simd_distance(fish[other].at, spot), simd_distance(fish[other].goal, spot) * 1.2)
                // 路上有别的鱼挡着，也不算空。
                if let mine { near = min(near, Self.distance(from: fish[other].at, to: fish[mine].at, spot) * 1.6 + 30) }
            }
            // 别老在原地打转。
            if let mine { near = min(near, simd_distance(fish[mine].at, spot) * 1.2) }
            if home != .store, layout.words.contains(CGPoint(x: spot.x, y: spot.y)) || signed(spot, within: length * 0.4) { near *= 0.25 }
            if near > most { (best, most) = (spot, near) }
        }
        return best
    }

    /// 离哪个按钮不到 `reach`。
    private func signed(_ spot: SIMD2<Double>, within reach: Double) -> Bool {
        layout?.signs.contains { $0.insetBy(dx: -reach, dy: -reach).contains(CGPoint(x: spot.x, y: spot.y)) } ?? false
    }

    /// 刚打开时那天的几条待在哪：散开，头各朝各的。每次都一样。
    private func spots(_ count: Int, on day: Day, length: Double) -> [(at: SIMD2<Double>, heading: Double)] {
        guard let layout else { return [] }
        var dice = Dice(state: UInt64(bitPattern: Int64(day.number)) &* 31 &+ UInt64(max(count, 0)))
        let page = page(.day(day)).insetBy(dx: length * 0.22, dy: length * 0.22)
        var found: [(at: SIMD2<Double>, heading: Double)] = []
        for _ in 0..<max(count, 0) {
            var best = SIMD2(Double(page.midX), Double(page.midY)), most = -Double.infinity
            for _ in 0..<40 {
                let spot = SIMD2(dice.between(page.minX, page.maxX), dice.between(page.minY, page.maxY))
                var near = found.map { simd_distance($0.at, spot) }.min() ?? 300
                let point = CGPoint(x: spot.x, y: spot.y)
                if layout.words.insetBy(dx: -10, dy: -length * 0.2).contains(point) || signed(spot, within: length * 0.4)
                    || layout.later.contains(where: { $0.insetBy(dx: -length * 0.4, dy: -length * 0.4).contains(point) }) { near *= 0.3 }
                if near > most { (best, most) = (spot, near) }
            }
            // 头大致朝着页面里面，一打开不会就冲着边去。
            let inward = atan2(page.midY - best.y, page.midX - best.x)
            found.append((best, inward + dice.between(-1.5, 1.5)))
        }
        return found
    }

    // MARK: 往前走

    /// 手机怎么样，参数同 `Jostle.step`。只有看着存放处时才给：手机刚一歪，存下的鱼跟着水往低的那边涌过去，使劲一晃吓得乱窜。
    public func feel(pull: CGVector, shake: CGVector, over elapsed: Double) {
        guard !still else { return }
        sense.read(pull: SIMD2(Double(pull.dx), Double(pull.dy)), shake: SIMD2(Double(shake.dx), Double(shake.dy)), over: elapsed)
        guard simd_length(sense.kick) > 0.75 else { return }
        for index in fish.indices where fish[index].home == .store && fish[index].startle == nil && fish[index].fright < 0.25 {
            fish[index].startle = dice.between(0, 0.14)
            fish[index].flee = atan2(sense.kick.y, sense.kick.x) + dice.between(-1.3, 1.3)
        }
    }

    /// 不看存放处了：手机怎么拿都不管。
    public func rest() { sense = Sense() }

    /// 算到 `now`（一直往前走的时刻）。隔了很久才来的，只当过了一小会儿。
    public func advance(to now: Double) {
        let elapsed = clock.map { min(max(now - $0, 0), 0.1) } ?? 0
        clock = now
        guard layout != nil, stock != nil else { return }
        guard !still else {
            fadeStill(over: elapsed)
            return
        }
        time += elapsed
        rings.removeAll { time - $0.born > 3.2 }
        spare += elapsed
        while spare >= Self.step {
            // 看不见的那一页不用算，正在游过去的除外。
            let seen = Set(fish.map(\.home)).filter(sees)
            for index in fish.indices where seen.contains(fish[index].home) || fish[index].act != .swim { swim(index) }
            spare -= Self.step
        }
    }

    /// 减弱动态效果时，还有鱼正淡出、淡入，要接着画。
    public var fading: Bool { still && fish.contains { $0.seen != ($0.act == .under ? 0 : 1) } }

    /// 减弱动态效果时，花掉的淡出，放回的淡入，别的都不动。
    private func fadeStill(over elapsed: Double) {
        for index in fish.indices {
            let want: Double = fish[index].act == .under ? 0 : 1
            fish[index].deep = 0
            fish[index].seen += (want - fish[index].seen) * min(elapsed / 0.12, 1)
            if abs(want - fish[index].seen) < 0.01 { fish[index].seen = want }
        }
    }

    private func swim(_ index: Int) {
        let h = Self.step
        var one = fish[index]
        defer { fish[index] = one }
        let length = one.length
        one.age += h
        // 还没轮到它动。
        if one.age < 0, one.act == .rise { return }
        var wish = SIMD2<Double>.zero, pace = 0.0, agile = 0.6 + 1.8 * one.speed / length, hurry = one.speed < 1 ? 0.6 : 0.5
        let room = page(one.home), mine = held.contains(one.tag?.slot ?? -1) && isFocus(one.home)

        switch one.act {
        case .under:
            return
        case .dive:
            one.deep = Self.smooth(one.age / 0.75)
            one.seen = 1 - Self.smooth((one.age - 0.40) / 0.45)
            if one.age > 0.9 {
                one.act = .under
                one.seen = 0
                one.speed = 0
                return
            }
            pace = length * 1.2
            hurry = 0.7
            wish = one.ahead
        case .rise:
            one.deep = 1 - Self.smooth(one.age / 0.95)
            one.seen = Self.smooth(one.age / 0.40)
            pace = length * max(0.45, one.cruise * 1.4)
            wish = simd_normalize(one.goal - one.at + SIMD2(1e-6, 0)) * 0.6 + one.ahead
            if one.age > 0.95 { (one.act, one.deep, one.seen, one.age) = (.swim, 0, 1, 0) }
        case .rush where one.age >= 0:
            let far = one.goal - one.at
            wish = simd_normalize(far + SIMD2(1e-6, 0))
            pace = min(980, max(simd_length(far) * 2.6, length * 1.2))
            hurry = 0.28
            agile = 9
            let whole = whole(one)
            one.length += (whole - one.length) * min(h / 0.32, 1)
            if room.contains(CGPoint(x: one.at.x, y: one.at.y)), simd_length(far) < max(90, one.speed * 0.28) || one.age > 2.5 {
                (one.act, one.age) = (.swim, 0)
                one.length = whole
            }
        case .swim, .rush:
            one.patience -= h
            if one.patience <= 0 || simd_distance(one.goal, one.at) < length * 0.55 {
                one.goal = open(in: room, length: length, among: one.home, for: index)
                one.patience = dice.between(6, 13)
                one.cruise = one.home == .store ? dice.between(0.28, 0.5) : dice.between(0.17, 0.29)
            }
            // 摆几下，滑一段。
            one.phase -= h
            if one.phase <= 0 {
                one.pushing.toggle()
                one.phase = one.pushing ? dice.between(1.1, 2.4) : dice.between(1.0, 2.6)
            }
            pace = one.cruise * length * (one.pushing ? 1.4 : 0.62) * (1 - 0.7 * one.crowd)
            // 数字底下不久留，快点过去。
            if one.home != .store, let layout, layout.words.contains(CGPoint(x: one.at.x, y: one.at.y)) { pace = max(pace, length * 0.42) }
            hurry = one.pushing ? 0.6 : 1.3
            wish = simd_normalize(one.goal - one.at + SIMD2(1e-6, 0))
            if calm { (pace, wish) = (0, one.ahead) }
            // 不走直线，左一点右一点。
            let wander = 0.42 * sin(time * 0.61 + one.layer * 40) + 0.24 * sin(time * 1.27 + one.layer * 90)
            if !calm { wish = SIMD2(wish.x * cos(wander) - wish.y * sin(wander), wish.x * sin(wander) + wish.y * cos(wander)) }
            if !calm { one.at += apart(index, one) * h }
        }

        if one.home == .store, one.act == .swim { startled(&one, &wish, &pace, &agile, &hurry) }
        if mine {
            // 手指按着：停下来，尾巴轻轻摆，浮近水面一点。
            pace = length * 0.03
            hurry = 0.12
            wish = one.ahead
        }
        if one.act == .swim { one.deep += ((mine ? -0.14 : sunk(one)) - one.deep) * min(h / (mine ? 0.10 : 0.45), 1) }
        // 往别处游时在上面游，原来潜着的慢慢浮上来，不会一下子变实。
        if one.act == .rush {
            one.deep -= one.deep * min(h / 0.22, 1)
            one.seen += (1 - one.seen) * min(h / 0.12, 1)
        }

        // 转过去：游得越快转得越动，差得越多转得越急。
        let way = simd_length_squared(wish) > 1e-9 ? atan2(wish.y, wish.x) : one.heading
        if one.act == .swim && !calm || one.act == .rise, one.fright <= 0, !mine {
            one.look -= h
            if one.look <= 0 {
                one.course = course(index, one, toward: way, in: room)
                one.look = dice.between(0.10, 0.18)
                one.crowd = crowd(index, one)
            }
        } else {
            one.course = way
        }
        let want = Carp.turn(from: one.heading, to: one.course)
        let turn = min(max(want * (one.act == .rush ? 6 : 1.5), -agile), agile)
        one.turning += (turn - one.turning) * min(h / (one.act == .rush || one.fright > 0 ? 0.06 : 0.30), 1)
        one.heading += one.turning * h
        one.speed += (pace - one.speed) * min(h / hurry, 1)
        one.at += one.ahead * (one.speed * h)
        if one.act == .swim { one.at = Self.kept(one.at, in: room) }
        one.follow(over: h)

        // 使劲时尾巴摆得又大又勤，滑行时收着，拐弯时也摆两下。
        let rate = one.speed / length, effort = max(pace - one.speed * 0.7, 0) / length
        let sway = mine ? 0.30 : min(0.10 + 1.5 * effort + 0.35 * rate + 0.16 * abs(one.turning), 0.95)
        one.sway += (sway - one.sway) * min(h / 0.28, 1)
        one.beat += h * (mine ? 1.7 : min(0.42 + 1.25 * rate + 1.1 * effort, 4.2))
        // 胸鳍：滑行、慢下来时张开，使劲时收着；拐弯时里面那片张得更开；停着时轻轻划水。
        let open = 1.02 - 0.55 * min(one.sway * 1.2, 1), scull = 0.16 * sin(2 * .pi * (one.beat * 0.5 + one.layer)) * max(1 - rate * 3, 0.15)
        let lean = min(max(one.turning * 0.45, -0.3), 0.3)
        one.fins += (SIMD2(open - lean + scull, open + lean - scull) - one.fins) * min(h / 0.22, 1)
    }

    /// 手机刚一歪，跟着水往低的那边游；吓着了，朝被甩的那边乱窜。
    private func startled(_ one: inout Carp, _ wish: inout SIMD2<Double>, _ pace: inout Double, _ agile: inout Double, _ hurry: inout Double) {
        let h = Self.step, steep = simd_length(sense.downhill)
        if steep > Sense.footing {
            wish += sense.downhill / steep * (1.5 + 3 * steep)
            pace = max(pace, one.length * (0.5 + 1.3 * steep))
            agile = max(agile, 2.4)
        }
        if let wait = one.startle {
            one.startle = wait <= 0 ? nil : wait - h
            if wait <= 0 { one.fright = 0.7 }
        }
        guard one.fright > 0 else { return }
        wish = SIMD2(cos(one.flee), sin(one.flee))
        pace = one.length * 4.2 * (one.fright / 0.7)
        agile = 8
        hurry = 0.08
        one.fright = max(one.fright - h, 0)
    }

    /// 往 `want`（朝向）那边去，照着它左右各试几个方向，挑往前一两秒里最空的。偶尔交错着游过去也没关系，本来就有深有浅。
    private func course(_ index: Int, _ one: Carp, toward want: Double, in room: CGRect) -> Double {
        let toward = one.heading + min(max(Carp.turn(from: one.heading, to: want), -1.4), 1.4)
        var best = toward, least = Double.infinity
        for step in -4...4 {
            let way = toward + Double(step) * 0.30, ahead = SIMD2(cos(way), sin(way))
            var cost = abs(Double(step)) * 0.10
            for (part, later) in [(0.42, 0.5), (0.62, 1.7)] {
                let here = one.at + ahead * (one.length * part + one.speed * later)
                for other in fish.indices where other != index && fish[other].home == one.home && fish[other].act != .under {
                    let mate = fish[other], clear = (one.length + mate.length) * 0.30, drift = mate.ahead * (mate.speed * later)
                    guard simd_distance(here, mate.at + drift) < clear + mate.length * 0.75 else { continue }
                    for spot in [mate.at + mate.ahead * (mate.length * 0.24), mate.at, mate.trailing(3), mate.trailing(6)] {
                        let far = simd_distance(here, spot + drift)
                        if far < clear { cost += (1 - far / clear) * (1 - far / clear) }
                    }
                }
                let out = max(Double(room.minX) - here.x, here.x - Double(room.maxX), 0) + max(Double(room.minY) - here.y, here.y - Double(room.maxY), 0)
                cost += out / one.length * 1.2
                // 数字底下能不过就不过，字才好读。
                guard let layout, one.home != .store else { continue }
                if layout.words.contains(CGPoint(x: here.x, y: here.y)) { cost += 0.4 }
                if signed(here, within: one.length * 0.2) { cost += 1.5 }
            }
            if cost < least { (best, least) = (way, cost) }
        }
        return best
    }

    /// 正前面堵不堵，0 到 1：堵着就慢一点，让前面的先过去。
    private func crowd(_ index: Int, _ one: Carp) -> Double {
        var most = 0.0
        let here = one.at + one.ahead * (one.length * 0.5 + one.speed * 0.8)
        for other in fish.indices where other != index && fish[other].home == one.home && fish[other].act != .under {
            for part in [0, 3, 6] {
                let far = simd_distance(here, fish[other].trailing(part)), clear = (one.length + fish[other].length) * 0.2
                most = max(most, 1 - far / clear)
            }
        }
        return most
    }

    /// 身子已经挨着了：水把它们慢慢推开，每秒几点。
    private func apart(_ index: Int, _ one: Carp) -> SIMD2<Double> {
        var push = SIMD2<Double>.zero
        for other in fish.indices where other != index && fish[other].home == one.home && fish[other].act != .under {
            let touch = (one.length + fish[other].length) * 0.16
            for part in [0, 3, 6] {
                let away = one.trailing(2) - fish[other].trailing(part), far = simd_length(away)
                if far < touch, far > 0.01 { push += away / far * (1 - far / touch) }
            }
        }
        push *= one.length * 0.10
        // 停在按钮底下的，慢慢往上、往下挪出来。
        if let layout, one.home != .store {
            for sign in layout.signs where sign.insetBy(dx: -14, dy: -14).contains(CGPoint(x: one.at.x, y: one.at.y)) {
                push.y += one.at.y < Double(sign.midY) ? -24 : 24
            }
        }
        return push
    }

    /// 从字底下过时潜深一点，淡一点，字才读得清：今天是数字那一块，存放处是空着的那块以外。
    private func sunk(_ one: Carp) -> Double {
        guard let layout else { return 0 }
        /// 离一块地方的边多远，在里面是 0。
        func far(_ point: SIMD2<Double>, _ room: CGRect) -> Double {
            hypot(max(Double(room.minX) - point.x, point.x - Double(room.maxX), 0), max(Double(room.minY) - point.y, point.y - Double(room.maxY), 0))
        }
        // 从头到尾哪一段在字底下都算。
        let body = [one.at + one.ahead * (one.length * 0.45), one.at, one.trailing(3), one.trailing(6)]
        if one.home == .store { return 0.52 * Self.smooth(body.map { far($0, layout.clear) }.max()! / 60) }
        let near = body.map { far($0, layout.words) }.min()!, close = body.map { point in layout.signs.map { far(point, $0) }.min() ?? 99 }.min()!
        return 0.55 * max(1 - Self.smooth(near / 36), 1 - Self.smooth(close / 20))
    }

    /// 肩膀拦在里面，只慢慢推回来，不会一下子跳。
    private static func kept(_ at: SIMD2<Double>, in room: CGRect) -> SIMD2<Double> {
        let inside = SIMD2(min(max(at.x, Double(room.minX)), Double(room.maxX)), min(max(at.y, Double(room.minY)), Double(room.maxY)))
        return at + (inside - at) * 0.09
    }

    /// 点到一段线多远。
    private static func distance(from point: SIMD2<Double>, to a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double {
        let along = b - a, t = min(max(simd_dot(point - a, along) / max(simd_length_squared(along), 1e-9), 0), 1)
        return simd_distance(point, a + along * t)
    }

    private func isFocus(_ home: Carp.Home) -> Bool {
        guard case .day(let day) = home else { return false }
        return abs(Double(day.number) - lens.along) < 0.5
    }

    /// 在它住的那一页上该多长。
    private func whole(_ one: Carp) -> Double {
        guard case .day(let day) = one.home, let layout else { return Self.kept }
        return Self.length(of: stock?.pages.first { $0.day == day }?.count ?? 6, in: layout.size)
    }

    private static func smooth(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return t * t * (3 - 2 * t)
    }

    // MARK: 给画的那边

    /// 这一刻镜头里看到的。
    public var shot: LagoonPaint.Shot {
        let size = layout?.size ?? .zero, wide = Double(size.width), high = Double(size.height)
        // 潜得深的先画，差不多深的看 `layer`。
        let drawn = fish.filter { $0.seen > 0.004 }.sorted { $0.layer * 0.4 - $0.deep < $1.layer * 0.4 - $1.deep }
        let bodies = drawn.compactMap { one -> LagoonPaint.Fish? in
            let origin = origin(one.home), middle = one.at + origin, far = one.length * 1.2
            guard middle.x > -far, middle.x < wide + far, middle.y > -far, middle.y < high + far else { return nil }
            let faded = one.seen * shown(one.home)
            guard faded > 0.004 else { return nil }
            return LagoonPaint.Fish(spine: one.spine.map { $0 + origin }, unit: one.unit, deep: one.deep, seen: faded, coat: one.coat, arms: one.fins)
        }
        let circles = rings.filter { time >= $0.born }.map { ring in
            let at = ring.at + origin(ring.home)
            return LagoonPaint.Ring(at: SIMD2(Float(at.x), Float(at.y)), age: Float(time - ring.born), force: Float(ring.force))
        }
        return LagoonPaint.Shot(size: size, scroll: SIMD2((lens.along - (epoch ?? lens.along) + (lens.flat ? 0 : lens.aside)) * wide, lens.flat ? 0 : lens.rise * high), time: time, night: night,
                                fish: bodies, rings: circles)
    }
}

/// 手机刚往哪边歪了、晃了多猛。只看比刚才多歪了多少：手机一歪水往低的那边一涌，鱼跟着过去，过一两秒惯了又到处游。
/// 鱼不像罐子里的东西会一直压在低的那边，侧躺着看、倒着拿时也不该都挤在一条边上。
struct Sense {
    /// 歪了多少（g，sin 12°）鱼才觉得。
    static let footing = sin(12 * Double.pi / 180)
    /// 多久惯了（秒）：过这么久还剩三分之一多一点。
    static let ease = 1.3

    private var lean: SIMD2<Double>?
    /// 惯了的样子。刚打开存放处时手机怎么拿着都算惯了。
    private var level: SIMD2<Double>?
    /// 水往哪边涌（g），手机晃的那一下。
    private(set) var downhill = SIMD2<Double>.zero
    private(set) var kick = SIMD2<Double>.zero

    mutating func read(pull: SIMD2<Double>, shake: SIMD2<Double>, over elapsed: Double) {
        let now = pull - shake
        var lean = self.lean ?? now
        lean += (now - lean) * (1 - exp(-elapsed / 0.08))
        self.lean = lean
        var level = self.level ?? lean
        level += (lean - level) * (1 - exp(-elapsed / Self.ease))
        self.level = level
        downhill = lean - level
        kick = shake
    }
}
