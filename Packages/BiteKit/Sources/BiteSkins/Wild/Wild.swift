import BiteCore
import CoreGraphics
import Foundation
import Metal
import simd

/// 没有容器的皮肤：整块屏幕是一片活的地方，今天的几份、存下的几份都是里面自己动的小动物。锦鲤是一片水（`Lagoon`），小羊是一片草地（`Meadow`），
/// 热气球是一片天（`Sky`），企鹅是一片雪地（`Snow`），水母是一片海（`Sea`），螃蟹是一片沙滩（`Beach`），水豚是一池温泉（`Onsen`），刺猬是一地落叶（`Grove`）。
///
/// 今天和存放处是同一片地方的上下两段：往上拖，镜头往下走，存下的就在那里。往后翻一天，镜头往右走。
/// 每一天的几只只待在那天的一段里，这样正看着的总是能花的；存下的都在存放处那一段。
///
/// 这里是几片地方共用的：该有哪些动物、屏幕上哪里是什么、镜头在哪。动物怎么动各管各的。
public enum Wild {
    /// 哪一种。
    public enum Kind: Hashable, CaseIterable, Sendable {
        case water, meadow, sky, snow, sea, beach, onsen, grove

        /// 只编译一遍着色器，让系统记住：换成这种皮肤、轮到它的那天，马上就出来。慢，放在后台做；打开一次 App 做一遍就够。
        public func prepare() {
            switch self {
            case .water: LagoonPaint.prepare()
            case .meadow: MeadowPaint.prepare()
            case .sky: SkyPaint.prepare()
            case .snow: SnowPaint.prepare()
            case .sea: SeaPaint.prepare()
            case .beach: BeachPaint.prepare()
            case .onsen: OnsenPaint.prepare()
            case .grove: GrovePaint.prepare()
            }
        }

        @MainActor public func habitat() -> any Habitat {
            switch self {
            case .water: Lagoon()
            case .meadow: Meadow()
            case .sky: Sky()
            case .snow: Snow()
            case .sea: Sea()
            case .beach: Beach()
            case .onsen: Onsen()
            case .grove: Grove()
            }
        }
    }

    /// 该有哪些动物。
    public struct Stock: Equatable, Sendable {
        public struct Page: Equatable, Sendable {
            public var day: Day
            public var count: Int
            /// 花掉的几份。
            public var gone: Set<Int>
            /// 还没轮到：鱼躲在荷叶底下，看不见；羊那边天还没亮，都趴着睡；热气球埋在云里，只露出顶；企鹅站在大雪里睡；水母没亮；螃蟹埋在沙里，只露着眼睛；水豚闭着眼睡，头上没有橘子；刺猬盖着叶子睡。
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

        /// 镜头附近的几天。不在里面的那几天，动物就不留着。
        public var pages: [Page]
        /// 存放处里一共几份。
        public var stored: Int
        /// 新多出来的里面，有几份从左边进来、再往下去存放处：隔了几天才打开，昨天以前存下的。
        public var passing: Int

        public init(pages: [Page], stored: Int, passing: Int = 0) {
            self.pages = pages
            self.stored = stored
            self.passing = passing
        }
    }

    /// 试份数的那一页（设置里的「分成几份」）住着的几只，算是「这一天」的：不是真的日子，只是好和别的几页分开。
    /// 它不挨着哪天，在存放处右边两个屏幕的地方。
    public static let trial = Day(number: 10_000_000)

    /// 屏幕上哪里是什么，都按整块屏幕的坐标（连上下安全区）。
    public struct Layout: Equatable, Sendable {
        /// 待着动物的一页上，字和按钮在哪，动物最高、最低能到哪里。
        public struct Page: Equatable, Sendable {
            /// 今天的数字那一块。鱼可以从底下游过去，但不在那里歇着；羊绕着走。
            public var words: CGRect
            /// 今天那一页上的按钮（回退、提前存下……）。动物绕着走：在按钮底下的话，想点它会点到按钮。
            public var signs: [CGRect]
            /// 过一会儿会出来按钮的地方（花完以后的那排标签）。平时照常过去，只是刚打开时不摆在那里：
            /// 减弱动态效果时动物一直待在原处，按钮出来就把它盖住了，点不到。
            public var later: [CGRect]
            /// 哪一天的那一页上，什么时候会出来按钮的都算上，最多四处：草地上那里不开花，字才读得清。
            public var plain: [CGRect]
            /// 动物最高、最低能到哪里。上面让开刘海；下面平时到屏幕底，第一次设置、试份数时下半截是按钮，只到板子底边。
            public var roof: CGFloat
            public var floor: CGFloat

            public init(words: CGRect, signs: [CGRect] = [], later: [CGRect] = [], plain: [CGRect] = [], roof: CGFloat = 40, floor: CGFloat) {
                self.words = words
                self.signs = signs
                self.later = later
                self.plain = plain
                self.roof = roof
                self.floor = floor
            }
        }

