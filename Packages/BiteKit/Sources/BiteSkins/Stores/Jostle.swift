import BiteCore
import CoreGraphics
import Foundation
import Observation
import simd

/// 存放处里的东西跟着手机动。
///
/// 玻璃罐：斜过来，里面的东西往低处滚；倒过来，落到罐口那头；摇一摇，在罐子里撞来撞去。停稳了就不再算。
/// 一开始就是码好的那一堆（`Heap.places`）。竖着拿手机时它本来就停得稳，打开存放处那一下什么都不会动。
/// 装的东西变了（新一天收进来几份、换了皮肤），下次打开存放处时重新码好；没变就接着上次停下的样子。
///
/// 羊圈：羊不滚，是走（`Flock`）。新一天进来几只，原来的还在它们走到的地方，新来的站在码好的位置上。
/// 池塘：鱼一直在游（`Shoal`），看久了歇下来。新来的几条也一样。
/// 保险柜里的不动。
///
/// 什么时候读手机、读到的怎么换算，在 App 里（`Tilt`）。
@MainActor @Observable
public final class Jostle {
    /// 一份画在哪、转了几度，存放处自己的坐标。后面几样只有羊用，最后一样只有鱼用。
    struct Pose: Equatable {
        var center: CGPoint
        var turn: Double
        /// 身子离地多高（走路一颠一颠、吓得一蹦），影子还在地上。
        var hop: CGFloat = 0
        /// 转过身了，画朝另一边的那张照片。
        var flipped = false
        /// 转身转到一半时横着收窄，没在转是 1。
        var squash: CGFloat = 1
        /// 谁画在前面，大的在前。
        var depth: Double = 0
        /// 尾巴摆到哪了，身子弯了多少。鱼头朝哪边就是 `turn`。
        var stroke = Stroke.rest
    }

    /// 一份现在的样子，各记各的：哪一份动了，只有画它的那一处跟着重算。羊圈里常常只有一只在走。
    @MainActor @Observable final class Spot {
        var pose: Pose

        init(_ pose: Pose) {
            self.pose = pose
        }
    }

    /// 装的是哪种皮肤的几份。
    struct Contents: Equatable {
        var skin: SkinID
        var count: Int
    }

    /// 现在装的是什么。和罐子画的不一样时，罐子照常按码好的样子画。
    private(set) var contents: Contents?
    private var spots: [Spot] = []
    /// 每一份被前面的挡住多少光，暗几档。滚动的时候隔一会儿重算一次。
    private var dims: [Int] = []
    /// 都停稳了。手机不再动，就不用一帧一帧地算。
    public private(set) var resting = true

    @ObservationIgnored private var tumble: Tumble?
    @ObservationIgnored private var flock: Flock?
    @ObservationIgnored private var shoal: Shoal?
    /// 每一份画的时候往下错开多少（码放时错开的，前后看起来才不在一个平面上），在前面还是后面。
    @ObservationIgnored private var lifts: [CGFloat] = []
    @ObservationIgnored private var depths: [Double] = []
    /// 上一次算到了哪个时刻，还剩多少不够一小步的时间留到下次。
    @ObservationIgnored private var clock: Double?
    @ObservationIgnored private var spare = 0.0
    /// 已经有多久几乎没动了，离上次重算明暗过了多久。
    @ObservationIgnored private var still = 0.0
    @ObservationIgnored private var unshaded = 0.0
    /// 停稳那时手机是什么样子。之后没怎么变就接着停着。还没有的话，下一次手机差不多竖着就算是。
    @ObservationIgnored private var calm: Feeling?
    /// 羊站住那时地往哪边低。
    @ObservationIgnored private var slope = SIMD2<Double>.zero

    public init() {}

