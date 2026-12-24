import BiteCore
import CoreGraphics
import Foundation
import Metal
import simd

/// 小羊的那片草地（`Wild`）：没有栅栏，今天的画面、存放处，整块屏幕都是草地，羊到处走，一直有事做。
/// 花掉一只，它一跃而起，跑出画面；放回来，再从那边跑回来；存下的，自己往下跑进存放处。
/// 还没轮到的那天天没亮，羊都趴着睡，总有一两只起来走走；轮到时天亮，一只接一只站起来抖抖毛。
///
/// 这里只算羊怎么走、镜头底下看到什么，不管画（`MeadowPaint`），也不管账：该有哪些羊由 App 照账本给（`Wild.Stock`）。
@MainActor public final class Meadow: Habitat {
    public var lens = Wild.Lens() { didSet { if epoch == nil { epoch = lens.along } } }
    public var night = 0.0
    public var fade = 1.0
    public private(set) var still = false
    public let trek = 0.6
    /// 待在原处，只吃草、张望。
    public var calm = false
    public var held: Set<Int> = []
    public var ready = false

    private(set) var flock: [Ewe] = []
    private(set) var stock: Wild.Stock?
    private(set) var layout: Wild.Layout?
    private(set) var time = 0.0
    /// 每天这会儿有多黑：0 是亮着，1 是还没轮到。
    private(set) var dusk: [Day: Double] = [:]
    private var rings: [Ring] = []
    private var clock: Double?
    private var beat = Beat()
    private var dice = Dice(state: 0xBAA)
    /// 地挪了多远从哪天量起：从头一次看的那天。
    private var epoch: Double?
    private var sense = Sense()

    /// 手指点了一下草地，草往外倒一圈。
    private struct Ring {
        var home: Wild.Home
        var at: SIMD2<Double>
        var born: Double
        var force: Double
    }

    public init() {}

    /// 一小步多长，秒。
    static let step = 1.0 / 60
    /// 存放处里最多画几只。装满了再存下的照样跑下去，只是不再多。
    static let capacity = 60

    /// 一天 `count` 只时每只一单位几点：少的画得大。按 402 × 874 的屏幕量，别的屏幕跟着放大缩小。
    static func size(of count: Int, in screen: CGSize) -> Double {
        (1.55 + Double(10 - min(max(count, 3), 10)) * 0.10) * zoom(screen)
    }

    /// 存放处里 `count` 只时每只多大：多了画得小，才走得开。
    static func kept(_ count: Int, in screen: CGSize) -> Double {
        (1.16 - 0.40 * Double(min(count, capacity)) / Double(capacity)) * zoom(screen)
    }

    private static func zoom(_ screen: CGSize) -> Double { (screen.width * screen.height / (402 * 874)).squareRoot() }

    // MARK: 该有哪些羊

    public func arrange(_ next: Wild.Layout) {
        guard next != layout else { return }
        layout = next
        if stock != nil, flock.contains(where: { $0.at == .zero }) { flock = [] }
        if let stock { fill(stock, fresh: flock.isEmpty) }
    }

    public func fill(_ next: Wild.Stock) {
        fill(next, fresh: stock == nil)
    }

    private func fill(_ next: Wild.Stock, fresh: Bool) {
        let old = stock
        stock = next
        guard let layout else { return }
        // 没人看着的那几天，羊不留着。
        let days = Set(next.pages.map(\.day))
        flock.removeAll { if case .day(let day) = $0.home { !days.contains(day) } else { false } }
        dusk = dusk.filter { days.contains($0.key) }
        // 那天已经过去了，取不回来了，就是存放处里普通的一只。
        for index in flock.indices { if let tag = flock[index].tag, !days.contains(tag.day) { flock[index].tag = nil } }
        for page in next.pages { fill(page, before: old?.pages.first { $0.day == page.day }, fresh: fresh, in: layout) }

        // 存放处：不够的添上，多了的拿掉早先的。刚跑下来的几只已经算在里面了。
        let mine = flock.indices.filter { flock[$0].home == .store }, target = min(max(next.stored, 0), Self.capacity)
        if mine.count < target {
            let size = Self.kept(target, in: layout.size)
            for _ in mine.count..<target {
                var one = Ewe(home: .store, tag: nil, size: size, at: spot(in: .store, size: size), heading: dice.between(-.pi, .pi), dice: &dice)
                begin(&one, [.walk, .walk, .graze, .look][Int(dice.next() * 4)])
                one.left *= dice.next()
                one.goal = spot(in: .store, size: size)
                flock.append(one)
            }
        } else if mine.count > target {
            var extra = mine.count - target
            flock = flock.filter { one in
                guard extra > 0, one.home == .store, one.tag == nil else { return true }
                extra -= 1
                return false
            }
        }
        if still { settle() } else if !fresh, next.passing > 0, old?.passing == 0 { pass(next.passing) }
    }

