import BiteCore
import CoreGraphics
import Foundation
import simd

/// 一片活的地方里的一只，管账的（`Colony`）要认得的几样。它怎么动、长什么样各管各的。
protocol Dweller {
    var home: Wild.Home { get set }
    /// 是哪天的第几份。存放处里早先存下的没有。
    var tag: Wild.Tag? { get set }
    var act: Wild.Act { get set }
    /// 这件事做了几秒，负的是还要等几秒才开始。
    var age: Double { get set }
    /// 在它住的那一页上哪里，点：左上角是原点，y 往下，和手指的坐标一样。
    var at: SIMD2<Double> { get set }
    /// 想去哪；花掉以前待在哪，放回来时回到这里。
    var goal: SIMD2<Double> { get set }
    var den: SIMD2<Double> { get set }
    /// 这会儿画多大；在它住的那一页上该多大，点。
    var size: Double { get set }
    var whole: Double { get set }
    /// 有多实。花掉了是 0。
    var seen: Double { get set }
    /// 看得见的正中。
    var middle: SIMD2<Double> { get }
    /// 离看的人多近：几只叠着时，大的在前面。
    var near: Double { get }
    /// `at` 要到屏幕底边下面多远，整只才都看不见。
    var hidden: Double { get }
    /// 手指离它多远：身上不到 1，越往外越大。
    func reach(to point: SIMD2<Double>) -> Double
}

extension Dweller {
    /// 手指点得到：没被花掉。
    var alive: Bool { act != .leave && act != .gone }
}

extension Wild {
    /// 一只正在做的大事。
    enum Act {
        /// 自在地待着。
        case roam
        /// 花掉了，正离开画面；走了，看不见。放回来时从走掉的那边回来。
        case leave, gone
        /// 正回原来待的地方。
        case back
        /// 换一页：存下的去存放处，取回来的回那一天。
        case travel
    }
}

/// 名册：该有谁、谁在哪、镜头在哪、走到什么时刻。
struct Roster<One: Dweller> {
    /// 手指点了一下空地方。
    struct Ring {
        var home: Wild.Home
        var at: SIMD2<Double>
        var born: Double
    }

    var lens = Wild.Lens() { didSet { if epoch == nil { epoch = lens.along } } }
    var night = 0.0
    var fade = 1.0
    var still = false
    var calm = false
    var held: Set<Int> = []
    var ready = false

    var ones: [One] = []
    var stock: Wild.Stock?
    var layout: Wild.Layout?
    var time = 0.0
    /// 每天这会儿有多黑：0 是轮到了，1 是还没轮到。
    var dusk: [Day: Double] = [:]
    var rings: [Ring] = []
    var clock: Double?
    var beat = Beat()
    var dice: Dice
    /// 画面挪了多远从哪天量起：从头一次看的那天。
    private(set) var epoch: Double?
    var sense = Sense()

    init(seed: UInt64) { dice = Dice(state: seed) }
}

/// 热气球、企鹅、水母共用的管账：该添谁、拿掉谁、谁花掉了、放回了、存下了、取回了、睡了、醒了。镜头、手指、时钟也是一样的。
/// 花掉时怎么走、回来时从哪来、平时做什么，由各自的那片地方说（下面这几样）。
@MainActor protocol Colony: Habitat {
    associatedtype One: Dweller
    var roster: Roster<One> { get set }
    /// 存放处里最多画几只。装满了再存下的照样过去，只是不再多。
    static var capacity: Int { get }
    /// 一天 `count` 只时一只多大，按 402 × 874 的屏幕量：少的画得大。同一天的几只还各有大小。
    static func size(of count: Int) -> Double

    /// 刚打开时那天的几只：在哪、多大、长什么样。同一天每次都一样。
    func brood(_ count: Int, on day: Day) -> [One]
    /// 存放处里再添一只，一共要有 `total` 只。
    func another(among total: Int) -> One

    /// 在 `home` 那一页上能到哪里；待在 `bars` 这几块里的话，就压着字、压在按钮底下了。`first`：刚摆出来时，见 `blocks`。
    func room(_ size: Double, on home: Wild.Home) -> CGRect
    func bars(_ size: Double, on home: Wild.Home, first: Bool) -> [CGRect]
    /// 两只隔开几个「刚好挨着」。
    static func gap(_ at: SIMD2<Double>, _ size: Double, _ mate: SIMD2<Double>, _ other: Double) -> Double

