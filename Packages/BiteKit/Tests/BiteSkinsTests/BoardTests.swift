import BiteCore
import Foundation
import SwiftUI
import Testing
@testable import BiteSkins

@Suite struct BoardTests {
    static let everyBoard = SkinID.allCases.flatMap { id in (1...10).map { (id, $0) } }

    @Test(arguments: everyBoard) func everyPortionHasItsOwnPlaceOnTheBoard(id: SkinID, count: Int) {
        let skin = Skins.skin(id)
        let spots = skin.spots(count: count)
        #expect(spots.count == count)
        for (i, spot) in spots.enumerated() {
            #expect(CGRect(x: 0, y: 0, width: Board.side, height: Board.side).contains(spot))
            for other in spots[(i + 1)...] {
                #expect(hypot(spot.x - other.x, spot.y - other.y) >= 20)
            }
        }
    }

    /// 除了钞票，别的皮肤点空位都是放回。
    static let refillable = everyBoard.filter { $0.0 != .cash }

    @Test(arguments: everyBoard) func tappingTheMiddleOfAPortionSpendsIt(id: SkinID, count: Int) {
        let skin = Skins.skin(id)
        for (i, spot) in skin.spots(count: count).enumerated() {
            #expect(Touch.target(at: spot, on: skin, count: count, spent: []) == .spend(i))
        }
    }

    @Test(arguments: refillable) func tappingTheMiddleOfAGapPutsItBack(id: SkinID, count: Int) {
        let skin = Skins.skin(id)
        for (i, spot) in skin.spots(count: count).enumerated() {
            #expect(Touch.target(at: spot, on: skin, count: count, spent: [i]) == .putBack(i))
        }
    }

    /// 板上随便哪一点，点一下花掉哪份，再点一下放回的就是那份，不会变成花掉旁边的。离中心远的地方也一样。
    @Test(arguments: refillable) func tappingTheSamePlaceTwicePutsItBack(id: SkinID, count: Int) {
        let skin = Skins.skin(id), side = Board.side
        var touched: Set<Int> = []
        for x in stride(from: CGFloat(1), to: side, by: 4) {
            for y in stride(from: CGFloat(1), to: side, by: 4) {
                let point = CGPoint(x: x, y: y)
                guard case .spend(let index)? = Touch.target(at: point, on: skin, count: count, spent: []) else { continue }
                touched.insert(index)
                #expect(Touch.target(at: point, on: skin, count: count, spent: [index]) == .putBack(index))
            }
        }
        #expect(touched == Set(0..<count))
    }

    /// 钞票露出来的是一长条，点左头、右头和点中间一样。
    @Test(arguments: 1...10) func aNoteCanBeTappedAnywhereAlongItsStrip(count: Int) {
        let skin = Skins.skin(.cash)
        for (index, spot) in skin.spots(count: count).enumerated() {
            for dx in [-110, -60, 0, 60, 110] as [CGFloat] {
                #expect(skin.slot(at: CGPoint(x: spot.x + dx, y: spot.y), count: count, spent: []) == index, "\(count) \(index) \(dx)")
            }
        }
    }

    /// 钞票只花不放回：同一个地方一直点，一张接一张往后花，直到那里只剩绒里，再点什么都不发生。
    @Test(arguments: 1...10) func tappingNotesOnlyEverSpends(count: Int) {
        let skin = Skins.skin(.cash)
        for (index, spot) in skin.spots(count: count).enumerated() {
            var spent: Set<Int> = []
            while let target = Touch.target(at: spot, on: skin, count: count, spent: spent) {
                guard case .spend(let next) = target, !spent.contains(next) else {
                    Issue.record("\(count) \(index) \(target)")
                    break
                }
                // 花的是看得见的那张：先是自己，再是后面一张一张的。
                #expect(next == index - spent.count)
                spent.insert(next)
            }
            #expect(spent.contains(index))
        }
    }