    /// 停稳了，不再跟着手机的时候什么都不用再算：玻璃罐要是竖着停的（或者还没动过），羊圈里的都站住了，池塘里的都停下了。
    public var settled: Bool {
        guard resting else { return false }
        guard flock == nil, shoal == nil, let calm else { return true }
        return calm.near(Feeling(pull: CGVector(dx: 0, dy: 1), press: 0))
    }

    /// 装上这种皮肤的 `count` 份（装满了就只装得下那么多），打开存放处时叫。
    /// 和现在装的一样就接着刚才的样子；停着的话，这会儿手机差不多竖着拿就不用醒（见 `step`）。
    /// 玻璃罐里的东西会滚，羊圈里的羊会走，池塘里的鱼会游，保险柜里的不动。
    public func fill(_ skin: any Skin, count: Int) {
        switch skin.store {
        case .jar: fillJar(skin, count: count)
        case .pen: fillPen(skin, count: count)
        case .pond: fillPond(skin, count: count)
        case .safe: return
        }
    }

    /// 不看存放处了。羊停下来站住，鱼慢慢停下；玻璃罐照旧，接着叫 `step`，照竖着拿的样子落稳。
    public func leave() {
        flock?.leave()
        shoal?.leave()
    }

    /// 一秒算几次就够顺：玻璃罐里的东西滚得快，要跟着屏幕刷新；羊走得慢、鱼游得慢，60 次就看不出差别，省一半电。
    public var pace: Double { tumble == nil ? 60 : 120 }

    private func fillJar(_ skin: any Skin, count: Int) {
        let count = min(max(count, 0), Heap.capacity(.jar))
        let next = Contents(skin: skin.id, count: count)
        guard next != contents else {
            // 上次是竖着停下的，那这会儿差不多竖着拿也停得住。
            if settled { calm = nil }
            return
        }
        let room = Room.jar(for: skin)
        let places = Heap.places(count, of: skin)
        tumble = Tumble(beads: places.map { Tumble.Bead(at: SIMD2(Double($0.rest.x), Double($0.rest.y)), angle: $0.turn * .pi / 180) },
                        room: room, radius: Double(Heap.gap) / 2, feel: skin.feel)
        flock = nil
        shoal = nil
        lifts = places.map(\.lift)
        depths = places.map(\.depth)
        spots = places.map { Spot(Pose(center: $0.center, turn: $0.turn)) }
        dims = places.map(\.dim)
        contents = next
        resting = true
        calm = nil
        clock = nil
        spare = 0
        still = 0
    }

    private func fillPen(_ skin: any Skin, count: Int) {
        let count = min(max(count, 0), Heap.capacity(.pen))
        let next = Contents(skin: skin.id, count: count)
        let places = Heap.places(count, of: skin)
        if flock != nil, contents?.skin == skin.id {
            if next != contents {
                // 新一天又进来几只：原来的还在它们走到的地方，新来的站在码好的位置上，挤着了自己会让开。
                flock!.herd(places)
                spots = spots.prefix(count) + (spots.count..<count).map { Spot(flock!.pose($0)) }
                contents = next
                resting = false
            }
        } else {
            flock = Flock(places: places)
            tumble = nil
            shoal = nil
            spots = (0..<count).map { Spot(flock!.pose($0)) }
            dims = []
            contents = next
            resting = true
        }
        flock!.look()
        clock = nil
        spare = 0
        still = 0
    }

    private func fillPond(_ skin: any Skin, count: Int) {
        let count = min(max(count, 0), Heap.capacity(.pond))
        let next = Contents(skin: skin.id, count: count)
        let places = Heap.places(count, of: skin)
        if shoal != nil, contents?.skin == skin.id {
            if next != contents {
                shoal!.herd(places)
                spots = spots.prefix(count) + (spots.count..<count).map { Spot(shoal!.pose($0)) }
                contents = next
            }
        } else {
            shoal = Shoal(places: places)
            tumble = nil
            flock = nil
            spots = (0..<count).map { Spot(shoal!.pose($0)) }
            dims = []
            contents = next
        }
        shoal!.look()
        resting = true
        clock = nil
        spare = 0
        still = 0
    }