    /// 一天的几只。
    private func fill(_ page: Wild.Stock.Page, before: Wild.Stock.Page?, fresh: Bool, in layout: Wild.Layout) {
        let home = Wild.Home.day(page.day), size = Self.size(of: page.count, in: layout.size), seen = sees(home)
        if dusk[page.day] == nil || !seen { dusk[page.day] = page.closed ? 1 : 0 }
        /// 份数变了，正看着：多出来的一只接一只跑掉，不够的一只接一只跑进来，留下的慢慢变大、变小（`move`）。
        var moving = false
        /// 减弱动态效果时：原来的几只淡掉，新的几只淡入。
        var fresher = false
        if let before, before.count != page.count {
            let watched = !fresh && seen && ![before, page].contains { $0.closed || $0.stowed }
            (moving, fresher) = (watched && !still, watched && still)
            if moving {
                thin(home, to: page.count)
            } else {
                // 那天整个换掉；已经存下的就当成存放处里的羊。
                if fresher { vanish(home) } else { flock.removeAll { $0.home == home } }
                for index in flock.indices where flock[index].tag?.day == page.day { flock[index].tag = nil }
            }
        }
        // 存放处里有几只其实早就花掉了（引导练完，换回真的账）：拿掉，下面重新当成花掉的。
        flock.removeAll { one in one.home == .store && one.tag.map { $0.day == page.day && page.gone.contains($0.slot) } == true }
        // 取回来，可是认不出是哪几只（存下以后重开过 App）：从存放处里随便领几只上来。
        if before?.stowed == true, !page.stowed {
            for slot in 0..<page.count where !page.gone.contains(slot) && !flock.contains(where: { $0.tag == .init(day: page.day, slot: slot) }) {
                guard let any = flock.firstIndex(where: { $0.home == .store && $0.tag == nil }) else { break }
                flock[any].tag = .init(day: page.day, slot: slot)
            }
        }
        // 天亮了：一只接一只站起来。又轮不到了，就又趴下。镜头不在那里时没人看见，直接就是那个样子。
        let waking = !fresh && before?.closed == true && !page.closed
        var order = 0.0, homes: [(at: SIMD2<Double>, heading: Double)]?
        for slot in 0..<max(page.count, 0) {
            let tag = Wild.Tag(day: page.day, slot: slot), spent = page.gone.contains(slot)
            guard let index = flock.firstIndex(where: { $0.tag == tag }) else {
                if page.stowed && !spent { continue }
                homes = homes ?? spots(page.count, on: page.day, size: size)
                var one = Ewe(home: home, tag: tag, size: size, at: homes![slot].at, heading: homes![slot].heading, dice: &dice)
                one.goal = spot(in: home, size: size)
                if page.closed {
                    begin(&one, .nap)
                    // 总有一两只醒着。
                    if slot % 5 == 1 { begin(&one, .graze) } else { doze(&one) }
                } else {
                    // 打开时就各忙各的：一半多正走着。
                    begin(&one, [.walk, .graze, .walk, .walk, .look][slot % 5])
                    one.left *= dice.between(0.3, 1)
                    one.pose(nod: one.mood == .graze ? 1 : 0)
                }
                if spent { (one.act, one.seen) = (.gone, 0) } else if fresher { one.seen = 0 }
                flock.append(one)
                if moving, !spent {
                    come(flock.count - 1, order: Int(order))
                    order += 1
                }
                continue
            }
            if spent {
                if flock[index].alive { if seen { bolt(index) } else { (flock[index].act, flock[index].seen) = (.gone, 0) } }
            } else if page.stowed {
                if flock[index].home != .store { send(index, to: .store, after: 0.05 * order); order += 1 }
            } else if flock[index].home == .store {
                homes = homes ?? spots(page.count, on: page.day, size: size)
                send(index, to: home, after: 0.07 * order, goal: homes![slot].at)
                order += 1
            } else if flock[index].act == .bolt, flock[index].age < 0 {
                // 还排着队没跑：不跑了。
                (flock[index].act, flock[index].age) = (.roam, 0)
            } else if moving, flock[index].act == .gone {
                come(index, order: Int(order))
                order += 1
            } else if !flock[index].alive {
                comeBack(index, seen: seen)
            } else if page.closed {
                if flock[index].mood != .nap, before?.closed == false, slot % 5 != 1 { begin(&flock[index], .nap) }
                if !seen, flock[index].mood == .nap { doze(&flock[index]) }
            } else if waking {
                if seen {
                    flock[index].left = 0.35 + 0.16 * order
                } else {
                    begin(&flock[index], order.truncatingRemainder(dividingBy: 2) == 0 ? .walk : .graze)
                    flock[index].pose(nod: flock[index].mood == .graze ? 1 : 0)
                }
                order += 1
            }
        }
    }

    public func hush(_ on: Bool) {
        guard on != still else { return }
        still = on
        guard !on else { return settle() }
        // 正淡掉的，不等了。
        flock.removeAll { $0.act == .gone && $0.tag == nil }
        for index in flock.indices {
            if flock[index].act == .gone { flock[index].seen = 0 }
            if flock[index].mood != .nap { begin(&flock[index], .walk) }
        }
    }

    /// 份数变成 `count` 了：多出来的排着队，一只接一只跑掉。
    private func thin(_ home: Wild.Home, to count: Int) {
        // 早就跑没影了的，还等在外面没进来的，不用演。
        flock.removeAll { one in
            guard one.home == home, let slot = one.tag?.slot, slot >= count else { return false }
            return one.act == .gone || one.act == .back && one.age < 0
        }
        var order = 0
        for index in flock.indices where flock[index].home == home && flock[index].alive {
            guard let slot = flock[index].tag?.slot else { continue }
            guard slot >= count else {
                // 大小变了，别的也有来有走：正走着的换个地方去。
                if flock[index].act == .roam, flock[index].mood == .walk, !flock[index].leaving { (flock[index].goal, flock[index].glance) = (spot(in: home, size: whole(flock[index]), for: index), 0) }
                continue
            }
            (flock[index].act, flock[index].age) = (.bolt, -Self.step * Double(1 + 3 * order))
            order += 1
        }
    }

    /// 不要了的几只，在原处淡掉（`fadeStill`），淡完就没了。
    private func vanish(_ home: Wild.Home) {
        for index in flock.indices where flock[index].home == home { (flock[index].tag, flock[index].act, flock[index].den) = (nil, .gone, flock[index].at) }
    }

    /// 份数加了，第 `order` 只从近的那边跑进来，站到一处空地方。
    private func come(_ index: Int, order: Int) {
        let home = flock[index].home, size = whole(flock[index]), spot = spot(in: home, size: size, tries: 30)
        (flock[index].den, flock[index].goal, flock[index].size) = (spot, spot, size)
        flock[index].flee = spot.x < Double(layout?.size.width ?? 0) / 2 ? .pi : 0
        flock[index].act = .gone
        comeBack(index, seen: true, after: 0.08 * Double(order))
    }

    /// 都停在该在的样子上，不播动画：跑掉的淡出（`fadeStill`），正往别处跑的直接到了。站着的有的低头吃草，有的抬着头。
    private func settle() {
        for index in flock.indices {
            var one = flock[index]
            // 份数变了，不要了的，就那样淡掉。
            if one.act == .gone, one.tag == nil { continue }
            switch one.act {
            case .bolt, .gone:
                one.act = .gone
                one.at = one.den
            case .rush:
                // 不是跑过来的，就别都还朝着跑过来的那个方向。
                one.at = one.goal
                one.heading = stance(at: one.goal, in: one.home, size: whole(one), &dice)
            case .back: one.at = one.den
            case .roam: break
            }
            if one.act != .gone { one.act = .roam }
            one.size = whole(one)
            one.age = 0
            let napping = closed(one.home)
            one.mood = napping ? .nap : .graze
            one.pose(nod: napping ? 0.5 : one.odd < 0.4 ? 1 : 0, turn: (one.odd - 0.5) * 0.6, lying: napping ? 1 : 0)
            flock[index] = one
        }
        rings = []
    }

    // MARK: 一只羊要做的几件事

    /// 换一件事做。
    private func begin(_ one: inout Ewe, _ mood: Ewe.Mood) {
        one.mood = mood
        switch mood {
        case .walk:
            // 多半是溜达，时不时有一只小跑一段。
            one.left = dice.between(4.5, 9)
            one.cruise = dice.next() < 0.16 ? dice.between(36, 48) : dice.between(15, 24)
        case .graze:
            one.left = dice.between(2.0, 4.4)
            one.nibble = dice.between(0.5, 1.4)
            one.lean = dice.between(-0.35, 0.35)
            if dice.next() < 0.5 { one.wagging = dice.between(0.6, 1.4) }
        case .look:
            one.left = dice.between(0.9, 2.0)
            one.lean = dice.next() < 0.5 ? -1 : 1
        case .hop:
            one.left = 3
            one.hops = 1 + Int(dice.next() * 3)
            one.wagging = 1.2
        case .nap:
            one.left = .infinity
            one.lean = dice.between(-1, 1)
        }
    }

    /// 早就趴下了。
    private func doze(_ one: inout Ewe) {
        one.pose(nod: 0.5, turn: 0.55 * one.lean, lying: 1)
    }