    /// 花掉的这只离开画面。
    func leave(_ index: Int)
    /// 放回来，自己回 `den`。`gone` 是已经走没影了，得从走掉的那边回来；不然是还在画面里就掉头。
    func comeBack(_ index: Int, gone: Bool)
    /// 份数加了，新来的一只。待在哪（`den`）挑好了，接着就从外面来（`comeBack`）：从哪边来、长什么样，在这里定。
    func enter(_ index: Int)
    /// 份数变了，留下的这只：大小变了，别的也有来有走，重新挑个地方去。
    func stay(_ index: Int)
    /// 动身去它现在住的那一页，`at` 已经换成那一页的坐标。`spot` 是那天刚打开时它该在的样子，去存放处的没有。
    func setOut(_ index: Int, to spot: One?)
    /// 还没轮到，睡下。`now` 是已经睡着的样子，不用演。
    func doze(_ index: Int, now: Bool)
    /// 轮到了，第 `order` 只醒过来。
    func rouse(_ index: Int, order: Int, seen: Bool)
    /// 该有谁都定了，再排一排位置。
    func arranged()
    /// 从左边进来，再往下去存放处，第 `order` 只。
    func passBy(_ index: Int, order: Int)
    /// 停在该在的样子上，不播动画。
    func freeze(_ index: Int)
    /// 手指点了一下空地方。
    func ripple(at point: SIMD2<Double>, in home: Wild.Home)
    /// 点了一只还不能花的。
    func refuse(_ index: Int)
    /// 手机猛地晃了一下。
    func shaken(_ kick: SIMD2<Double>)
    /// 大家共用的先往前走一小步（`Tempo.step`），接着一只一只地走。
    func tick()
    func step(_ index: Int)
}

/// 一小步多长，秒。
enum Tempo { static let step = 1.0 / 60 }

/// 从 0 到 1 平滑地过去，两头都不急。
func eased(_ x: Double) -> Double {
    let t = min(max(x, 0), 1)
    return t * t * (3 - 2 * t)
}

/// 奔 `goal` 去，这会儿该走多快（每秒几点）：离得越远越快，最快 `fast`。速度要 `slack` 秒才换得过来，
/// 所以照「现在收手会滑到哪」来算，快到了就收得住，不冲过头。
func homing(_ at: SIMD2<Double>, speed: SIMD2<Double>, to goal: SIMD2<Double>, fast: Double, slack: Double) -> SIMD2<Double> {
    let away = goal - at - speed * slack, far = simd_length(away)
    return far > 0.01 ? away / far * min(fast, 3.4 * far) : .zero
}
/// 到了没有：挨着了，也停稳了。只看挨没挨着的话，经过那里时还飞快，也算到了。
func landed(_ at: SIMD2<Double>, speed: SIMD2<Double>, on goal: SIMD2<Double>, within: Double) -> Bool {
    simd_distance(at, goal) < within && simd_length(speed) < 40
}

extension Colony {
    var lens: Wild.Lens {
        get { roster.lens }
        set { roster.lens = newValue }
    }
    var night: Double {
        get { roster.night }
        set { roster.night = newValue }
    }
    var fade: Double {
        get { roster.fade }
        set { roster.fade = newValue }
    }
    var still: Bool { roster.still }
    var calm: Bool {
        get { roster.calm }
        set { roster.calm = newValue }
    }
    var held: Set<Int> {
        get { roster.held }
        set { roster.held = newValue }
    }
    var ready: Bool {
        get { roster.ready }
        set { roster.ready = newValue }
    }

    var ones: [One] {
        get { roster.ones }
        set { roster.ones = newValue }
    }

    func arranged() {}
    func tick() {}

    // MARK: 镜头底下

    var view: Wild.View { Wild.View(size: roster.layout?.size ?? .zero, lens: lens, fade: fade) }
    func origin(_ home: Wild.Home) -> SIMD2<Double> { view.origin(home) }
    func sees(_ home: Wild.Home) -> Bool { view.sees(home) }

    /// 那一页上的画得有多实。隔壁那天停在屏幕外面，边上那只的影子、光晕会漏进来一截：正好停着时不画，翻过来一点就出来了。
    func shown(_ home: Wild.Home) -> Double {
        let share = view.shown(home)
        guard case .day = home, let wide = roster.layout?.size.width else { return share }
        return share * min(max((Double(wide) - abs(origin(home).x)) / 24, 0), 1)
    }

    /// 别的屏幕照 402 × 874 的放大缩小几倍。
    var zoom: Double {
        guard let size = roster.layout?.size else { return 1 }
        return (Double(size.width * size.height) / (402 * 874)).squareRoot()
    }