    /// 往前算到 `time` 秒（一直往前走的时刻，比如屏幕这一帧显示的时刻）。
    /// `pull`：罐子里的东西觉得往哪边重，单位是 g，存放处自己的坐标（往右、往下为正）：竖着拿手机是 (0, 1)，倒过来是 (0, -1)，
    /// 手机自己晃的那一下也算在里面，最多算 5 g。`press`：压在罐子前后壁上的那一份，手机屏幕朝上平放时是 1，竖着拿是 0，
    /// 屏幕朝下是负的。玻璃罐只看压得多紧；羊圈的地是斜着看的，要分得清手机是往后仰还是往前扣。
    /// `shake`：`pull` 里手机自己晃的那一下。玻璃罐不用分开；羊圈要分开，斜是斜，晃是晃。
    public func step(to time: Double, pull: CGVector, press: Double, shake: CGVector = .zero) {
        if flock != nil { return herd(to: time, pull: pull, press: press, shake: shake) }
        if shoal != nil { return swim(to: time, pull: pull, press: press, shake: shake) }
        guard tumble != nil else { return }
        let feeling = Feeling(pull: pull, press: press), last = clock
        clock = time
        if resting {
            // 码好的一堆，手机差不多竖着拿的时候本来就停得稳。真去算的话，一层压一层会往下沉零点几个点，一打开存放处就动一下。
            if calm == nil, feeling.holds(tumble!.feel) { calm = feeling }
            if let calm, feeling.near(calm) { return }
            resting = false
            still = 0
            spare = 0
        }
        guard let last else { return }
        let elapsed = min(max(time - last, 0), 0.05)
        spare += elapsed
        while spare >= Tumble.step {
            tumble!.advance(pull: feeling.force, press: feeling.press)
            spare -= Tumble.step
        }
        for (index, (bead, lift)) in zip(tumble!.beads, lifts).enumerated() {
            show(index, Pose(center: CGPoint(x: bead.at.x, y: bead.at.y + lift), turn: bead.angle * 180 / .pi))
        }
        still = tumble!.quiet ? still + elapsed : 0
        unshaded += elapsed
        if still >= 0.3 {
            tumble!.halt()
            resting = true
            calm = feeling
            shade()
        } else if unshaded >= 0.25 {
            shade()
        }
    }

    /// 羊圈：每一帧先看手机，想一想有没有吓着、该不该有一只自己走；站着的时候，地斜的样子没变、也没有新的动静，就什么都不算。
    private func herd(to time: Double, pull: CGVector, press: Double, shake: CGVector) {
        let last = clock
        clock = time
        let elapsed = last.map { min(max(time - $0, 0), 0.05) } ?? 0
        let (downhill, kick) = flock!.sense(pull: SIMD2(Double(pull.dx), Double(pull.dy)), press: press,
                                            shake: SIMD2(Double(shake.dx), Double(shake.dy)), over: elapsed)
        let stirred = flock!.mind(downhill: downhill, kick: kick, over: elapsed)
        if resting {
            let steep = max(simd_length(downhill), simd_length(slope)) > Flock.footing
            guard stirred || steep && simd_length(downhill - slope) > 0.03 else { return }
            resting = false
            still = 0
            spare = 0
        }
        guard last != nil else { return }
        spare += elapsed
        while spare >= Flock.step {
            flock!.advance(downhill: downhill)
            spare -= Flock.step
        }
        for index in spots.indices { show(index, flock!.pose(index)) }
        still = flock!.quiet ? still + elapsed : 0
        if still >= 0.2 {
            flock!.halt()
            resting = true
            slope = downhill
        }
    }