    /// 花掉：蹲一下，一跃而起，往近的那边跑出画面。
    private func bolt(_ index: Int) {
        guard let layout else { return }
        let wide = Double(layout.size.width), x = flock[index].at.x + origin(flock[index].home).x
        // 本来就朝着的那边，除非离得太远。
        var right = cos(flock[index].heading) >= 0
        if right ? x < wide * 0.22 : x > wide * 0.78 { right.toggle() }
        flock[index].act = .bolt
        flock[index].age = 0
        flock[index].hops = 1
        flock[index].den = flock[index].at
        flock[index].flee = right ? dice.between(-0.22, 0.16) : .pi + dice.between(-0.16, 0.22)
        flock[index].wagging = 0
        // 近处的几只抬头看它跑。
        let from = flock[index].at
        for other in flock.indices where other != index && flock[other].home == flock[index].home && flock[other].act == .roam && flock[other].mood != .nap {
            guard flock[other].mood == .graze, simd_distance(flock[other].at, from) < 130 else { continue }
            attend(other, to: from)
        }
    }

    /// 放回来：从跑出去的那边跑回原来站的地方，还在画面里就掉头。`wait`：过几秒再进来，头也先别探进来。
    private func comeBack(_ index: Int, seen: Bool, after wait: Double = 0) {
        guard let layout else { return }
        var one = flock[index]
        let far = (wait > 0 ? 40 : 30) * one.size, wide = Double(layout.size.width), x = one.at.x + origin(one.home).x
        one.den = clear(one.den, size: one.size, on: one.home) ? one.den : spot(in: one.home, size: one.size)
        if one.act == .gone || x < -far || x > wide + far {
            let right = cos(one.flee) >= 0
            one.at = SIMD2((right ? wide + far : -far) - origin(one.home).x, one.den.y + dice.between(-14, 14))
            one.pose(nod: 0)
            one.heading = right ? .pi : 0
            one.speed = 150
        }
        one.course = one.heading
        one.act = .back
        one.age = -wait
        one.seen = 1
        if !seen {
            one.act = .roam
            one.at = one.den
            begin(&one, .look)
        }
        flock[index] = one
    }

    /// 跑到另一页去：屏幕上看着的位置不变，换成那一页的坐标，再自己跑过去。`goal` 不给就随便挑一处。
    private func send(_ index: Int, to home: Wild.Home, after wait: Double, goal: SIMD2<Double>? = nil) {
        let from = origin(flock[index].home), to = origin(home)
        // 还没跑到，半路上就又被叫回来的，也有人看着。
        let seen = sees(flock[index].home) || flock[index].at.y + from.y < Double(layout?.size.height ?? 0) + 40 * flock[index].size
        flock[index].home = home
        flock[index].move(by: from - to)
        flock[index].act = .rush
        flock[index].age = -wait
        flock[index].hops = 1
        flock[index].goal = goal ?? spot(in: home, size: whole(flock[index]))
        // 取回来时存放处在屏幕底下，没人看见它在哪：从屏幕底边跑上来。真从那边跑，要等一秒多才看得见第一只。
        if home != .store, !seen, let layout {
            let goal = flock[index].goal
            flock[index].size = whole(flock[index])
            flock[index].hops = 0
            flock[index].at = SIMD2(min(max(goal.x + dice.between(-70, 70), 40), Double(layout.size.width) - 40), Double(layout.size.height) + 40 * flock[index].size)
            let way = Ewe.ground(goal - flock[index].at)
            flock[index].pose(nod: 0)
            flock[index].heading = atan2(way.y, way.x)
            flock[index].speed = 260
        }
    }

    /// 从左边跑进来，再往下去存放处。
    private func pass(_ count: Int) {
        guard let layout else { return }
        for index in 0..<min(count, 12) {
            guard let who = flock.lastIndex(where: { $0.home == .store && $0.tag == nil && $0.act == .roam }) else { return }
            let y = Double(layout.size.height) * (0.24 + 0.05 * Double(index % 6))
            flock[who].at = SIMD2(-60, y) - origin(.store)
            flock[who].size = Self.size(of: stock?.pages.first?.count ?? 6, in: layout.size)
            flock[who].pose(nod: 0)
            flock[who].heading = -0.4
            flock[who].act = .rush
            flock[who].age = -0.06 * Double(index)
            flock[who].speed = 260
        }
    }

    /// 抬起头往 `point` 那边看一会儿。
    private func attend(_ index: Int, to point: SIMD2<Double>) {
        let way = Ewe.ground(point - flock[index].at)
        flock[index].mood = .look
        flock[index].left = dice.between(0.9, 1.6)
        flock[index].lean = min(max(Ewe.turn(from: flock[index].heading, to: atan2(way.y, way.x)) / 0.75, -1.4), 1.4)
    }

    /// 手指点了一下草地：草往外倒一圈。存放处里挨得近的几只吓一跳，蹦起来跑开，越近跑得越远；今天的只抬头看过来：手指多半是想点它，没点准。
    public func stir(at point: CGPoint, on day: Day?) {
        let home = day.map { Wild.Home.day($0) } ?? .store, at = SIMD2(Double(point.x), Double(point.y)) - origin(home)
        guard !still else { return }
        rings.append(Ring(home: home, at: at, born: time, force: 1))
        for index in flock.indices where flock[index].home == home && flock[index].act == .roam {
            let away = Ewe.ground(flock[index].at - at), far = simd_length(away)
            if home != .store {
                guard far < 170 else { continue }
                if flock[index].mood == .nap { if far < 90 { flock[index].peek = 1.4 } } else if flock[index].mood != .hop { attend(index, to: at) }
            } else if far < 120 {
                flock[index].flee = atan2(away.y, away.x) + dice.between(-0.4, 0.4)
                flock[index].fright = max(flock[index].fright, 0.35 + 0.45 * (1 - far / 120))
                flock[index].hops = 1
            }
        }
    }

    // MARK: 手指

    /// 点在它身上就算，几只叠着时算前面的；差一点没点着，算最近的。
    public func touch(_ point: CGPoint, on day: Day) -> Int? {
        let at = SIMD2(Double(point.x), Double(point.y)) - origin(.day(day))
        var best: (slot: Int, far: Double, low: Double)?
        for one in flock where one.home == .day(day) && one.alive {
            guard let tag = one.tag else { continue }
            let far = max(one.reach(to: at), 0.8)
            guard far <= 1, best.map({ far < $0.far || far == $0.far && one.at.y > $0.low }) ?? true else { continue }
            best = (tag.slot, far, one.at.y)
        }
        return best?.slot
    }

    /// 天还没亮，它抬起头，摇摇头，又睡了。
    public func refuse(_ slot: Int, on day: Day) {
        guard !still, let index = flock.firstIndex(where: { $0.home == .day(day) && $0.tag?.slot == slot && $0.alive }) else { return }
        flock[index].peek = 1.5
        flock[index].shake = 0.7
    }

