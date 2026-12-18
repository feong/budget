import CoreGraphics
import Foundation
import simd

/// 羊圈里的羊跟着手机动。羊不会滚，是走：
/// 地斜了，转过身朝低的那边走，一颠一颠，挤到栅栏边就站着；摇一摇，吓得一蹦，往被甩的那边窜几步；
/// 手机拿稳了，隔一会儿有一只自己溜达几步，或者转个身，一次只有一只。
///
/// 草地是从斜上方看的（和照片一样，38°），前后压扁了：横着用画面上的点，前后用地上的点，画的时候乘 `slant`。
/// 一只羊侧着看比前后长，占的地方是个横着的椭圆；挤在一起时把横着的距离缩成 1/`stretch`，椭圆就成了圆，好推开。
struct Flock {
    struct Sheep {
        /// 站在哪：横着是画面上的点，前后是地上的点。
        var at: SIMD2<Double>
        /// 每秒走多少，同样的单位。
        var speed = SIMD2<Double>.zero
        /// 朝右是 1，朝左是 -1。照片双数的朝右，单数的朝左。
        var facing: Double
        /// 转身转到哪了（0…1），转到一半换成朝另一边的照片。
        var turning: Double?
        /// 走了几步：每一步身子颠一下，左右晃一下。
        var stride = 0.0
        /// 吓得蹦起来，蹦到哪了（0…1）。
        var leap: Double?
        /// 吓着了，再过这么久才蹦：一群羊不是一齐蹦的。
        var startle: Double?
        /// 吓着的劲还有几秒，往哪边窜（每秒几点）。
        var fright = 0.0
        var flee = SIMD2<Double>.zero
        /// 自己溜达，要走到哪，走了多久。
        var goal: SIMD2<Double>?
        var wander = 0.0
        /// 画的时候谁在前面：画面上的高低。差一点点时不换，挨着的两只才不会来回闪。
        var depth: Double
    }

    /// 一小步多长，秒。羊走得不快，不像罐子里的东西叠好几层，不用算那么细。
    static let step = 1.0 / 240
    /// 照片是从斜上方 38° 拍的（`SkinStudio` 的 `slope`）：地上往前走一点，画面上只往下走 sin 38° 点。
    static let slant = sin(38 * Double.pi / 180)
    private static let upright = cos(38 * Double.pi / 180)
    /// 一只羊占的椭圆，横着是前后的几倍；按圆算的半径。装满的羊圈码好时谁都不挨着谁。
    static let stretch = 1.4
    static let radius = 12.0
    /// 能站的地方（羊的中心），画面上的点：四周的栅栏里面，身子不会戳到栅栏外面去。
    static let fence = CGRect(x: 40, y: 80, width: 200, height: 182)
    /// 地斜得不到 15°（按 g 算是 sin 15°），站得住，不走。
    static let footing = sin(15 * Double.pi / 180)
    /// 比站得住的再斜 1 g，每秒多走几点；最快每秒几点，小跑。
    static let gain = 170.0
    static let trot = 95.0
    /// 多久换到想走的速度，秒。
    static let response = 0.14
    /// 自己溜达，每秒走几点。
    static let amble = 24.0
    /// 走一步多远（每一步颠一下），左右晃几度。
    static let pace = 9.0
    static let waddle = 2.5
    /// 往反方向走得比这快（每秒几点），就转过身来。转身要多久，转到一半横着窄了多少。
    static let about = 10.0
    static let turn = 0.2
    static let narrow = 0.48
    /// 手机晃得多狠算吓着（g，`Tilt` 放大过的，差不多是手真晃了 0.3 g：使劲摇才算，拿着手机走路不该算），
    /// 蹦多高、蹦多久，吓着的劲有多久。
    static let jumpy = 0.75
    static let leapHeight = 9.0
    static let leapTime = 0.38
    static let scare = 0.55

    private(set) var sheep: [Sheep]
    /// 正看着存放处。没人看了，溜达的、吓着的都停下来，也不再管手机。
    private(set) var watched = false
    /// 手机怎么斜：滤掉晃的那一下，剩下的就是重力（同 `Jostle.step` 的 `pull`、`press`）。
    private var lean: SIMD3<Double>?
    /// 前后方向上，手机怎么拿着算是平地（地往后低多少，g）。照平常拿着的样子慢慢跟上；一下斜得多了就不跟，羊才会走。
    private var level: Double?
    /// 离下一只自己溜达还有多久。
    private var idle = 0.0
    /// 上一只只是原地转了个身：下一只就走两步，不会一连好几只都只转身。
    private var turned = false
    private var dice: Dice
    /// 每一小步都要用，留着不用每次重新分配。
    private var from: [SIMD2<Double>] = []