    /// 池塘：每一帧先看手机，想一想谁该换个主意；都歇着、没有新的动静，就什么都不算。
    private func swim(to time: Double, pull: CGVector, press: Double, shake: CGVector) {
        let last = clock
        clock = time
        let elapsed = last.map { min(max(time - $0, 0), 0.05) } ?? 0
        let (downhill, kick) = shoal!.sense(pull: SIMD2(Double(pull.dx), Double(pull.dy)), press: press,
                                            shake: SIMD2(Double(shake.dx), Double(shake.dy)), over: elapsed)
        let stirred = shoal!.mind(downhill: downhill, kick: kick, over: elapsed)
        if resting {
            guard stirred || simd_length(downhill) > Shoal.footing else { return }
            resting = false
            still = 0
            spare = 0
        }
        guard last != nil else { return }
        spare += elapsed
        while spare >= Shoal.step {
            shoal!.advance(downhill: downhill)
            spare -= Shoal.step
        }
        for index in spots.indices { show(index, shoal!.pose(index)) }
        still = shoal!.quiet ? still + elapsed : 0
        if still >= 0.2 {
            shoal!.halt()
            resting = true
        }
    }

    /// 只在变了的时候改，没动的那几份画它的地方不用重算。
    private func show(_ index: Int, _ pose: Pose) {
        if spots[index].pose != pose { spots[index].pose = pose }
    }

    /// 第 `index` 份现在画在哪。装的不是 `contents` 时没有，照码好的样子画。
    /// 羊圈、池塘里只看是不是同一种皮肤：零点结算时新来的几只还没进来，原来的照样在它们走到的地方，新来的落到码好的位置上。
    func pose(_ index: Int, in contents: Contents) -> Pose? {
        guard let mine = self.contents, mine.skin == contents.skin, flock != nil || shoal != nil || mine.count == contents.count,
              spots.indices.contains(index) else { return nil }
        return spots[index].pose
    }

    /// 第 `index` 份现在暗几档。
    func dim(_ index: Int, in contents: Contents) -> Int? {
        guard self.contents == contents, dims.indices.contains(index) else { return nil }
        return dims[index]
    }

    /// 按现在的位置重算每一份被挡住多少光。挪动的时候变一档看不出来，所以不用每一帧都算。
    private func shade() {
        unshaded = 0
        let next = Heap.shading(spots.map(\.pose.center), depths: depths)
        if next != dims { dims = next }
    }

    /// 罐子里的东西觉得往哪边重、压得多紧。
    private struct Feeling {
        var pull: SIMD2<Double>
        var press: Double

        init(pull: CGVector, press: Double) {
            var pull = SIMD2(Double(pull.dx), Double(pull.dy))
            // 甩得再狠，罐子里也就这么几倍重。
            let size = simd_length(pull)
            if size > 5 { pull *= 5 / size }
            self.pull = pull
            // 压在前壁还是后壁都一样。
            self.press = min(abs(press), 1)
        }

        /// 往哪边加速，每秒² 几点。
        var force: SIMD2<Double> { pull * Tumble.gravity }

        /// 和停稳那时比几乎没变：斜的方向差不到两度，也没在晃。
        func near(_ other: Feeling) -> Bool {
            simd_length(pull - other.pull) < 0.03 && abs(press - other.press) < 0.1
        }

        /// 码好的一堆这样拿着也停得住：往旁边斜得不到开始滚的角度，或者平放着、贴着玻璃挡得住。
        func holds(_ feel: Feel) -> Bool {
            pull.y > 0 && abs(pull.x) < pull.y * feel.resistance || simd_length(pull) <= press * feel.glass
        }
    }
}