    public func place(of slot: Int, on day: Day) -> CGPoint? {
        guard let one = flock.first(where: { $0.home == .day(day) && $0.tag?.slot == slot && $0.alive }) else { return nil }
        let at = one.middle + origin(one.home)
        return CGPoint(x: at.x, y: at.y)
    }

    // MARK: 哪里能站

    private var view: Wild.View { Wild.View(size: layout?.size ?? .zero, lens: lens, fade: fade) }
    func origin(_ home: Wild.Home) -> SIMD2<Double> { view.origin(home) }
    func sees(_ home: Wild.Home) -> Bool { view.sees(home) }

    private func closed(_ home: Wild.Home) -> Bool {
        guard case .day(let day) = home else { return false }
        return stock?.pages.first { $0.day == day }?.closed ?? false
    }

    /// 脚能踩到的地方，那一页自己的坐标。左右整只都在画面里，不探头到隔壁那天去；`heading` 是朝哪边，横着站的占得宽，
    /// 还不知道会朝哪边站（挑地方的时候）就不给，按差不多横着算。
    /// 上面留出身子和头的高。
    private func room(_ home: Wild.Home, size: Double, heading: Double? = nil) -> CGRect {
        guard let layout else { return .zero }
        // 朝着人站，从正中到两边是 18；侧着站，头那边伸出去 35，尾巴那边 23。头还会往两边转，耳朵也要留在画面里。
        let c = heading.map { cos($0) } ?? 1
        let left = max(18, heading == nil ? 30 : c < 0 ? -35 * c : 23 * c) * size + 2, right = max(18, heading == nil ? 30 : c > 0 ? 35 * c : -23 * c) * size + 2
        let wide = max(layout.size.width - left - right, 40)
        if home == .store {
            // 存放处里只在空着的那一块，抬起头来也不挡着上面的字。
            let top = layout.clear.minY + 42 * size
            return CGRect(x: left, y: top, width: wide, height: max(min(layout.clear.maxY, layout.size.height - 20) - top, 40))
        }
        let page = layout.on(home), top = page.roof + 38 * size
        return CGRect(x: left, y: top, width: wide, height: max(min(page.floor - 6, layout.size.height - 20) - top, 60))
    }

    /// 两只隔多远：前后按屏幕上看的算，不按地上的。前面的挡住后面的太多，看不清，也点不着。
    private static func gap(_ away: SIMD2<Double>) -> Double { simd_length(away * SIMD2(1, 1.1)) }

    /// 每天那一页最底下正中的一丛高草和野花占多大，正中在屏幕底边上。点它是去存放处，羊不去踩。第一次设置时那里是按钮，没有。
    private static let clump = Wild.gate
    private var clump: CGRect? {
        guard let layout, layout.daily.floor >= layout.size.height else { return nil }
        return CGRect(x: (layout.size.width - Self.clump.width) / 2, y: layout.size.height - Self.clump.height / 2, width: Self.clump.width, height: Self.clump.height / 2)
    }

    /// 脚踩在这几块里，身子就压着字、压在按钮底下了。
    /// `standing`：要在那里站住的，多留一截，抬起头来也碰不着。
    private func barred(size: Double, on home: Wild.Home, later: Bool = false, standing: Bool = false) -> [CGRect] {
        guard let page = layout?.on(home) else { return [] }
        /// 身子往左右各伸出去 `side`，往上 34，抬起头来 42。
        func under(_ room: CGRect, side: Double) -> CGRect {
            CGRect(x: room.minX - side * size, y: room.minY - 2 * size, width: room.width + 2 * side * size, height: room.height + (standing ? 44 : 36) * size)
        }
        return [under(page.words, side: 5)] + (page.signs + (later ? page.later : [])).map { under($0, side: 21) }
            + (home == .day(Wild.trial) ? [] : clump.map { [under($0, side: 12)] } ?? [])
    }

    private func clear(_ spot: SIMD2<Double>, size: Double, on home: Wild.Home) -> Bool {
        let point = CGPoint(x: spot.x, y: spot.y)
        return !barred(size: size, on: home).contains { $0.contains(point) }
    }

    /// 挑一个空一点的地方：随便挑几处，取离别的羊、和它们要去的地方最远的。
    private func spot(in home: Wild.Home, size: Double, for mine: Int? = nil, tries wanted: Int? = nil) -> SIMD2<Double> {
        let room = room(home, size: size), bars = home == .store ? [] : barred(size: size, on: home, standing: true)
        // 过一会儿会出来按钮的地方（刚花完时那一排标签）也去，少去一点，到时候要让开的才不多。
        let later = home == .store ? [] : barred(size: size, on: home, later: true, standing: true).dropFirst(bars.count)
        var best = SIMD2(Double(room.midX), Double(room.midY)), most = -Double.infinity, tries = 0
        // 羊多才多挑几处，分得开；只有几只时挑得太多，就总在几个角上来回，中间没有羊去。
        let enough = wanted ?? (home != .store && (stock?.pages.first { .day($0.day) == home }?.count ?? 0) > 6 ? 12 : 6)
        for _ in 0..<60 where tries < enough {
            let spot = SIMD2(dice.between(room.minX, room.maxX), dice.between(room.minY, room.maxY))
            guard !bars.contains(where: { $0.contains(CGPoint(x: spot.x, y: spot.y)) }) else { continue }
            tries += 1
            var near = 400.0
            for other in flock.indices where other != mine && flock[other].home == home && flock[other].alive {
                near = min(near, Self.gap(flock[other].at - spot), Self.gap(flock[other].goal - spot) * 1.2)
            }
            if let mine {
                // 别老在原地打转；要从字旁边绕过去的，少去。
                near = min(near, simd_distance(flock[mine].at, spot) * 1.1)
                if let words = bars.first, Wild.crosses(words, flock[mine].at, spot) { near *= 0.75 }
            }
            if later.contains(where: { $0.contains(CGPoint(x: spot.x, y: spot.y)) }) { near *= 0.7 }
            if near > most { (best, most) = (spot, near) }
        }
        return best
    }

    /// 正踩在字、按钮底下：最近的哪里是空的。几块挨着时一起看，不会从这块底下让到那块底下；别的羊正站着、正要去的，让给它。
    private func exit(_ index: Int, _ one: Ewe, _ bars: [CGRect]) -> SIMD2<Double> {
        let room = room(one.home, size: one.size)
        let others = flock.indices.filter { $0 != index && flock[$0].home == one.home && flock[$0].alive }.flatMap { other in
            let mate = flock[other], drift = Ewe.screen(mate.ahead) * mate.speed * mate.size
            // 正往那边走着的，过一两秒就在那里了。
            return mate.leaving ? [mate.goal] : [mate.at, mate.at + drift, mate.at + drift * 2, mate.goal]
        }
        var best = one.goal, least = Double.infinity
        for x in stride(from: Double(room.minX), through: Double(room.maxX), by: 8) {
            for y in stride(from: Double(room.minY), through: Double(room.maxY), by: 8) {
                let spot = SIMD2(x, y), far = simd_distance(spot, one.at)
                // 离边上再远几点：两块中间的一条细缝站不住，一步就又踩进去了。
                guard far < least, !bars.contains(where: { $0.insetBy(dx: -5, dy: -5).contains(CGPoint(x: x, y: y)) }) else { continue }
                let taken = others.contains { Self.gap($0 - spot) < 34 * one.size }
                if far + (taken ? 90 : 0) < least { (best, least) = (spot, far + (taken ? 90 : 0)) }
            }
        }
        return best
    }