    /// 每只羊站在码好的位置上（`Heap.places`）。
    init(places: [Heap.Place]) {
        sheep = []
        dice = Dice(state: 0x5EE9 &+ UInt64(places.count))
        herd(places)
    }

    /// 羊圈里换成这么多只：多出来的站到码好的位置上，原来的还在它们走到的地方；少了就去掉后面的。
    mutating func herd(_ places: [Heap.Place]) {
        if places.count < sheep.count { sheep.removeLast(sheep.count - places.count) }
        for index in sheep.count..<places.count {
            let place = places[index]
            sheep.append(Sheep(at: SIMD2(Double(place.center.x), Double(place.center.y) / Self.slant),
                               facing: index % 2 == 0 ? 1 : -1, depth: Double(place.center.y)))
        }
    }

    /// 打开存放处了：这会儿手机怎么拿着都算平地，过一会儿才有一只自己走。
    mutating func look() {
        watched = true
        lean = nil
        level = nil
        idle = dice.between(0.5, 1.4)
    }

    /// 不看了：溜达的、吓着的都停下来。正在走的那一步、正在蹦的那一下落了地，正在转的身转完，就站住了。
    mutating func leave() {
        watched = false
        for index in sheep.indices {
            sheep[index].goal = nil
            sheep[index].startle = nil
            sheep[index].fright = 0
        }
    }

    /// 这一帧手机怎么样，`pull`、`press`、`shake` 同 `Jostle.step`。
    /// 返回地往哪边低（g，地上的方向：往右、往前为正，站得住的那一点也在里面），和手机晃的那一下（g，存放处的坐标）。
    ///
    /// 斜是斜，晃是晃：地斜不斜只看重力（`pull` 去掉 `shake`），不然一摇，地就左一下右一下地斜，羊跟着转来转去。
    /// 往旁边斜照实算。前后不一样：每个人拿手机仰的角度都不一样，平常怎么拿着就算平地；
    /// 一下子往前倾、往后仰得多了（倒过来也是），地才斜，斜着不动也一直斜着。
    mutating func sense(pull: SIMD2<Double>, press: Double, shake: SIMD2<Double>, over elapsed: Double)
        -> (downhill: SIMD2<Double>, kick: SIMD2<Double>) {
        // 手机读到的重力每一下都有一点点抖，稍微滤一下。
        let now = SIMD3(pull.x - shake.x, pull.y - shake.y, press)
        var lean = self.lean ?? now
        lean += (now - lean) * (1 - exp(-elapsed / 0.06))
        self.lean = lean
        guard watched else { return (.zero, .zero) }
        // 重力沿着地往后的那一份：手机往后仰 38° 时地是平的，竖起来地往前低，平放、倒过来地往后低。
        let back = -lean.y * Self.slant + lean.z * Self.upright
        var level = self.level ?? min(max(back, -0.62), 0.7)
        if abs(back - level) < Self.footing { level += (back - level) * min(elapsed / 1.2, 1) }
        self.level = level
        return (SIMD2(lean.x, level - back), shake)
    }

    /// 每一帧想一想：吓着了没有；地是平的、谁都没在忙，是不是该有一只自己走两步了。有新的动静返回 true。
    mutating func mind(downhill: SIMD2<Double>, kick: SIMD2<Double>, over elapsed: Double) -> Bool {
        guard watched else { return false }
        var stirred = false
        let shock = simd_length(kick)
        if shock > Self.jumpy {
            for index in sheep.indices where sheep[index].leap == nil && sheep[index].startle == nil && sheep[index].fright < Self.scare * 0.3 {
                // 往被甩的那边窜，各自偏开一点，有先有后。
                let angle = atan2(kick.y, kick.x) + dice.between(-0.9, 0.9)
                sheep[index].flee = SIMD2(cos(angle), sin(angle)) * min(45 + 40 * shock, 150)
                sheep[index].startle = dice.between(0, 0.12)
                sheep[index].goal = nil
                stirred = true
            }
        }
        let busy = sheep.contains { $0.goal != nil || $0.turning != nil || $0.leap != nil || $0.startle != nil || $0.fright > 0 }
        guard simd_length(downhill) <= Self.footing, !busy, !sheep.isEmpty else { return stirred }
        idle -= elapsed
        guard idle <= 0 else { return stirred }
        idle = dice.between(1.4, 3.6)
        stroll()
        return true
    }