    func page(_ home: Wild.Home) -> Wild.Stock.Page? {
        guard case .day(let day) = home else { return nil }
        return roster.stock?.pages.first { $0.day == day }
    }

    /// 手指正按着它。
    func pressed(_ one: One) -> Bool { one.act == .roam && roster.held.contains(one.tag?.slot ?? -1) && view.focuses(one.home) }

    // MARK: 该有谁

    func arrange(_ next: Wild.Layout) {
        guard next != roster.layout else { return }
        roster.layout = next
        if let stock = roster.stock { fill(stock, fresh: ones.isEmpty) }
    }

    func fill(_ next: Wild.Stock) {
        guard next != roster.stock else { return }
        fill(next, fresh: roster.stock == nil)
    }

    private func fill(_ next: Wild.Stock, fresh: Bool) {
        let old = roster.stock
        roster.stock = next
        guard roster.layout != nil else { return }
        // 没人看着的那几天，不留着。
        let days = Set(next.pages.map(\.day))
        roster.ones.removeAll { if case .day(let day) = $0.home { !days.contains(day) } else { false } }
        roster.dusk = roster.dusk.filter { days.contains($0.key) }
        // 那天已经过去了，取不回来了，就是存放处里普通的一只。
        for index in ones.indices { if let tag = ones[index].tag, !days.contains(tag.day) { roster.ones[index].tag = nil } }
        for page in next.pages { fill(page, before: old?.pages.first { $0.day == page.day }, fresh: fresh) }

        // 存放处：不够的添上，多了的拿掉早先的。刚过来的几只已经算在里面了。
        let mine = ones.count { $0.home == .store }, target = min(max(next.stored, 0), Self.capacity)
        if mine < target {
            for _ in mine..<target { roster.ones.append(another(among: target)) }
        } else if mine > target {
            var extra = mine - target
            roster.ones.removeAll { one in
                guard extra > 0, one.home == .store, one.tag == nil else { return false }
                extra -= 1
                return true
            }
        }
        arranged()
        if still {
            settle()
        } else if !fresh, next.passing > 0, old?.passing == 0 {
            for order in 0..<min(next.passing, 12) {
                guard let index = ones.lastIndex(where: { $0.home == .store && $0.tag == nil && $0.act == .roam }) else { break }
                passBy(index, order: order)
            }
        }
    }