    /// 刚打开时那天的几只站在哪：散开，头各朝各的。每次都一样。
    private func spots(_ count: Int, on day: Day, size: Double) -> [(at: SIMD2<Double>, heading: Double)] {
        var dice = Dice(state: UInt64(bitPattern: Int64(day.number)) &* 31 &+ UInt64(max(count, 0)))
        let home = Wild.Home.day(day), room = room(home, size: size), bars = barred(size: size, on: home, later: true, standing: true)
        var found: [(at: SIMD2<Double>, heading: Double)] = []
        for _ in 0..<max(count, 0) {
            var best = SIMD2(Double(room.midX), Double(room.midY)), most = -Double.infinity
            for _ in 0..<60 {
                let spot = SIMD2(dice.between(room.minX, room.maxX), dice.between(room.minY, room.maxY))
                // 高矮叠着看，上下要隔得开一点。
                var near = found.map { simd_length(($0.at - spot) * SIMD2(1, 1.25)) }.min() ?? 300
                if bars.contains(where: { $0.contains(CGPoint(x: spot.x, y: spot.y)) }) { near *= 0.05 }
                // 夹在字和按钮中间，朝哪边头都伸到字上去的，也不要。
                if near > most, [0, .pi].allSatisfy({ pokes(spot, $0, size: size, on: home) }) { near *= 0.05 }
                if near > most { (best, most) = (spot, near) }
            }
            found.append((best, stance(at: best, in: home, size: size, &dice)))
        }
        return found
    }

    /// 站住不动时朝哪边：侧着的多，看得见脸；大致朝着页面里面，不会一动就冲着边去。头要是伸到字、按钮上，换一边斜，还不行就掉个头。
    private func stance(at spot: SIMD2<Double>, in home: Wild.Home, size: Double, _ dice: inout Dice) -> Double {
        let right = dice.next() < (spot.x < Double(layout?.size.width ?? 0) / 2 ? 0.8 : 0.2), lean = dice.between(-0.7, 0.7)
        let ways = [right, !right].flatMap { side in [lean, -lean, 0].map { (side ? 0 : .pi) + $0 } }
        return ways.first { home == .store || !pokes(spot, $0, size: size, on: home) } ?? ways[0]
    }

    /// 脚都站在外面，头还往前伸出去一截，会不会挨着字、按钮。低着头、抬着头都算。
    private func pokes(_ spot: SIMD2<Double>, _ heading: Double, size: Double, on home: Wild.Home) -> Bool {
        guard let page = layout?.on(home) else { return false }
        let face = spot + Ewe.screen(SIMD2(cos(heading), sin(heading))) * 26 * size
        return ([page.words] + page.signs + page.later).contains { room in
            let near = room.insetBy(dx: -9 * size, dy: -9 * size)
            return [2.0, 22].contains { near.contains(CGPoint(x: face.x, y: face.y - $0 * size)) }
        }
    }

    /// 去 `goal` 的路上先往哪走：字挡在中间，从左右两边近的那边绕，先到它的角上。
    private func waypoint(_ one: Ewe) -> SIMD2<Double> {
        guard case .day = one.home, one.act == .roam, let words = barred(size: one.size, on: one.home).first, Wild.crosses(words.insetBy(dx: 1, dy: 1), one.at, one.goal) else { return one.goal }
        let room = room(one.home, size: one.size), below = one.goal.y > one.at.y
        var best = one.goal, least = Double.infinity
        for left in [true, false] {
            let x = left ? max(Double(words.minX) - 6, Double(room.minX)) : min(Double(words.maxX) + 6, Double(room.maxX))
            // 那一边有按钮挡着，过不去。
            let blocked = barred(size: one.size, on: one.home).dropFirst().contains { $0.intersects(CGRect(x: x - 1, y: words.minY, width: 2, height: words.height)) }
            let near = SIMD2(x, Double(below ? words.minY : words.maxY) + (below ? -4 : 4)), far = SIMD2(x, Double(below ? words.maxY : words.minY) + (below ? 4 : -4))
            let direct = !Wild.crosses(words.insetBy(dx: 1, dy: 1), one.at, far), first = direct ? far : near
            let long = simd_distance(one.at, first) + (direct ? 0 : simd_distance(near, far)) + simd_distance(far, one.goal) + (blocked ? 5000 : 0)
            if long < least { (best, least) = (first, long) }
        }
        return best
    }

    // MARK: 往前走

    /// 手机刚一歪，存下的羊往低的那边小跑过去；使劲一晃，吓得蹦起来乱跑。
    public func feel(pull: CGVector, shake: CGVector, over elapsed: Double) {
        guard !still else { return }
        sense.read(pull: SIMD2(Double(pull.dx), Double(pull.dy)), shake: SIMD2(Double(shake.dx), Double(shake.dy)), over: elapsed)
        guard simd_length(sense.kick) > 0.75 else { return }
        for index in flock.indices where flock[index].home == .store && flock[index].startle == nil && flock[index].fright < 0.25 {
            flock[index].startle = dice.between(0, 0.16)
            flock[index].flee = atan2(-sense.kick.y, sense.kick.x) + dice.between(-1.3, 1.3)
        }
    }

    public func rest() { sense = Sense() }

    public func advance(to now: Double) {
        let elapsed = clock.map { min(max(now - $0, 0), 0.1) } ?? 0
        clock = now
        guard layout != nil, let stock else { return }
        // 天慢慢亮、慢慢暗。
        for page in stock.pages {
            let want: Double = page.closed ? 1 : 0, now = dusk[page.day] ?? want
            dusk[page.day] = abs(want - now) < 0.004 ? want : now + (want - now) * (1 - exp(-elapsed / 0.55))
        }
        guard !still else {
            fadeStill(over: elapsed)
            return
        }
        time += elapsed
        rings.removeAll { time - $0.born > 2.4 }
        for _ in 0..<beat.steps(of: Self.step, over: elapsed) {
            // 看不见的那一页不用算，正在跑过去的除外。
            let seen = Set(flock.map(\.home)).filter(sees)
            for index in flock.indices where seen.contains(flock[index].home) || flock[index].act != .roam && flock[index].act != .gone {
                // 排着队跑掉的，轮到它了。
                if flock[index].act == .bolt, (0..<Self.step).contains(flock[index].age + Self.step) { bolt(index) }
                move(index)
            }
        }
    }

    public var fading: Bool {
        still && (flock.contains { $0.seen != ($0.act == .gone ? 0 : 1) } || stock?.pages.contains { dusk[$0.day] != ($0.closed ? 1 : 0) } == true)
    }