/// 罐子里的一堆小圆，一小步一小步往前算。每一步先按速度挪，再把挤在一起的推开、把出了罐子的推回来；
/// 推开的同时，摩擦让接触的那一点别滑开：挡得住就一点都不挪，停着的一堆不会慢慢往下淌。
/// 贴着罐壁的那一面，滚着走、滑着走哪样容易就哪样（`Feel.roll`），所以圆的一斜就沿着罐底滚过去；
/// 挤在一堆里的互相卡着，滚不起来，只能硬滑。速度从这一步实际挪了多少算回来，撞得快的再弹回来一点。
/// 转多少只是画出来的：贴着什么走了多远，就像一点不打滑地滚了那么远。
/// 每一步很短（`step`），叠好几层也不会抖，也不会陷进别的里面去。
struct Tumble {
    struct Bead {
        var at: SIMD2<Double>
        var speed = SIMD2<Double>.zero
        /// 转了多少（弧度，屏幕上顺时针为正），每秒转多少。
        var angle: Double
        var spin = 0.0
    }

    /// 一小步多长，秒。
    static let step = 1.0 / 960
    /// 罐子里的 1 g 是每秒² 几点。照屏幕上罐子的大小算真的重力要快得多，一眨眼就落到底；
    /// 这样从罐口落到底不到半秒，和零点结算时落进来的差不多快。
    static let gravity = 2400.0
    /// 撞得比这慢就不弹（每秒几点），停着的东西不会一直轻轻跳。
    static let thud = 40.0
    /// 最快每秒几点。一小步走不到半个身子，不会穿过别的东西或者罐壁。
    static let fastest = 2400.0
    /// 碰着东西时，每一小步转速往该有的那个靠近多少；悬空时每一小步转速剩下多少。
    static let grab = 0.05
    static let coast = 0.9995
    /// 每一小步来回推几遍。压在下面的要来回几遍，才挡得住上面压下来的分量。
    static let passes = 3

    var beads: [Bead]
    let room: Room
    let radius: Double
    let feel: Feel
    /// 看上去转得多足：圆的一点不打滑地滚，越不圆转得越少。
    private let round: Double

    /// 每一小步都要用的几张表，留着不用每次重新分配。
    private var from: [SIMD2<Double>] = []
    private var was: [SIMD2<Double>] = []
    private var touches: [Touch] = []
    /// 这一步里可能碰到的两个。一小步走不远，先挑出来，来回推的时候只看这些。
    private var close: [SIMD2<Int32>] = []
    /// 每一份碰到的地方让它转多快（按推开多深加权的和）、一共多深。
    private var turns: [SIMD2<Double>] = []

    /// 两个碰在一起，或者一个碰到罐壁。
    private struct Touch {
        var a: Int
        /// 另一个是谁，罐壁是 -1。
        var b: Int
        /// 从 b 指向 a，罐壁就是从玻璃指向罐子里面。
        var normal: SIMD2<Double>
        /// 推开了多远。
        var depth: Double
    }

    init(beads: [Bead], room: Room, radius: Double, feel: Feel) {
        self.beads = beads
        self.room = room
        self.radius = radius
        self.feel = feel
        round = min(max(1 - (feel.roll - 2) / 36, 0.3), 1)
    }

    /// 都几乎不动了。
    var quiet: Bool {
        beads.allSatisfy { simd_length_squared($0.speed) < 25 && abs($0.spin) < 0.5 }
    }

    /// 停住：速度、转速都归零，下一次从静止开始。
    mutating func halt() {
        for index in beads.indices {
            beads[index].speed = .zero
            beads[index].spin = 0
        }
    }