    /// 一天的几只。
    private func fill(_ page: Wild.Stock.Page, before: Wild.Stock.Page?, fresh: Bool) {
        let home = Wild.Home.day(page.day), seen = sees(home)
        if roster.dusk[page.day] == nil || !seen { roster.dusk[page.day] = page.closed ? 1 : 0 }
        /// 份数变了，正看着：多出来的一只接一只走掉，不够的一只接一只过来。
        var moving = false
        /// 减弱动态效果时：原来的几只淡掉，新的几只淡入。
        var fresher = false
        if let before, before.count != page.count {
            let watched = !fresh && seen && ![before, page].contains { $0.closed || $0.stowed }
            (moving, fresher) = (watched && !still, watched && still)
            if moving {
                thin(home, from: before.count, to: page.count)
            } else {
                // 那天整个换掉；已经存下的就当成存放处里的。
                if fresher { vanish(home) } else { roster.ones.removeAll { $0.home == home } }
                for index in ones.indices where ones[index].tag?.day == page.day { roster.ones[index].tag = nil }
            }
        }
        // 存放处里有几只其实早就花掉了（引导练完，换回真的账）：拿掉，下面重新当成花掉的。
        roster.ones.removeAll { one in one.home == .store && one.tag.map { $0.day == page.day && page.gone.contains($0.slot) } == true }
        // 取回来，可是认不出是哪几只（存下以后重开过 App）：从存放处里随便领几只上来。
        if before?.stowed == true, !page.stowed {
            for slot in 0..<page.count where !page.gone.contains(slot) && !ones.contains(where: { $0.tag == .init(day: page.day, slot: slot) }) {
                guard let any = ones.firstIndex(where: { $0.home == .store && $0.tag == nil }) else { break }
                roster.ones[any].tag = .init(day: page.day, slot: slot)
            }
        }
        let waking = !fresh && before?.closed == true && !page.closed
        var order = 0, brood: [One]?
        /// 刚打开时那天的几只，用到了才算。
        func spot(_ slot: Int) -> One {
            let made = brood ?? self.brood(page.count, on: page.day)
            brood = made
            return made[slot]
        }
        for slot in 0..<max(page.count, 0) {
            let tag = Wild.Tag(day: page.day, slot: slot), spent = page.gone.contains(slot)
            guard let index = ones.firstIndex(where: { $0.tag == tag }) else {
                if page.stowed && !spent { continue }
                var one = spot(slot)
                (one.home, one.tag) = (home, tag)
                if spent { (one.act, one.seen) = (.gone, 0) } else if fresher { one.seen = 0 }
                roster.ones.append(one)
                if page.closed { doze(ones.count - 1, now: true) }
                if moving, !spent {
                    come(ones.count - 1, order: order)
                    order += 1
                }
                continue
            }
            if spent {
                guard ones[index].alive else { continue }
                roster.ones[index].den = ones[index].at
                roster.ones[index].age = 0
                if seen, !still {
                    roster.ones[index].act = .leave
                    leave(index)
                } else {
                    (roster.ones[index].act, roster.ones[index].seen) = (.gone, still && seen ? ones[index].seen : 0)
                }
            } else if page.stowed {
                guard ones[index].home != .store else { continue }
                send(index, to: .store, after: 0.05 * Double(order), as: nil)
                order += 1
            } else if ones[index].home == .store {
                send(index, to: home, after: 0.07 * Double(order), as: spot(slot))
                order += 1
            } else if ones[index].act == .leave, ones[index].age < 0 {
                // 还排着队没走：不走了。
                (roster.ones[index].act, roster.ones[index].age) = (.roam, 0)
            } else if moving, ones[index].act == .gone {
                come(index, order: order)
                order += 1
            } else if !ones[index].alive {
                let gone = ones[index].act == .gone
                (roster.ones[index].act, roster.ones[index].age) = (.back, 0)
                // 减弱动态效果时在原处淡入，`settle` 会放好。
                guard !still else { continue }
                roster.ones[index].seen = 1
                if seen {
                    comeBack(index, gone: gone)
                } else {
                    // 镜头不在那里，没人看见它怎么回来。
                    (roster.ones[index].act, roster.ones[index].at) = (.roam, ones[index].den)
                    freeze(index)
                }
            } else if page.closed {
                if before?.closed == false { doze(index, now: !seen) }
            } else if waking {
                rouse(index, order: order, seen: seen)
                order += 1
            }
        }
    }

    /// 份数从 `old` 变成 `count`：留下的慢慢变大、变小，多出来的排着队一只接一只走掉。
    private func thin(_ home: Wild.Home, from old: Int, to count: Int) {
        // 早就走没影了的，还等在外面没进来的，不用演。
        roster.ones.removeAll { one in
            guard one.home == home, let slot = one.tag?.slot, slot >= count else { return false }
            return one.act == .gone || one.act == .back && one.age < 0
        }
        var order = 0
        for index in ones.indices where ones[index].home == home {
            roster.ones[index].whole *= Self.size(of: count) / Self.size(of: old)
            guard ones[index].alive, let slot = ones[index].tag?.slot else { continue }
            guard slot >= count else {
                if ones[index].act == .roam { stay(index) }
                continue
            }
            (roster.ones[index].act, roster.ones[index].age) = (.leave, -Tempo.step * Double(1 + 3 * order))
            order += 1
        }
    }

    /// 份数变了，留下的慢慢变大、变小。原来挨着边的，一边变大一边往里让，不伸出画面。
    func grow(_ one: inout One) {
        guard one.home != .store, one.act == .roam || one.act == .back, one.size != one.whole else { return }
        let left = (one.whole - one.size) * (1 - Tempo.step / 0.30)
        one.size = abs(left) < 0.002 * one.whole ? one.whole : one.whole - left
        guard one.act == .roam else { return }
        let room = room(one.size, on: one.home), inside = SIMD2(min(max(one.at.x, Double(room.minX)), Double(room.maxX)), min(max(one.at.y, Double(room.minY)), Double(room.maxY)))
        one.at += (inside - one.at) * (Tempo.step / 0.15)
    }

    /// 不要了的几只，在原处淡掉（`fadeStill`），淡完就没了。
    private func vanish(_ home: Wild.Home) {
        for index in ones.indices where ones[index].home == home {
            (roster.ones[index].tag, roster.ones[index].act) = (nil, .gone)
            (roster.ones[index].den, roster.ones[index].whole) = (ones[index].at, ones[index].size)
        }
    }