    /// 减弱动态效果时，花掉的淡出，放回的淡入，别的都不动。
    private func fadeStill(over elapsed: Double) {
        for index in flock.indices {
            let want: Double = flock[index].act == .gone ? 0 : 1
            flock[index].seen += (want - flock[index].seen) * min(elapsed / 0.12, 1)
            if abs(want - flock[index].seen) < 0.01 { flock[index].seen = want }
        }
        flock.removeAll { $0.act == .gone && $0.tag == nil && $0.seen == 0 }
    }

    private func move(_ index: Int) {
        let h = Self.step
        var one = flock[index]
        defer { flock[index] = one }
        guard one.act != .gone else { return }
        one.age += h
        var will = Ewe.Will(way: one.heading)
        // 份数变了，留下的慢慢变大、变小。
        if one.home != .store, one.act == .roam || one.act == .back { one.size += (whole(one) - one.size) * min(h / 0.30, 1) }
        switch one.act {
        case .gone: return
        case .bolt where one.age >= 0: bolting(&one, &will)
        // 还没轮到它进来。
        case .back where one.age < 0: return
        case .back:
            let far = Ewe.ground(one.den - one.at) / one.size, away = simd_length(far)
            will.way = away > 4 ? atan2(far.y, far.x) : one.heading
            will.pace = min(230, 26 + away * 3.2) * Self.facing(one, will.way)
            will.agile = 9
            will.hurry = 0.12
            will.brake = 0.07
            if away < 9 || one.age > 3 {
                one.act = .roam
                begin(&one, .look)
                (one.wagging, one.shake) = (1.6, 0.5)
            }
        case .rush where one.age >= 0:
            let far = Ewe.ground(one.goal - one.at) / one.size, away = simd_length(far)
            will.way = away > 2 ? atan2(far.y, far.x) : one.heading
            let facing = Self.facing(one, will.way)
            if one.hops > 0, facing > 0.4 {
                one.hops = 0
                one.speed = max(one.speed, 170)
                one.leap(6)
            }
            will.pace = min(1500 / one.size, max(away * 2.7, 40)) * facing
            will.agile = 14
            will.hurry = 0.18
            // 快到了要刹得住，不然冲过头几十点，停到按钮底下。
            will.brake = 0.07
            // 存放处里画得小。变小变大都在存放处那一段里：在今天这一页上就越跑越小，看着像变成了小羊羔。
            let whole = whole(one), deep = one.home == .store ? one.at.y : .infinity
            if deep > -10 { one.size += (whole - one.size) * min(h / (one.home == .store ? 0.30 : 0.16), 1) }
            if away < 12 || one.age > 2.6 {
                one.act = .roam
                one.size = whole
                begin(&one, dice.next() < 0.5 ? .walk : .look)
            }
        case .roam, .rush, .bolt: roam(index, &one, &will)
        }
        if one.home == .store, one.act == .roam {
            startled(&one, &will)
            // 存下的多了少了，慢慢变小变大。
            one.size += (whole(one) - one.size) * min(h / 0.6, 1)
        }
        if one.act == .roam, held.contains(one.tag?.slot ?? -1), view.focuses(one.home) {
            // 手指按着：停下来，缩一缩身子，转过脸来看着你。
            will = Ewe.Will(way: one.heading, pace: 0, agile: 1, hurry: 0.06, nod: -0.25, lying: 0.16, quick: 13)
            will.turn = min(max(Ewe.turn(from: one.heading, to: -.pi / 2), -1.2), 1.2)
        }
        one.go(will, over: h, time: time, dice: &dice)
        if one.act == .roam, !calm {
            one.at += apart(index, one) * h
            one.at = fenced(one.at, in: room(one.home, size: one.size, heading: one.heading), size: one.size)
        }
    }

    /// 要去的那边在正前面几成。先转过来再撒开腿跑；一边跑一边转，要兜个大圈。
    private static func facing(_ one: Ewe, _ way: Double) -> Double {
        let ahead = max(cos(Ewe.turn(from: one.heading, to: way)), 0)
        return 0.05 + 0.95 * ahead * ahead
    }

    /// 花掉的那只：蹲一下，一跃，撒开腿跑，出了画面就不见了。
    private func bolting(_ one: inout Ewe, _ will: inout Ewe.Will) {
        guard let layout else { return }
        will.way = one.flee
        will.agile = 8
        if one.age < 0.10 {
            will.lying = 0.42
            will.pace = one.speed
            will.nod = 0.1
            return
        }
        if one.hops > 0 {
            one.hops = 0
            one.speed = max(one.speed, 95)
            one.leap(23)
        }
        will.pace = 235
        will.hurry = 0.16
        will.nod = -0.15
        let x = one.at.x + origin(one.home).x, far = 32 * one.size
        if x < -far || x > Double(layout.size.width) + far || one.age > 3.2 || !sees(one.home) { (one.act, one.seen) = (.gone, 0) }
    }