    /// 往前走一小步。`pull`：往哪边加速，每秒² 几点；`press`：压在罐子前后壁上的那一份，0 到 1。
    mutating func advance(pull: SIMD2<Double>, press: Double) {
        let h = Self.step, count = beads.count, r = radius
        // 贴着玻璃的摩擦只会让它慢下来，不会让它倒着走。
        let grip = press * Self.gravity * feel.glass * h
        from.removeAll(keepingCapacity: true)
        was.removeAll(keepingCapacity: true)
        touches.removeAll(keepingCapacity: true)
        for index in 0..<count {
            from.append(beads[index].at)
            was.append(beads[index].speed)
            var speed = beads[index].speed + pull * h
            let fast = simd_length(speed)
            if fast > 0 {
                speed *= min(max(fast - grip, 0), Self.fastest) / fast
            }
            beads[index].speed = speed
            beads[index].at += speed * h
        }
        // 挤在一起的推开，两个各让一半；出了罐子的推回来。
        let reach = 2 * r, near = (reach + 2) * (reach + 2)
        close.removeAll(keepingCapacity: true)
        for a in 0..<count {
            for b in (a + 1)..<count where simd_length_squared(beads[a].at - beads[b].at) < near {
                close.append(SIMD2(Int32(a), Int32(b)))
            }
        }
        for _ in 0..<Self.passes {
            for pair in close {
                let a = Int(pair.x), b = Int(pair.y)
                let apart = beads[a].at - beads[b].at, gap = simd_length_squared(apart)
                guard gap < reach * reach else { continue }
                let far = gap.squareRoot()
                let normal = far > 1e-9 ? apart / far : SIMD2(0, -1)
                let depth = reach - far
                beads[a].at += normal * (depth / 2)
                beads[b].at -= normal * (depth / 2)
                touches.append(Touch(a: a, b: b, normal: normal, depth: depth))
                // 这一步里两个在接触的那一点上贴着滑开了多远，挡得住就全挡住，挡不住就挡掉能挡的那么多。
                let tangent = SIMD2(-normal.y, normal.x)
                let slip = simd_dot((beads[a].at - from[a]) - (beads[b].at - from[b]), tangent)
                let held = min(max(-slip, -feel.friction * depth), feel.friction * depth) / 2
                beads[a].at += tangent * held
                beads[b].at -= tangent * held
            }
            // 罐壁不会让开，所以每一遍都放在最后，推完一定在罐子里。
            for index in 0..<count {
                let (distance, outward) = room.edge(beads[index].at)
                guard distance > 0 else { continue }
                beads[index].at -= outward * distance
                let normal = -outward, tangent = SIMD2(-normal.y, normal.x)
                touches.append(Touch(a: index, b: -1, normal: normal, depth: distance))
                let slip = simd_dot(beads[index].at - from[index], tangent)
                beads[index].at += tangent * min(max(-slip, -feel.glass * distance), feel.glass * distance)
            }
        }
        for index in 0..<count {
            beads[index].speed = (beads[index].at - from[index]) / h
        }
        // 撞得快的弹回来一点。来回推了几遍，同一处碰到会记好几次，弹过一次以后再弹也不会变。
        turns.removeAll(keepingCapacity: true)
        turns.append(contentsOf: repeatElement(.zero, count: count))
        for touch in touches {
            let a = touch.a, b = touch.b, pair = b >= 0, normal = touch.normal
            let before = simd_dot(was[a] - (pair ? was[b] : .zero), normal)
            if before < -Self.thud {
                let across = simd_dot(beads[a].speed - (pair ? beads[b].speed : .zero), normal)
                let change = normal * ((-feel.bounce * before - across) * (pair ? 0.5 : 1))
                beads[a].speed += change
                if pair { beads[b].speed -= change }
            }
            // 一点不打滑地滚时，每秒转（贴着接触面走的速度 ÷ 半径）。碰在一起的两个往同一个方向转。
            let rate = simd_dot(beads[a].speed - (pair ? beads[b].speed : .zero), SIMD2(-normal.y, normal.x)) / r
            let weight = SIMD2(rate * touch.depth, touch.depth)
            turns[a] += weight
            if pair { turns[b] += weight }
        }
        for index in 0..<count {
            let turn = turns[index]
            if turn.y > 0 {
                beads[index].spin += (turn.x / turn.y * round - beads[index].spin) * Self.grab
            } else {
                beads[index].spin *= Self.coast
            }
            beads[index].angle += beads[index].spin * h
        }
    }
}