    /// 挑一只自己走几步：挤着的先走，多半朝它面朝的那边、往空的地方去；有时只是转个身。
    private mutating func stroll() {
        let reach = Self.radius * 4
        let crowd = sheep.indices.map { index in
            sheep.indices.reduce(0.0) { sum, other in
                other == index ? sum : sum + max(0, 1 - simd_length(Self.round(sheep[index].at - sheep[other].at)) / reach)
            }
        }
        var pick = dice.next() * crowd.reduce(0) { $0 + 0.35 + $1 }, who = sheep.count - 1
        for (index, weight) in crowd.enumerated() {
            if pick < 0.35 + weight { who = index; break }
            pick -= 0.35 + weight
        }
        if !turned, dice.next() < 0.28 {
            sheep[who].turning = 0
            turned = true
            return
        }
        turned = false
        var away = SIMD2<Double>.zero
        for other in sheep.indices where other != who {
            let apart = Self.round(sheep[who].at - sheep[other].at), far = simd_length(apart)
            if far > 0.01, far < reach { away += apart / far * (1 - far / reach) }
        }
        let angle = dice.between(-.pi, .pi)
        var way = away * 1.2 + SIMD2(sheep[who].facing, 0) * 0.9 + SIMD2(cos(angle), sin(angle)) * 0.6
        // 多半横着走：侧着的羊往前后走，看着像在横着挪。
        way.y *= 0.6
        let length = simd_length(way)
        way = length > 0.01 ? way / length : SIMD2(sheep[who].facing, 0)
        // 靠着栅栏，往那边走不了几步：掉过头往回走。
        let here = sheep[who].at, far = dice.between(12, 28)
        var goal = Self.inside(here + way * far)
        if simd_length(goal - here) < far * 0.5 { goal = Self.inside(here - way * far) }
        sheep[who].goal = goal
        sheep[who].wander = 0
    }

    /// 往前走一小步（`step`）。`downhill` 是 `sense` 算出来的。
    mutating func advance(downhill: SIMD2<Double>) {
        let h = Self.step
        let steep = simd_length(downhill)
        let drive = steep > Self.footing ? downhill / steep * min((steep - Self.footing) * Self.gain, Self.trot) : .zero
        from.removeAll(keepingCapacity: true)
        for index in sheep.indices {
            var one = sheep[index]
            from.append(one.at)
            if let wait = one.startle {
                if wait <= 0 {
                    one.startle = nil
                    one.leap = 0
                    one.fright = Self.scare
                } else {
                    one.startle = wait - h
                }
            }
            var want = drive
            if let goal = one.goal {
                let to = goal - one.at, far = simd_length(to)
                one.wander += h
                // 到了，或者被挡住了走不到，就不走了。快到时才放慢，不会磨磨蹭蹭地挪最后几点。
                if far < 1 || one.wander > 3 {
                    one.goal = nil
                } else {
                    want += to / far * Self.amble * min(1, far / 3)
                }
            }
            // 想往哪边走就朝哪边。被别的羊挤得往后退、吓得被甩开，都不转身：摇的时候来回甩，转来转去就乱了。
            if one.turning == nil, one.fright == 0, one.leap == nil, want.x * one.facing < -Self.about { one.turning = 0 }
            if one.fright > 0 {
                want += one.flee * (one.fright / Self.scare)
                one.fright = max(one.fright - h, 0)
            }
            if let turned = one.turning {
                let next = turned + h / Self.turn
                if turned < 0.5, next >= 0.5 { one.facing = -one.facing }
                one.turning = next >= 1 ? nil : next
            }
            one.speed += (want - one.speed) * min(h / Self.response, 1)
            one.at += one.speed * h
            sheep[index] = one
        }
        // 挤在一起的推开（按圆算），各让一半；走到栅栏的停在栅栏边。
        let reach = 2 * Self.radius
        for _ in 0..<2 {
            for a in sheep.indices {
                for b in (a + 1)..<sheep.count {
                    let apart = Self.round(sheep[a].at - sheep[b].at), square = simd_length_squared(apart)
                    guard square < reach * reach else { continue }
                    let far = square.squareRoot()
                    let normal = far > 1e-9 ? apart / far : SIMD2(a % 2 == 0 ? 1 : -1, 0)
                    let push = Self.flat(normal * ((reach - far) / 2))
                    sheep[a].at += push
                    sheep[b].at -= push
                }
            }
            for index in sheep.indices { sheep[index].at = Self.inside(sheep[index].at) }
        }
        for index in sheep.indices {
            var one = sheep[index]
            let moved = one.at - from[index]
            one.speed = moved / h
            let walked = simd_length(moved)
            if let flying = one.leap {
                let next = flying + h / Self.leapTime
                one.leap = next >= 1 ? nil : next
            } else if walked > h * 1.5 {
                one.stride += walked / Self.pace
            } else if one.stride != one.stride.rounded(.down) {
                // 停下来时把这一步走完，脚落了地再站住。
                one.stride = min(one.stride.rounded(.down) + 1, one.stride + h / 0.12)
            }
            let y = one.at.y * Self.slant
            if abs(y - one.depth) > 1.5 { one.depth = y }
            sheep[index] = one
        }
    }