    /// 份数加了，第 `order` 只从外面来：挑一处空地方，离别的、和它们要去的地方都远。
    private func come(_ index: Int, order: Int) {
        let one = ones[index], room = room(one.whole, on: one.home), bars = bars(one.whole, on: one.home, first: true)
        let mates = ones.indices.filter { $0 != index && ones[$0].home == one.home && ones[$0].alive }.map { ones[$0] }
        var best = SIMD2(Double(room.midX), Double(room.midY)), most = -Double.infinity
        for _ in 0..<60 {
            let spot = SIMD2(roster.dice.between(room.minX, room.maxX), roster.dice.between(room.minY, room.maxY))
            var near = 3.0
            for mate in mates {
                near = min(near, Self.gap(spot, one.whole, mate.act == .back ? mate.den : mate.at, mate.whole), 1.2 * Self.gap(spot, one.whole, mate.goal, mate.whole))
            }
            if bars.contains(where: { $0.contains(CGPoint(x: spot.x, y: spot.y)) }) { near *= 0.02 }
            if near > most { (best, most) = (spot, near) }
        }
        (roster.ones[index].den, roster.ones[index].goal, roster.ones[index].seen) = (best, best, 1)
        (roster.ones[index].act, roster.ones[index].age) = (.back, -0.08 * Double(order))
        enter(index)
        comeBack(index, gone: true)
    }

    /// 换一页住：屏幕上看着的位置不变，换成那一页的坐标，再自己过去。
    private func send(_ index: Int, to home: Wild.Home, after wait: Double, as spot: One?) {
        let from = origin(ones[index].home), to = origin(home), seen = sees(ones[index].home)
        roster.ones[index].home = home
        roster.ones[index].at += from - to
        (roster.ones[index].act, roster.ones[index].age) = (.travel, -wait)
        setOut(index, to: spot)
        // 取回来时存放处在屏幕底下，没人看见它在哪：从屏幕底边上来。真从那边来，要等一秒多才看得见第一只。
        if home != .store, !seen, let layout = roster.layout {
            let goal = ones[index].goal
            roster.ones[index].size = spot?.size ?? ones[index].size
            roster.ones[index].at = SIMD2(min(max(goal.x + roster.dice.between(-70, 70), 40), Double(layout.size.width) - 40), Double(layout.size.height) + ones[index].hidden)
        }
    }

    func hush(_ on: Bool) {
        guard on != still else { return }
        roster.still = on
        guard !on else { return settle() }
        // 正淡掉的，不等了。
        roster.ones.removeAll { $0.act == .gone && $0.tag == nil }
        for index in ones.indices where ones[index].act == .gone { roster.ones[index].seen = 0 }
    }

    /// 都停在该在的样子上：走掉的淡出（`fadeStill`），正往别处去的直接到了。
    private func settle() {
        for index in ones.indices {
            switch ones[index].act {
            case .leave, .gone:
                roster.ones[index].act = .gone
                roster.ones[index].at = ones[index].den
            case .travel: roster.ones[index].at = ones[index].goal
            case .back: roster.ones[index].at = ones[index].den
            case .roam: break
            }
            if ones[index].act != .gone { roster.ones[index].act = .roam }
            roster.ones[index].age = 0
            freeze(index)
        }
        roster.rings = []
    }

    // MARK: 手指

    func stir(at point: CGPoint, on day: Day?) {
        guard !still else { return }
        let home = day.map { Wild.Home.day($0) } ?? .store, at = SIMD2(Double(point.x), Double(point.y)) - origin(home)
        roster.rings.append(.init(home: home, at: at, born: roster.time))
        ripple(at: at, in: home)
    }

    /// 点在它身上就算，几只叠着时算前面的；差一点没点着，算最近的。
    func touch(_ point: CGPoint, on day: Day) -> Int? {
        let at = SIMD2(Double(point.x), Double(point.y)) - origin(.day(day))
        var best: (slot: Int, far: Double, near: Double)?
        for one in ones where one.home == .day(day) && one.alive {
            guard let tag = one.tag else { continue }
            let far = max(one.reach(to: at), 0.8)
            guard far <= 1, best.map({ far < $0.far || far == $0.far && one.near > $0.near }) ?? true else { continue }
            best = (tag.slot, far, one.near)
        }
        return best?.slot
    }

    func refuse(_ slot: Int, on day: Day) {
        guard !still, let index = ones.firstIndex(where: { $0.home == .day(day) && $0.tag?.slot == slot && $0.alive }) else { return }
        refuse(index)
    }