        public var size: CGSize
        /// 荷叶的中心：没轮到的那天，鱼都躲在它底下。草地上没有。
        public var leaf: CGPoint
        public var leafRadius: CGFloat
        /// 每天的那一页，和试份数的那一页（`Wild.trial`）。
        public var daily: Page
        public var trial: Page?
        /// 存放处里空着的那一块，存下的多半在这里转。
        public var clear: CGRect

        public init(size: CGSize, leaf: CGPoint, leafRadius: CGFloat, words: CGRect, signs: [CGRect] = [], later: [CGRect] = [], plain: [CGRect] = [],
                    clear: CGRect, roof: CGFloat = 40, floor: CGFloat, trial: Page? = nil) {
            self.size = size
            self.leaf = leaf
            self.leafRadius = leafRadius
            daily = Page(words: words, signs: signs, later: later, plain: plain, roof: roof, floor: floor)
            self.trial = trial
            self.clear = clear
        }

        /// 住在 `home` 的几只，照哪一页的字和按钮让。
        func on(_ home: Home) -> Page { home == .day(Wild.trial) ? trial ?? daily : daily }
    }

    /// 镜头：左右正看着哪天（`Day.number`，拖着时带小数），上下从今天（0）到存放处（1），再往右走开了几个屏幕（设置、换样子这些页，再往里的「分成几份」是第二个）。
    /// 用绝对的日子，不用「今天往后第几天」：跨过零点时今天换了，看着的那天没换，画面就不会跳。
    public struct Lens: Equatable, Sendable {
        public var along: Double
        public var rise: Double
        public var aside: Double
        /// 减弱动态效果、又不是手指拖着走：两段都不挪，今天的淡掉，存下的淡入。
        public var flat: Bool

        public init(along: Double = 0, rise: Double = 0, aside: Double = 0, flat: Bool = false) {
            self.along = along
            self.rise = rise
            self.aside = aside
            self.flat = flat
        }
    }

    /// 一只住在哪一页：某一天（能花的），或者存放处（存下的）。
    enum Home: Hashable {
        case day(Day)
        case store
    }

    /// 是哪天的第几份。存下以后还记着，取回来时认得出是它。存放处里早先存下的没有。
    struct Tag: Hashable {
        var day: Day
        var slot: Int
    }

    /// 去存放处的入口占多大：今天那一页最底下正中，照片、草丛、露着头的几只都差不多这么大，正中放在屏幕的底边上，点得到的就是露出来的那一半。
    public static let gate = CGSize(width: 230, height: 116)

    /// 从 `a` 到 `b` 的一段路要不要穿过这一块。
    static func crosses(_ room: CGRect, _ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Bool {
        var from = 0.0, to = 1.0
        let way = b - a, low = SIMD2(Double(room.minX), Double(room.minY)), high = SIMD2(Double(room.maxX), Double(room.maxY))
        for side in 0..<2 {
            guard abs(way[side]) > 1e-9 else {
                if a[side] <= low[side] || a[side] >= high[side] { return false }
                continue
            }
            let one = (low[side] - a[side]) / way[side], two = (high[side] - a[side]) / way[side]
            from = max(from, min(one, two))
            to = min(to, max(one, two))
        }
        return from < to
    }

    /// 从镜头里看出去：一页的左上角这会儿在屏幕上哪里，看不看得见，上面的动物有多实。
    struct View {
        var size: CGSize
        var lens: Lens
        /// 今天那几只有多实：换样子时跟着今天的画面一起淡掉。
        var fade: Double

        private var width: Double { Double(size.width) }
        private var height: Double { Double(size.height) }

        func origin(_ home: Home) -> SIMD2<Double> {
            switch home {
            // 从存放处往右，过了设置再过一页。
            case .day(Wild.trial): lens.flat ? .zero : SIMD2((2 - lens.aside) * width, (1 - lens.rise) * height)
            case .day(let day): SIMD2((Double(day.number) - lens.along - (lens.flat ? 0 : lens.aside)) * width, lens.flat ? 0 : -lens.rise * height)
            case .store: lens.flat ? .zero : SIMD2(-lens.aside * width, (1 - lens.rise) * height)
            }
        }

        func sees(_ home: Home) -> Bool {
            let at = origin(home)
            return abs(at.x) < width && abs(at.y) < height && shown(home) > 0
        }

        func shown(_ home: Home) -> Double {
            switch home {
            case .day(Wild.trial): fade * (lens.flat ? lens.rise * min(max(lens.aside - 1, 0), 1) : 1)
            case .day: fade * (lens.flat ? 1 - lens.rise : 1)
            // 存放处的也跟着淡：它们会从屏幕底下探上来一截。
            case .store: fade * (lens.flat ? lens.rise * (1 - min(lens.aside, 1)) : 1)
            }
        }

        func focuses(_ home: Home) -> Bool {
            guard case .day(let day) = home else { return false }
            return abs(Double(day.number) - lens.along) < 0.5
        }

        /// 地跟着镜头走了多远，点。从 `epoch` 那天量起，数字小，着色器里才算得准。
        func scroll(from epoch: Double) -> SIMD2<Double> {
            SIMD2((lens.along - epoch + (lens.flat ? 0 : lens.aside)) * width, lens.flat ? 0 : lens.rise * height)
        }
    }
}

/// 一片活的地方，App 就认这些：告诉它该有哪些动物、镜头在哪，一帧一帧往前走，问手指点中了谁，画到屏幕上。
@MainActor public protocol Habitat: AnyObject, Sendable {
    var lens: Wild.Lens { get set }
    /// 0 是白天，1 是夜里。
    var night: Double { get set }
    /// 今天那几只有多实：换样子时跟着今天的画面一起淡掉。
    var fade: Double { get set }
    /// 减弱动态效果：都停在原处，花掉、放回只是淡出、淡入。
    var still: Bool { get }
    /// 都待在原处不走开。UI 测试用：到处走的话，找到它再去点，它已经不在那里了。
    var calm: Bool { get set }
    /// 手指按着的几只，是正看着的那天的。
    var held: Set<Int> { get set }
    /// 画出来了，看得见。刚打开 App 时着色器还在编译，新一天那一段要等它。
    var ready: Bool { get set }
    /// 减弱动态效果时，还有动物正淡出、淡入，要接着画。
    var fading: Bool { get }
    /// 存下的几只是自己走去存放处的，比抛进罐子里（`Stow`）慢几秒：新一天那一段，镜头等它们都走了再换。
    var trek: Double { get }