    /// 都站住了：没在走、没在转身、没在蹦，这一步也落了地。
    var quiet: Bool {
        sheep.allSatisfy { one in
            simd_length_squared(one.speed) < 4 && one.turning == nil && one.leap == nil && one.startle == nil && one.fright == 0
                && one.goal == nil && one.stride == one.stride.rounded(.down)
        }
    }

    /// 站住：速度归零，下一次从站着开始。
    mutating func halt() {
        for index in sheep.indices { sheep[index].speed = .zero }
    }

    /// 第 `index` 只画在哪、怎么画，存放处自己的坐标。
    func pose(_ index: Int) -> Jostle.Pose {
        let one = sheep[index]
        // 走得快颠得高一点，一步往左晃、一步往右晃。蹦起来的时候不走步子。站着时一点都不颠。
        let steps = one.stride.rounded(.down)
        let swing: Double = sin(.pi * (one.stride - steps)) * (steps.truncatingRemainder(dividingBy: 2) == 0 ? 1 : -1)
        let bob: Double = abs(swing) * min(1.6 + simd_length(one.speed) * 0.024, 4)
        var hop = bob, turn = Self.waddle * swing
        if let flying = one.leap {
            hop = Self.leapHeight * sin(.pi * flying)
            turn = 0
        }
        // 转到一半是正对着看，羊正面差不多是侧面的一半宽，不会薄成一片。
        var squash = 1.0
        if let turned = one.turning { squash = 1 - Self.narrow * sin(.pi * turned) }
        let born: Double = index % 2 == 0 ? 1 : -1
        return Jostle.Pose(center: CGPoint(x: one.at.x, y: one.at.y * Self.slant), turn: turn, hop: CGFloat(hop),
                           flipped: one.facing != born, squash: CGFloat(squash), depth: one.depth)
    }

    /// 地上的距离换成按圆算的：横着缩成 1/`stretch`。
    static func round(_ apart: SIMD2<Double>) -> SIMD2<Double> { SIMD2(apart.x / stretch, apart.y) }
    /// 按圆算的挪动换回地上的。
    private static func flat(_ shift: SIMD2<Double>) -> SIMD2<Double> { SIMD2(shift.x * stretch, shift.y) }

    /// 拦在栅栏里面。
    static func inside(_ at: SIMD2<Double>) -> SIMD2<Double> {
        SIMD2(min(max(at.x, Double(fence.minX)), Double(fence.maxX)),
              min(max(at.y, Double(fence.minY) / slant), Double(fence.maxY) / slant))
    }

    /// 固定的一串随机数：同样的羊、同样的动作，每次都一样，测试才算得准。
}

/// 定好种子的骰子（SplitMix64）：同一个种子每次掷出来都一样，测试才稳。羊圈里的羊溜达、草地上的羊吃草都用它。
struct Dice {
    var state: UInt64

    /// 0 到 1，不含 1。
    mutating func next() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
    }

    mutating func between(_ low: Double, _ high: Double) -> Double { low + (high - low) * next() }
}