    /// 点一下、往上抽都算花，斜着往上也算；往下推回去、横着拨不算。
    @Test func notesAreDrawnUpwards() {
        func draws(_ dx: CGFloat, _ dy: CGFloat) -> Bool {
            Touch.drawsOut(from: CGPoint(x: 170, y: 170), to: CGPoint(x: 170 + dx, y: 170 + dy))
        }
        for (dx, dy) in [(0, 0), (6, 6), (0, -40), (30, -40), (-60, -40), (0, -300)] as [(CGFloat, CGFloat)] { #expect(draws(dx, dy), "\(dx) \(dy)") }
        for (dx, dy) in [(0, 40), (60, 0), (-60, 10), (60, -10), (0, 300)] as [(CGFloat, CGFloat)] { #expect(!draws(dx, dy), "\(dx) \(dy)") }
    }

    /// 每一份的中心都算碰到；板子的四个角是空白，点了什么都不发生。
    @Test(arguments: everyBoard) func onlyTouchingSomethingCounts(id: SkinID, count: Int) {
        let skin = Skins.skin(id)
        for spot in skin.spots(count: count) {
            #expect(skin.slot(at: spot, count: count, spent: []) != nil)
        }
        let side = Board.side
        for corner in [CGPoint(x: 2, y: 2), CGPoint(x: side - 2, y: 2), CGPoint(x: 2, y: side - 2), CGPoint(x: side - 2, y: side - 2)] {
            #expect(skin.slot(at: corner, count: count, spent: []) == nil, "\(id) \(count) \(corner)")
        }
    }

    /// 每种皮肤在每种份数下要用的照片都在，浅色深色都有。缺了就用 `SkinStudio` 补拍。
    @Test(arguments: SkinID.allCases, Board.counts) func everyPhotoHasBeenTaken(id: SkinID, count: Int) {
        let skin = Skins.skin(id)
        var photos = [skin.back(count: count, scheme: .light), skin.back(count: count, scheme: .dark)] + skin.store.photos
        photos += (0..<count).map { skin.piece($0, of: count) }
        if let front = skin.front(count: count) { photos.append(front) }
        // 还没轮到的日子盖着的：整个的橘子、合上的皮夹、碟子和木板的盖子。羊在夜里，不用照片。
        photos += [ColorScheme.light, .dark].compactMap { skin.cover(count: count, scheme: $0)?.photo }
        // 草地上的羊闲着时头一格一格地挪，每一格也是照片。
        let heads = (0..<count).flatMap { skin.head($0, of: count)?.frames ?? [] }
        for cell in photos.map(\.cell) + (0..<8).map { skin.token($0) } + heads {
            #expect(Darkroom.photo(cell) != nil, "\(cell)")
        }
    }

    /// 小组件里板子画得小，照片只读那么大：大小是原样的那几成，一个文件里并排的几格照样一格一格分得开，
    /// 透明的地方照样透明，缩到一样大看和原样一样。
    @Test(arguments: SkinID.allCases) func photosCanBeReadSmallForWidgets(id: SkinID) throws {
        let skin = Skins.skin(id), count = 7
        var cells = [skin.back(count: count, scheme: .light).cell, skin.back(count: count, scheme: .dark).cell]
        cells += (0..<count).map { skin.piece($0, of: count).cell } + [skin.cover(count: count, scheme: .light)?.photo?.cell].compactMap { $0 }
        for cell in cells {
            let full = try #require(Darkroom.photo(cell)), small = try #require(Darkroom.photo(cell, scale: 0.3))
            #expect(abs(Double(small.width) - Double(full.width) * 0.3) <= 1, "\(cell)")
            #expect(abs(Double(small.height) - Double(full.height) * 0.3) <= 1, "\(cell)")
            let a = glance(full), b = glance(small)
            // 边上半透明的影子，缩的时候差一点像素就差一点，所以不要求一模一样。格子切歪了、透明的地方没了，差得远比这多。
            #expect(zip(a, b).allSatisfy { abs($0 - $1) < 0.1 }, "\(cell)")
        }
    }

    /// 照片缩成 12×12 看个大概：每个点的红、绿、蓝、不透明度（乘过不透明度的）。
    private func glance(_ image: CGImage, side: Int = 12) -> [Double] {
        let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
        return (0..<side * side * 4).map { Double(bytes[$0]) / 255 }
    }

    /// 读几成够用：一块原样大小的板子（画布 1 点 3.2 像素）要原样；小组件里的小板子往上凑到 0.05 的整数倍。
    @Test func widgetsReadOnlyAsMuchAsTheyShow() {
        #expect(Board.photoScale(size: Board.side, displayScale: Board.photoDensity) == 1)
        #expect(Board.photoScale(size: Board.side * 2, displayScale: 3) == 1)
        #expect(Board.photoScale(size: 110, displayScale: 3) == 0.35)
        #expect(Board.photoScale(size: 136, displayScale: 2) == 0.25)
    }

    /// 还没轮到的日子盖得严：这一天的每一份都在盖子底下；盖子不比板子本身占得更大（皮夹本来就比画布高一点）。
    @Test(arguments: SkinID.allCases, Board.counts) func coversHideEveryPortion(id: SkinID, count: Int) {
        let skin = Skins.skin(id)
        for scheme in [ColorScheme.light, .dark] {
            guard let photo = skin.cover(count: count, scheme: scheme)?.photo else { continue }
            let room = CGRect(x: 0, y: 0, width: Board.side, height: Board.side).union(skin.back(count: count, scheme: scheme).subject)
            #expect(room.contains(photo.subject), "\(photo.cell)")
            for spot in skin.spots(count: count) {
                #expect(photo.subject.contains(spot), "\(photo.cell) \(spot)")
            }
        }
    }

    /// 再存一份，前面存下的不会跳到别处，也不会变小；装满以前每一份都画出来。
    @MainActor @Test(arguments: SkinID.allCases) func savingOneMoreLeavesTheRestInPlace(id: SkinID) {
        let skin = Skins.skin(id), full = Heap.capacity(skin.store)
        #expect(Heap.places(0, of: skin).isEmpty)
        let room = switch skin.store {
        case .jar: Heap.jar
        case .pen: Heap.pen
        case .safe: Heap.safe
        }
        for count in 1...full {
            let places = Heap.places(count, of: skin)
            #expect(places.count == count)
            #expect(places.dropLast().map(\.center) == Heap.places(count - 1, of: skin).map(\.center), "\(count)")
            #expect(places.allSatisfy { room.contains($0.center) && $0.size == Heap.size(of: skin) }, "\(count)")
        }
    }

    /// 装满了就是满的：再存多少，里面都还是那么多，一份都不挪。
    @MainActor @Test(arguments: SkinID.allCases) func aFullStoreStaysAsItIs(id: SkinID) {
        let skin = Skins.skin(id), full = Heap.capacity(skin.store)
        let brim = Heap.places(full, of: skin).map(\.center)
        for count in [full + 1, full * 3, 10_000] {
            #expect(Heap.places(count, of: skin).map(\.center) == brim, "\(count)")
        }
    }

    /// 零点结算时落进来的是这一堆最后那几份；快满时只落装得下的，满了一份都不落。
    @MainActor @Test(arguments: [StoreKind.jar, .pen, .safe]) func onlyWhatFitsFallsIn(kind: StoreKind) {
        let full = Heap.capacity(kind)
        #expect(Heap.falling(3, into: 10, of: kind) == 7..<10)
        #expect(Heap.falling(12, into: 12, of: kind) == 0..<12)
        #expect(Heap.falling(3, into: full, of: kind) == full - 3..<full)
        #expect(Heap.falling(3, into: full + 1, of: kind) == full - 2..<full)
        #expect(Heap.falling(3, into: full + 3, of: kind).isEmpty)
        #expect(Heap.falling(3, into: full + 50, of: kind).isEmpty)
    }

    @Test func aFastSlideStillFindsEveryPortionOnTheWay() {
        let spots = [CGPoint(x: 50, y: 50), CGPoint(x: 150, y: 50), CGPoint(x: 250, y: 50)]
        func passed(_ from: CGPoint, _ to: CGPoint) -> [Int] { Touch.passed(from: from, to: to, spots: spots, reach: 30) }
        #expect(passed(spots[0], spots[2]) == [0, 1, 2])
        #expect(passed(spots[2], spots[0]) == [2, 1, 0])
        // 往外甩出去，不会带上旁边的。
        #expect(passed(spots[1], CGPoint(x: 190, y: 400)) == [1])
        #expect(passed(CGPoint(x: 100, y: 300), CGPoint(x: 200, y: 300)) == [])
        #expect(Touch.passed(from: .zero, to: spots[0], spots: [], reach: 30) == [])
    }

    /// 橘子的每一瓣：往外甩、横着滑都不算往里推，直奔中心才算。
    @Test(arguments: 3...10) func onlyPushingTowardsTheMiddleCounts(count: Int) throws {
        let skin = Skins.skin(.orange)
        let hub = try #require(skin.hub)
        for spot in skin.spots(count: count) {
            let dx = (hub.center.x - spot.x), dy = (hub.center.y - spot.y)
            func moved(_ along: CGFloat, _ across: CGFloat) -> CGPoint {
                CGPoint(x: spot.x + dx * along - dy * across, y: spot.y + dy * along + dx * across)
            }
            #expect(Touch.pushesIn(from: spot, to: moved(0.5, 0), hub: hub))
            #expect(Touch.enters(hub, from: spot, to: moved(1, 0)))
            #expect(Touch.enters(hub, from: spot, to: moved(3, 0)), "一下甩过中心也算")
            for out in [moved(-2, 0), moved(0, 1), moved(0, -1), moved(0.05, 0)] {
                #expect(!Touch.pushesIn(from: spot, to: out, hub: hub))
                #expect(!Touch.enters(hub, from: spot, to: out))
            }
        }
        #expect(!Touch.enters(hub, from: hub.center, to: .zero), "从中心往外滑")
        #expect(!Touch.pushesIn(from: .zero, to: hub.center, hub: nil))
    }
}