    func arrange(_ next: Wild.Layout)
    /// 换成这些动物。和原来的一比，就知道谁花掉了、谁放回了、谁存下了，各走各的。
    func fill(_ next: Wild.Stock)
    /// 打开、关上「减弱动态效果」。
    func hush(_ on: Bool)
    /// 手指点了一下空地方。`day` 是正看着的那天，看着存放处时是 nil。
    func stir(at point: CGPoint, on day: Day?)
    /// 按在这天的哪一只上。没按着是 nil。
    func touch(_ point: CGPoint, on day: Day) -> Int?
    /// 点了一只还不能花的。
    func refuse(_ slot: Int, on day: Day)
    /// 这天的第 `slot` 只现在在屏幕上哪里，花掉了、看不见就没有。测试用。
    func place(of slot: Int, on day: Day) -> CGPoint?
    /// 手机怎么样，参数同 `Jostle.step`。只有看着存放处时才给。
    func feel(pull: CGVector, shake: CGVector, over elapsed: Double)
    /// 不看存放处了：手机怎么拿都不管。
    func rest()
    /// 算到 `now`（一直往前走的时刻）。隔了很久才来的，只当过了一小会儿。
    func advance(to now: Double)

    /// 备好画的那一头：在后台编译着色器、读好照片。给回来的，是把这一刻画到一张上、交给 GPU 就返回。这台机器画不了就是 nil。
    func painter(on device: MTLDevice) async -> ((MTLTexture) -> MTLCommandBuffer?)?
}

public extension Wild {
    /// 屏幕那一层要用的格式。
    static var format: MTLPixelFormat { Easel.format }
    static var space: CGColorSpace? { Easel.space }
}

/// 一小步一小步地往前算：这一帧走几步。屏幕刷一次正好是一步或两步，要是攒满一步才走，时钟差几十纳秒就有一帧不动、下一帧走两步，跑着的看着一顿一顿；
/// 攒到四分之一步就走，差的先欠着，每一帧走的才一样多。
struct Beat {
    private var spare = 0.0

    mutating func steps(of step: Double, over elapsed: Double) -> Int {
        spare += elapsed
        let count = max(Int((spare / step + 0.75).rounded(.down)), 0)
        spare -= Double(count) * step
        return count
    }
}

/// 手机刚往哪边歪了、晃了多猛。只看比刚才多歪了多少：手机一歪水往低的那边一涌，鱼跟着过去，过一两秒惯了又到处游。羊也是。
/// 它们不像罐子里的东西会一直压在低的那边，侧躺着看、倒着拿时也不该都挤在一条边上。
struct Sense {
    /// 歪了多少（g，sin 12°）才觉得。
    static let footing = sin(12 * Double.pi / 180)
    /// 多久惯了（秒）：过这么久还剩三分之一多一点。
    static let ease = 1.3

    private var lean: SIMD2<Double>?
    /// 惯了的样子。刚打开存放处时手机怎么拿着都算惯了。
    private var level: SIMD2<Double>?
    /// 往哪边低（g），手机晃的那一下。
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