    func place(of slot: Int, on day: Day) -> CGPoint? {
        guard let one = ones.first(where: { $0.home == .day(day) && $0.tag?.slot == slot && $0.alive }) else { return nil }
        let at = one.middle + origin(one.home)
        return CGPoint(x: at.x, y: at.y)
    }

    // MARK: 手机怎么拿着

    func feel(pull: CGVector, shake: CGVector, over elapsed: Double) {
        guard !still else { return }
        roster.sense.read(pull: SIMD2(Double(pull.dx), Double(pull.dy)), shake: SIMD2(Double(shake.dx), Double(shake.dy)), over: elapsed)
        if simd_length(roster.sense.kick) > 0.75 { shaken(roster.sense.kick) }
    }

    func rest() { roster.sense = Sense() }

    // MARK: 往前走

    func advance(to now: Double) {
        let elapsed = roster.clock.map { min(max(now - $0, 0), 0.1) } ?? 0
        roster.clock = now
        guard roster.layout != nil, let stock = roster.stock else { return }
        // 天慢慢亮、慢慢暗。
        for page in stock.pages {
            let want: Double = page.closed ? 1 : 0, now = roster.dusk[page.day] ?? want
            roster.dusk[page.day] = abs(want - now) < 0.004 ? want : now + (want - now) * (1 - exp(-elapsed / 0.55))
        }
        guard !still else {
            fadeStill(over: elapsed)
            return
        }
        roster.time += elapsed
        let time = roster.time
        roster.rings.removeAll { time - $0.born > 2.4 }
        for _ in 0..<roster.beat.steps(of: Tempo.step, over: elapsed) {
            tick()
            // 看不见的那一页不用算，正在过去的除外。
            let seen = Set(ones.map(\.home)).filter(sees)
            for index in ones.indices where ones[index].act != .gone && (seen.contains(ones[index].home) || ones[index].act != .roam) {
                roster.ones[index].age += Tempo.step
                if ones[index].act == .leave, (0..<Tempo.step).contains(ones[index].age) {
                    // 排着队走的，轮到它了。
                    roster.ones[index].den = ones[index].at
                    leave(index)
                }
                step(index)
            }
        }
    }

    var fading: Bool {
        still && (ones.contains { $0.seen != ($0.act == .gone ? 0 : 1) } || roster.stock?.pages.contains { roster.dusk[$0.day] != ($0.closed ? 1 : 0) } == true)
    }

    /// 减弱动态效果时，花掉的淡出，放回的淡入，别的都不动。
    private func fadeStill(over elapsed: Double) {
        for index in ones.indices {
            let want: Double = ones[index].act == .gone ? 0 : 1, seen = ones[index].seen + (want - ones[index].seen) * min(elapsed / 0.12, 1)
            roster.ones[index].seen = abs(want - seen) < 0.01 ? want : seen
        }
        roster.ones.removeAll { $0.act == .gone && $0.tag == nil && $0.seen == 0 }
    }

    // MARK: 给画的那边

    /// 镜头左右的两天各有多黑，从左边那天往右边那天走了几成，左边那天的左边在屏幕上哪里。
    var horizon: (dusk: SIMD2<Float>, turned: Double, first: Double) {
        let first = lens.along.rounded(.down), known = roster.dusk.keys.filter { $0 != Wild.trial }.sorted()
        // 往前往后没摆出来的日子，和挨着的那天一样黑。
        func dark(_ number: Int) -> Float {
            guard let low = known.first, let last = known.last else { return 0 }
            return Float(roster.dusk[low + min(max(number - low.number, 0), last - low)] ?? 0)
        }
        return (SIMD2(dark(Int(first)), dark(Int(first) + 1)), lens.along - first, (first - lens.along - (lens.flat ? 0 : lens.aside)) * Double(roster.layout?.size.width ?? 0))
    }

    /// 那一页上的字和按钮，要绕开的。`first`：刚摆出来时连过一会儿才有按钮的地方也空着。还没轮到的那天它们一直待在原处，
    /// 翻过去时左上角多出一个「今天」，不能正好盖着一只。
    func blocks(on home: Wild.Home, first: Bool) -> [CGRect] {
        guard let page = roster.layout?.on(home) else { return [] }
        return [page.words] + page.signs + (first ? page.later + page.plain : [])
    }

    /// 底下那片地方跟着镜头走了多远，点。
    var scroll: SIMD2<Double> { view.scroll(from: roster.epoch ?? lens.along) }
}