    /// 平时：走一段，停下来吃几口，张望一下，偶尔撒个欢。总有一多半在走。
    private func roam(_ index: Int, _ one: inout Ewe, _ will: inout Ewe.Will) {
        let h = Self.step, asleep = closed(one.home), beat = time + one.odd * 20
        one.left -= h
        if one.home != .store, one.act == .roam, !calm, one.mood != .nap {
            // 按钮刚出来，正在底下：在做什么都放下，小跑着让到最近的空地方。走路时擦到一点边不算，慢慢就绕开了。
            let bars = barred(size: one.size, on: one.home), here = CGPoint(x: one.at.x, y: one.at.y)
            one.rethink -= h
            if one.leaving ? (simd_distance(one.goal, one.at) < 6 || one.rethink <= 0) && bars.contains(where: { $0.contains(here) }) : bars.contains(where: { $0.insetBy(dx: 3, dy: 3).contains(here) }) {
                if one.mood != .walk { begin(&one, .walk) }
                one.goal = exit(index, one, bars)
                // 那边刚好有别的羊走过来，挤不进去：过一秒再挑一处，不在字底下干等着绕圈。
                (one.leaving, one.glance, one.rethink) = (true, 0, 1)
            } else if one.leaving, !bars.contains(where: { $0.contains(here) }) {
                one.leaving = false
            }
        }
        switch one.mood {
        case .walk:
            if one.leaving {
                one.left = max(one.left, 1)
            } else if one.act == .roam, one.left <= 0 || simd_distance(one.goal, one.at) < 8 * one.size {
                // 排着队等着往那边跑的（`rush`），要去哪已经定了。
                next(&one, index, asleep: asleep)
                one.goal = spot(in: one.home, size: one.size, for: index)
            }
            one.glance -= h
            if one.glance <= 0 {
                let way = Ewe.ground((one.leaving ? one.goal : waypoint(one)) - one.at)
                one.course = course(index, one, toward: atan2(way.y, way.x), leaving: one.leaving)
                one.glance = one.leaving ? 0.05 : dice.between(0.12, 0.2)
                one.crowd = crowd(index, one)
            }
            will.way = one.course
            if one.leaving {
                (will.agile, will.hurry, will.brake) = (5.5, 0.12, 0.08)
                // 空地在背后，先转过来，再跑过去。
                let far = Ewe.ground(one.goal - one.at)
                will.pace = min(80, 20 + simd_length(far) / one.size * 3) * max(Self.facing(one, atan2(far.y, far.x)), 0.3)
            } else {
                (will.agile, will.pace) = (1.5, one.cruise * (asleep ? 0.75 : 1) * (1 - 0.6 * one.crowd))
            }
            // 边走边东看西看。
            will.turn = 0.30 * sin(beat * 0.9) * sin(beat * 0.37)
            will.nod = 0.08 + 0.10 * sin(beat * 0.53)
            if calm {
                begin(&one, .graze)
                will.pace = 0
            }
        case .graze:
            // 一口一口地扯草；吃几口，往前挪一步，头换一边。
            will.nod = 1 + 0.055 * sin(2 * .pi * 2.7 * beat) * (0.6 + 0.4 * sin(beat * 2.1))
            will.turn = one.lean + 0.07 * sin(2 * .pi * 1.35 * beat)
            if one.nibble < 0, !calm {
                one.lean += Ewe.turn(from: 0, to: dice.between(-0.4, 0.4) - one.lean) * min(h / 0.25, 1)
                will.pace = one.crowd > 0.5 ? 0 : 7.5
                will.way = one.heading + one.lean * 0.5
                will.agile = 0.7
                if one.nibble < -0.55 {
                    one.nibble = dice.between(0.8, 1.9)
                    one.crowd = crowd(index, one)
                }
            }
            if one.left <= 0 { next(&one, index, asleep: asleep) }
        case .look:
            will.nod = -0.18 + 0.022 * sin(2 * .pi * 1.8 * beat)
            will.turn = 0.75 * one.lean * (0.75 + 0.25 * sin(beat * 1.7))
            if one.left <= 0 { next(&one, index, asleep: asleep) }
        case .hop where calm:
            // 蹦一回就往前挪几十点，几回就蹦出屏幕了。
            begin(&one, .graze)
        case .hop:
            will.pace = 30
            will.hurry = 0.12
            will.nod = -0.2
            if !one.aloft {
                if one.hops > 0, one.left < 2.9 {
                    one.hops -= 1
                    one.left = 2.9 + 0.09
                    one.speed = max(one.speed, 30)
                    one.leap(dice.between(5.5, 9.5))
                } else if one.hops <= 0 {
                    begin(&one, .walk)
                }
            }
        case .nap:
            will.lying = 1
            will.nod = 0.50 + 0.03 * sin(beat * 1.5)
            will.turn = 0.55 * one.lean
            will.quick = 3
            if one.peek > 0 {
                (will.nod, will.turn, will.quick) = (-0.05, 0, 9)
            }
            if one.left <= 0 {
                // 天亮了：站起来，抖抖毛。
                begin(&one, .look)
                (one.shake, one.wagging) = (0.75, 1.2)
            }
        }
    }

    /// 这件事做完了，接着做什么。
    private func next(_ one: inout Ewe, _ index: Int, asleep: Bool) {
        let mates = flock.indices.filter { $0 != index && flock[$0].home == one.home && flock[$0].act == .roam }
        if asleep {
            // 天没亮：醒着的走走、吃几口，又去睡；换别的一只起来。
            switch one.mood {
            case .walk: begin(&one, dice.next() < 0.7 ? .graze : .look)
            case .graze where dice.next() < 0.45 && !pokes(one.at, one.heading, size: one.size, on: one.home):
                begin(&one, .nap)
                let asleep = mates.filter { flock[$0].mood == .nap }
                if !asleep.isEmpty { begin(&flock[asleep[Int(dice.next() * Double(asleep.count))]], .look) }
            default: begin(&one, .walk)
            }
            return
        }
        let busy = mates.count { flock[$0].mood == .walk || flock[$0].mood == .hop }
        switch one.mood {
        case .walk:
            // 走着的不到六成了，就接着走；停下来的地方旁边已经有一只，也再走一段，不扎堆。
            if Double(busy) < Double(mates.count + 1) * 0.6 - 0.5, !mates.isEmpty { return begin(&one, .walk) }
            if one.home != .store, mates.contains(where: { Self.gap(flock[$0].at - one.at) < 46 * one.size }) { return begin(&one, .walk) }
            let luck = dice.next()
            begin(&one, luck < 0.60 ? .graze : luck < 0.80 ? .look : one.crowd < 0.2 ? .hop : .graze)
        case .graze: begin(&one, dice.next() < 0.8 ? .walk : .look)
        case .look: begin(&one, dice.next() < 0.82 || one.crowd > 0.2 ? .walk : .hop)
        case .hop, .nap: begin(&one, .walk)
        }
    }

    /// 手机刚一歪，往低的那边小跑；吓着了，蹦起来朝被甩的那边乱跑。
    private func startled(_ one: inout Ewe, _ will: inout Ewe.Will) {
        let h = Self.step, steep = simd_length(sense.downhill)
        if steep > Sense.footing {
            will.way = atan2(-sense.downhill.y, sense.downhill.x) + 0.5 * sin(one.odd * 40)
            // 快到边上就收住脚，到了边上站住：不冲出屏幕，不跑到上面的字里，也不贴着边原地跑。
            will.pace = min(max(will.pace, 24 + 60 * min(steep, 1)), 3 * min(edge(one, will.way).far, edge(one, one.heading).far))
            (will.agile, will.brake) = (4.5, 0.07)
            will.nod = 0
        }
        if let wait = one.startle {
            one.startle = wait <= 0 ? nil : wait - h
            if wait <= 0 { (one.fright, one.hops) = (0.75, 1) }
        }
        guard one.fright > 0 else { return }
        // 前面没路了，掉个头跑。
        let wall = edge(one, one.flee), ahead = edge(one, one.heading).far
        if wall.far < 20 { one.flee = wall.side ? .pi - one.flee : -one.flee }
        if one.hops > 0, !one.aloft {
            one.hops = 0
            one.speed = min(max(one.speed, 50), 3 * ahead)
            one.leap(8)
        }
        will = Ewe.Will(way: one.flee, pace: min(125 * min(one.fright / 0.5, 1), 10 + 4 * ahead), agile: 9, hurry: 0.08, nod: -0.2, quick: 12)
        one.fright = max(one.fright - h, 0)
        if one.fright <= 0, one.mood != .walk { begin(&one, .walk) }
    }

    /// 朝 `way` 一直跑，还有多远到边上（和 `pace` 一样，照它自己的大小算）；先碰到的是不是左右两边。
    private func edge(_ one: Ewe, _ way: Double) -> (far: Double, side: Bool) {
        let room = room(one.home, size: one.size, heading: way), step = Ewe.screen(SIMD2(cos(way), sin(way)))
        let x = step.x > 0 ? Double(room.maxX) - one.at.x : one.at.x - Double(room.minX), y = step.y > 0 ? Double(room.maxY) - one.at.y : one.at.y - Double(room.minY)
        let across = max(x, 0) / max(abs(step.x), 0.01), along = max(y, 0) / max(abs(step.y), 0.01)
        return (min(across, along) / one.size, across < along)
    }