/// 罐子里面，一份的中心能到的地方，存放处自己的坐标，y 往下：两边和底和码放时一样（`Heap.tumbled`），
/// 上面到木塞的下沿，两个肩膀照玻璃罐的照片收成圆的。倒过来的时候堆在肩膀那里，才不会戳到玻璃外面。
struct Room {
    var left: Double
    var right: Double
    var top: Double
    var floor: Double
    /// 罐底两边圆角的半径。
    var bend: Double
    /// 两个肩膀：圆心和半径。肩膀那一块（圆心的左上、右上）里，中心离圆心不能比半径远。
    var shoulders: [(center: SIMD2<Double>, radius: Double)]

    /// 离边多远（在里面是负的），和从里往外的方向。
    func edge(_ point: SIMD2<Double>) -> (distance: Double, outward: SIMD2<Double>) {
        // 两边、上面：直的。
        var worst = (distance: left - point.x, outward: SIMD2<Double>(-1, 0))
        for side in [(distance: point.x - right, outward: SIMD2<Double>(1, 0)), (distance: top - point.y, outward: SIMD2<Double>(0, -1))]
        where side.distance > worst.distance {
            worst = side
        }
        // 罐底：两边是圆角。
        let low = floor - bend, inner = SIMD2(min(max(point.x, left + bend), right - bend), low)
        if point.y > low {
            let away = point - inner, far = simd_length(away)
            if point.x == inner.x {
                if point.y - floor > worst.distance { worst = (point.y - floor, SIMD2(0, 1)) }
            } else if far - bend > worst.distance {
                worst = (far - bend, away / far)
            }
        }
        // 肩膀。
        for shoulder in shoulders {
            let away = point - shoulder.center
            guard away.y < 0, away.x * (shoulder.center.x - (left + right) / 2) > 0 else { continue }
            let far = simd_length(away)
            if far - shoulder.radius > worst.distance { worst = (far - shoulder.radius, away / far) }
        }
        return worst
    }

    @MainActor private static var known: [SkinID: Room] = [:]

    /// 玻璃罐照片里，肩膀外沿那段圆弧的圆心和半径（存放处的坐标），玻璃有多厚。
    static let shoulder = (center: SIMD2(92.5, 139.0), radius: 83.0, glass: 6.0)
    /// 木塞的下沿。
    static let cork = 80.0

    /// 这种皮肤的一份在罐子里，中心能到哪。一份看上去的半径约是 0.4 个 `size`，碰到玻璃里面就停。
    /// 装满时码好的每一份都要在里面，不然打开存放处时会有几份被推开；码好的有几份已经挤到肩膀、木塞后面去了，就放宽到那里。
    /// 每种皮肤只算一次。
    @MainActor static func jar(for skin: any Skin) -> Room {
        if let ready = known[skin.id] { return ready }
        let size = Double(Heap.size(of: skin)), box = Heap.jar
        let side = (Double(box.width) - size * 0.8) / 2, middle = Double(box.midX)
        let full = Heap.places(Heap.capacity(.jar), of: skin).map { SIMD2(Double($0.rest.x), Double($0.rest.y)) }
        let floor = Double(box.maxY) - size * 0.42
        // 木塞稍微压住一点没关系，盖子画在上面。
        let top = min(cork + size * 0.35, full.map(\.y).min() ?? floor)
        var room = Room(left: middle - side, right: middle + side, top: top, floor: floor, bend: Double(Heap.bend), shoulders: [])
        for flip in [1.0, -1.0] {
            let center = SIMD2(middle + (shoulder.center.x - middle) * flip, shoulder.center.y)
            // 至少碰得到两边的罐壁，肩膀和罐壁接得上，不会在那里磕一下。
            var radius = max(shoulder.radius - shoulder.glass - size * 0.4, side - abs(center.x - middle))
            for place in full where place.y < center.y && (place.x - center.x) * flip < 0 {
                radius = max(radius, simd_distance(place, center))
            }
            room.shoulders.append((center, radius))
        }
        known[skin.id] = room
        return room
    }
}