    /// 往 `want`（朝向）那边去，照着它左右各试几个方向，挑往前一两秒里最空的。
    private func course(_ index: Int, _ one: Ewe, toward want: Double, leaving: Bool) -> Double {
        let toward = one.heading + min(max(Ewe.turn(from: one.heading, to: want), -1.5), 1.5), k = one.size
        let bars = one.home == .store ? [] : barred(size: k, on: one.home)
        // 今天的几只地方宽，隔得远一点就开始绕；存放处里挤，挨着了才绕。
        let elbow = one.home == .store ? 1.25 : 1.6
        // 只看到要去的那里为止：那里再过去有什么，不碍事。不然空地就在跟前，也会为了躲空地后面的羊、字，在旁边兜圈子。
        let far = simd_length(Ewe.ground(one.goal - one.at)) / k
        var best = toward, least = Double.infinity
        for step in -5...5 {
            let way = toward + Double(step) * 0.28, ahead = Ewe.screen(SIMD2(cos(way), sin(way))) * k
            var cost = abs(Double(step)) * 0.11
            for later in [0.7, 2.0] {
                let reach = Ewe.half + max(one.speed, 10) * later, there = one.at + ahead * min(reach, far), here = leaving ? there : one.at + ahead * reach
                for other in flock.indices where other != index && flock[other].home == one.home && flock[other].alive {
                    let mate = flock[other], drift = Ewe.screen(mate.ahead) * (mate.speed * mate.size * later), clear = Ewe.girth * (k + mate.size) * elbow
                    guard simd_distance(here, mate.at + drift) < clear * 2 else { continue }
                    let ends = mate.ends
                    for spot in [ends.front, ends.rear] {
                        let far = Self.gap(here - spot - drift)
                        if far < clear { cost += (1 - far / clear) * 1.6 }
                    }
                }
                let room = self.room(one.home, size: k, heading: way)
                let out = max(Double(room.minX) - here.x, here.x - Double(room.maxX), 0) + max(Double(room.minY) - here.y, here.y - Double(room.maxY), 0) / Ewe.slant
                cost += out / (11 * k)
                if !leaving, bars.contains(where: { $0.contains(CGPoint(x: there.x, y: there.y)) }) { cost += 1.6 }
            }
            if cost < least { (best, least) = (way, cost) }
        }
        return best
    }

    /// 正前面堵不堵，0 到 1：堵着就慢下来，让前面的先过去。
    private func crowd(_ index: Int, _ one: Ewe) -> Double {
        var most = 0.0
        let here = one.at + Ewe.screen(one.ahead) * ((Ewe.half + 12 + one.speed * 0.5) * one.size)
        for other in flock.indices where other != index && flock[other].home == one.home && flock[other].alive {
            let mate = flock[other], ends = mate.ends, clear = Ewe.girth * (one.size + mate.size) * 0.85
            for spot in [ends.front, mate.at, ends.rear] { most = max(most, 1 - Self.gap(here - spot) / clear) }
        }
        return min(most * 1.6, 1)
    }

    /// 身子挨着了：互相让开，每秒几点。
    private func apart(_ index: Int, _ one: Ewe) -> SIMD2<Double> {
        var push = SIMD2<Double>.zero
        let mine = one.ends
        for other in flock.indices where other != index && flock[other].home == one.home && flock[other].act == .roam {
            let mate = flock[other], touch = Ewe.girth * (one.size + mate.size) * 0.95
            guard simd_distance(one.at, mate.at) < touch * 2 else { continue }
            let theirs = mate.ends
            for a in [mine.front, mine.rear] {
                for b in [theirs.front, theirs.rear] {
                    let away = a - b, far = Self.gap(away)
                    if far < touch, far > 0.01 { push += away / far * (1 - far / touch) }
                }
            }
        }
        // 趴着睡的挪得慢。
        return push * one.size * (one.mood == .nap ? 5 : 30)
    }

    /// 脚拦在里面，只慢慢推回来，不会一下子跳：在边上一转身，占的地方忽然宽了，也只是一步步挪开。
    private func fenced(_ at: SIMD2<Double>, in room: CGRect, size: Double) -> SIMD2<Double> {
        let inside = SIMD2(min(max(at.x, Double(room.minX)), Double(room.maxX)), min(max(at.y, Double(room.minY)), Double(room.maxY)))
        let back = (inside - at) * 0.14, far = simd_length(back), most = 40 * size * Self.step
        return at + (far > most ? back * (most / far) : back)
    }

    /// 在它住的那一页上该多大。
    private func whole(_ one: Ewe) -> Double {
        guard let layout else { return one.size }
        guard case .day(let day) = one.home else { return Self.kept(stock?.stored ?? 0, in: layout.size) }
        return Self.size(of: stock?.pages.first { $0.day == day }?.count ?? 6, in: layout.size)
    }

    // MARK: 给画的那边

    /// 这一刻镜头里看到的。
    public var shot: MeadowPaint.Shot {
        let size = layout?.size ?? .zero, wide = Double(size.width), high = Double(size.height), view = view
        let sheep = flock.compactMap { one -> MeadowPaint.Sheep? in
            let at = one.at + view.origin(one.home), far = 40 * one.size, seen = one.seen * view.shown(one.home)
            guard seen > 0.004, at.x > -far, at.x < wide + far, at.y > -far * 0.3, at.y < high + far * 1.6 else { return nil }
            return one.drawn(at: at, seen: seen, time: time)
        }
        let circles = rings.map { ring in
            let at = ring.at + view.origin(ring.home)
            return MeadowPaint.Ring(at: SIMD2(Float(at.x), Float(at.y)), age: Float(time - ring.born), force: Float(ring.force))
        }
        // 往前往后没摆出来的日子，和挨着的那天一样黑。
        let first = lens.along.rounded(.down), known = dusk.keys.filter { $0 != Wild.trial }.sorted()
        func dark(_ number: Int) -> Float {
            guard let low = known.first, let last = known.last else { return 0 }
            return Float(dusk[low + min(max(number - low.number, 0), last - low)] ?? 0)
        }
        return MeadowPaint.Shot(size: size, scroll: view.scroll(from: epoch ?? lens.along), words: layout?.daily.words ?? .zero, clear: layout?.clear ?? .zero, signs: layout?.daily.plain ?? [],
                                dusk: SIMD2(dark(Int(first)), dark(Int(first) + 1)), turned: lens.along - first,
                                first: (first - lens.along - (lens.flat ? 0 : lens.aside)) * wide, fold: lens.flat ? lens.rise : nil,
                                time: time, night: night, clump: clump != nil, aside: lens.aside, sheep: sheep.sorted { $0.at.y < $1.at.y }, rings: circles)
    }

    public func painter(on device: MTLDevice) async -> ((MTLTexture) -> MTLCommandBuffer?)? {
        guard let paint = await MeadowPaint.make(device) else { return nil }
        return { [weak self] target in self.flatMap { paint.draw($0.shot, to: target) } }
    }
}
