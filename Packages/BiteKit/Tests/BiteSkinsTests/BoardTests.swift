import BiteCore
import Foundation
import ImageIO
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
        var photos = skin.store.photos + (skin.wild == .water ? [Lilies.photo] : [])
        // 没有容器的底下铺的是一片水、一片草地、一片天、一片雪地。
        for scheme in [ColorScheme.light, .dark] {
            photos += [skin.back(count: count, scheme: scheme), skin.scene(scheme)].compactMap { $0 }
        }
        // 夜里自己亮着的（热气球），深色模式下是另外拍的一套。
        for scheme in [ColorScheme.light, .dark] {
            photos += (0..<count).map { skin.piece($0, of: count).lit(skin, scheme) }
            // 还没轮到的那天，羊趴着睡，热气球埋在云里，企鹅头上落着雪，金币背面朝上。
            photos += (0..<count).compactMap { skin.asleep($0, of: count, scheme: scheme)?.lit(skin, scheme) }
        }
        if let front = skin.front(count: count) { photos.append(front) }
        // 还没轮到的日子盖着的：整个的橘子、合上的皮夹、碟子和木板的盖子。羊没有盖子，天没亮。
        photos += [ColorScheme.light, .dark].compactMap { skin.cover(count: count, scheme: $0)?.photo }
        for cell in photos.map(\.cell) + (0..<8).flatMap({ [skin.token($0), skin.token($0).lit(skin, .dark)] }) {
            #expect(Darkroom.photo(cell) != nil, "\(cell)")
        }
    }

    /// 大张的照片要分块存（Mac 上的 `SkinStudio` 存的就是 512 见方一块）。整张存的，小组件一解码就得把整张放进内存：
    /// 金币头一批照片是这样，小组件最高占到 36 MB，过了一般说的 30 MB（12-26）。
    @Test func bigPhotosAreStoredInTiles() throws {
        let folder = try #require(Darkroom.file("orange-whole", "heic")).deletingLastPathComponent()
        let photos = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "heic" }
        #expect(photos.count > 200)
        for file in photos {
            let source = try #require(CGImageSourceCreateWithURL(file as CFURL, nil))
            let facts = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
            let width = try #require(facts[kCGImagePropertyPixelWidth] as? Int), height = try #require(facts[kCGImagePropertyPixelHeight] as? Int)
            guard max(width, height) > 1024 else { continue }
            let tile = (facts[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFTileWidth] as? Int
            #expect(tile == 512, "\(file.lastPathComponent) \(width)×\(height)")
        }
    }

    /// 每种皮肤都有一款图标，和设置里挑图标那一页用的小图。加了皮肤要跑一遍 Design/AppIcon/make_icon.py。
    @Test(arguments: SkinID.allCases) func everySkinHasAnIcon(id: SkinID) {
        let assets = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../../App/Resources/Assets.xcassets").standardized
        let icon = id == .orange ? "AppIcon" : "AppIcon-\(id.rawValue)"
        let icons = ["", "-Dark", "-Tinted"].map { "\(icon).appiconset/\(icon)\($0).png" }
        for file in icons + ["Icons/\(id.rawValue).imageset/\(id.rawValue).jpg"] {
            #expect(FileManager.default.fileExists(atPath: assets.appending(path: file).path), "\(file)")
        }
    }

    /// 照片的大小和皮肤里写的对得上。改了摆法、大小，忘了重拍，照片就会被拉长、压扁。
    @Test(arguments: SkinID.allCases, Board.counts) func photosFitTheirPlaces(id: SkinID, count: Int) throws {
        let skin = Skins.skin(id)
        let bodies = (0..<count).flatMap { [skin.piece($0, of: count), skin.asleep($0, of: count, scheme: .light), skin.asleep($0, of: count, scheme: .dark)] }.compactMap { $0 }
        var photos = bodies + bodies.map { $0.lit(skin, .dark) } + [skin.front(count: count)].compactMap { $0 }
        for scheme in [ColorScheme.light, .dark] {
            let cover = skin.cover(count: count, scheme: scheme)
            photos += [skin.back(count: count, scheme: scheme), cover?.photo].compactMap { $0 }
            if case .bloom(_, let core)? = cover?.opening { photos.append(core) }
        }
        if skin.wild == .water { photos.append(Lilies.photo) }
        for photo in photos {
            let image = try #require(Darkroom.photo(photo.cell)), taken = photo.natural.frame
            #expect(abs(CGFloat(image.width) - taken.width * Board.photoDensity) <= 1.5, "\(photo.cell)")
            #expect(abs(CGFloat(image.height) - taken.height * Board.photoDensity) <= 1.5, "\(photo.cell)")
        }
    }

    /// 一个个分开摆的：每一份都在碟子、木板、金箔里面，谁也不压着谁。没有容器的，都在画布里面就行。
    @Test(arguments: [SkinID.blueberry, .strawberry, .sheep, .chocolate, .piggy, .balloon, .penguin, .jellyfish, .crab, .capybara, .hedgehog], Board.counts) func portionsSitApartInsideTheirHolder(id: SkinID, count: Int) throws {
        let skin = Skins.skin(id), holder = skin.back(count: count, scheme: .light)?.subject ?? CGRect(x: 0, y: 0, width: Board.side, height: Board.side)
        #expect((skin.wild != nil) == (skin.back(count: count, scheme: .light) == nil))
        let bodies = (0..<count).map { skin.piece($0, of: count).subject }
        for (index, body) in bodies.enumerated() {
            #expect(holder.contains(body), "\(index)")
            if id == .blueberry {
                // 碟子是圆的，还要给碟沿留一点。
                #expect(hypot(body.midX - holder.midX, body.midY - holder.midY) + body.width / 2 <= holder.width / 2 - 12, "\(index)")
            }
            if id == .piggy {
                // 金币没有碟子托着，直接摆在页面上：一枚都不出画布，两枚之间留着空。
                #expect(CGRect(x: 0, y: 0, width: Board.side, height: Board.side).contains(body), "\(index)")
                for other in bodies[(index + 1)...] { #expect(hypot(body.midX - other.midX, body.midY - other.midY) >= body.width + 5, "\(index)") }
            }
            for other in bodies[(index + 1)...] {
                // 方框的角上是空的，挨着的可以重一点。
                let shared = body.intersection(other)
                #expect(shared.isNull || shared.width * shared.height < body.width * body.height * 0.08, "\(index)")
            }
        }
    }

    /// 拿起来的盖子拆成三层：影子留在底下，盖子本身叠上去，要和盖着时的整张照片一样，开始动的那一下才看不出换过。
    @Test(arguments: [SkinID.orange, .blueberry, .strawberry, .pomegranate, .koi, .chocolate], [ColorScheme.light, .dark])
    func aLiftedCoverStartsFromTheSamePicture(id: SkinID, scheme: ColorScheme) throws {
        let cover = try #require(Skins.skin(id).cover(count: 6, scheme: scheme)), photo = try #require(cover.photo)
        #expect(cover.layers.map(\.part) == [.bare, .cast, Cover.shade])
        let parts = try cover.layers.map { try #require(Darkroom.photo($0, scale: Cover.detail($0.part))) }
        let whole = glance(try #require(Darkroom.photo(photo.cell)), side: 48), bare = glance(parts[0], side: 48), cast = glance(parts[1], side: 48)
        for at in stride(from: 0, to: whole.count, by: 4) {
            for channel in at..<at + 4 {
                #expect(abs(bare[channel] + cast[channel] * (1 - bare[at + 3]) - whole[channel]) < 0.1, "\(at) \(channel)")
            }
        }
    }

    /// 没有盖子、自己翻过来的（金币）：还没轮到时每一枚都是另一面，摆的地方、大小和正面一样，翻到一半换照片时才对得上。
    @Test(arguments: SkinID.allCases, Board.counts) func whatTurnsOverHasTwoFacesOfTheSameSize(id: SkinID, count: Int) throws {
        let skin = Skins.skin(id)
        for scheme in [ColorScheme.light, .dark] {
            guard case .turnover? = skin.cover(count: count, scheme: scheme)?.opening else { continue }
            for index in 0..<count {
                let front = skin.piece(index, of: count).lit(skin, scheme), back = try #require(skin.asleep(index, of: count, scheme: scheme)).lit(skin, scheme)
                #expect(front.frame == back.frame && front.subject == back.subject && front.zoom == back.zoom && front.cell != back.cell, "\(index)")
            }
        }
    }

    /// 金币花掉以后只留一点痕迹（12-26 Feong）：没有填色的底，最实的地方也是淡淡的，金币还在时全被盖住。
    @Test(arguments: Board.counts, [ColorScheme.light, .dark]) func aSpentCoinLeavesOnlyATrace(count: Int, scheme: ColorScheme) throws {
        let skin = Skins.skin(.piggy), photo = try #require(skin.back(count: count, scheme: scheme))
        let marks = glance(try #require(Darkroom.photo(photo.cell)), side: 96).enumerated().filter { $0.offset % 4 == 3 }.map(\.element)
        #expect(marks.max()! < 0.4 && marks.max()! > 0.03 && marks.reduce(0, +) / Double(marks.count) < 0.03, "\(marks.max()!)")
    }

    /// 这么大的一块板子画在这种颜色的页面上，每个像素有多亮（照人眼看，0…1）。
    @MainActor private func brightness(_ board: Board, size: CGFloat, still: Bool = false, flat: Bool = false, on skin: any Skin, scheme: ColorScheme) throws -> [Double] {
        let renderer = ImageRenderer(content: board.background(skin.palette.backdrop(scheme)).environment(\.colorScheme, scheme)
            .environment(\._accessibilityReduceMotion, still).environment(\.flat, flat).environment(\.photoScale, Board.photoScale(size: size, displayScale: 3)))
        renderer.scale = 3
        let image = try #require(renderer.cgImage), space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let canvas = try #require(CGContext(data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: space,
                                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        canvas.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        func linear(_ byte: UInt8) -> Double { pow((Double(byte) / 255 + 0.055) / 1.055, 2.4) }
        return stride(from: 0, to: bytes.count, by: 4).map { 0.2126 * linear(bytes[$0]) + 0.7152 * linear(bytes[$0 + 1]) + 0.0722 * linear(bytes[$0 + 2]) }
    }

    /// 差得最多的那个像素差多少。
    private func apart(_ a: [Double], _ b: [Double]) -> Double { zip(a, b).map { abs($0 - $1) }.max()! }

    /// 小组件里不用立体的旋转（`flat`）：停着时和 App 里画得一样，花掉几份的、还没轮到的都是。
    @MainActor @Test(arguments: [ColorScheme.light, .dark]) func coinsLookTheSameWithoutTurningInDepth(scheme: ColorScheme) throws {
        let skin = Skins.skin(.piggy)
        for board in [Board(skin: skin, count: 9, spent: [0, 1, 5], size: 150), Board(skin: skin, count: 9, spent: [], size: 90, closed: true)] {
            let app = try brightness(board, size: board.size, on: skin, scheme: scheme), widget = try brightness(board, size: board.size, flat: true, on: skin, scheme: scheme)
            #expect(apart(app, widget) < 0.02, "\(board.size) \(apart(app, widget))")
        }
    }

    /// 痕迹在小组件里也要看得出来（12-26：原来那么淡，浅色的小号小组件上几乎看不见），App 里的页面还是那么淡。
    @MainActor @Test(arguments: Board.counts, [ColorScheme.light, .dark]) func theTraceShowsInWidgetsAndStaysFaintInTheApp(count: Int, scheme: ColorScheme) throws {
        let skin = Skins.skin(.piggy)
        /// 痕迹最深、最亮的地方和页面差多少，1 是没有差别。
        func contrast(_ size: CGFloat) throws -> Double {
            let seen = try brightness(Board(skin: skin, count: count, spent: Set(0..<count), size: size), size: size, on: skin, scheme: scheme), page = seen[0]
            return max((page + 0.05) / (seen.min()! + 0.05), (seen.max()! + 0.05) / (page + 0.05))
        }
        let small = try contrast(100), medium = try contrast(150), page = try contrast(Board.side)
        #expect(small > 1.7 && medium > 1.6 && page < 1.6, "\(small) \(medium) \(page)")
    }

    /// 减弱动态效果时不翻面，一面淡出、一面淡进：停着时和平时一样，换到一半影子也不会重一层。
    @MainActor @Test(arguments: [ColorScheme.light, .dark]) func fadingFromOneFaceToTheOtherKeepsTheShadow(scheme: ColorScheme) throws {
        let skin = Skins.skin(.piggy)
        func seen(_ open: Double, still: Bool) throws -> [Double] {
            var board = Board(skin: skin, count: 6, spent: [], size: 200, closed: open == 0)
            board.opened = open
            return try brightness(board, size: 200, still: still, on: skin, scheme: scheme)
        }
        let back = try seen(0, still: false), front = try seen(1, still: false)
        let rest = (apart(try seen(0, still: true), back), apart(try seen(1, still: true), front))
        #expect(rest.0 < 0.01 && rest.1 < 0.01, "\(rest)")
        let half = try seen(0.5, still: true)
        #expect(half != back && half != front)
        // 每个像素都在两面之间。
        let off = half.indices.map { max(min(back[$0], front[$0]) - half[$0], half[$0] - max(back[$0], front[$0]), 0) }.max()!
        #expect(off < 0.03, "\(off)")
    }

    /// 底色就是水、草地、天的平均颜色：App 里活的那片淡进来时，看不出底下换过。
    @MainActor @Test(arguments: SkinID.allCases.filter { Skins.skin($0).wild != nil }, [ColorScheme.light, .dark]) func theBackdropIsTheColorOfTheScene(id: SkinID, scheme: ColorScheme) throws {
        let skin = Skins.skin(id), photo = try #require(skin.scene(scheme))
        let scene = glance(try #require(Darkroom.photo(photo.cell)), side: 1), flat = skin.palette.backdrop(scheme).resolve(in: EnvironmentValues())
        for (seen, own) in zip(scene, [flat.red, flat.green, flat.blue]) { #expect(abs(seen - Double(own)) < 0.015, "\(scene.map { Int(($0 * 255).rounded()) })") }
    }

    /// 月历小组件里圈出今天的那一块，在哪款的地上都看得出来，深浅色都是。
    @MainActor @Test(arguments: SkinID.allCases, [ColorScheme.light, .dark]) func todayStandsOutInTheCalendar(id: SkinID, scheme: ColorScheme) {
        let palette = Skins.skin(id).palette, ground = palette.backdrop(scheme).resolve(in: EnvironmentValues()), spot = palette.spot(scheme).resolve(in: EnvironmentValues())
        let away = spot.opacity * hypot(hypot(spot.red - ground.red, spot.green - ground.green), spot.blue - ground.blue)
        #expect(away > 0.115, "\(away)")
    }

    /// 小组件里板子画得小，照片只读那么大：大小是原样的那几成，一个文件里并排的几格照样一格一格分得开，
    /// 透明的地方照样透明，缩到一样大看和原样一样。
    @Test(arguments: SkinID.allCases) func photosCanBeReadSmallForWidgets(id: SkinID) throws {
        let skin = Skins.skin(id), count = 7
        var cells = [ColorScheme.light, .dark].flatMap { [skin.back(count: count, scheme: $0), skin.scene($0)].compactMap { $0?.cell } }
        cells += (0..<count).map { skin.piece($0, of: count).cell } + [skin.cover(count: count, scheme: .light)?.photo?.cell].compactMap { $0 }
        for cell in cells {
            let full = try #require(Darkroom.photo(cell)), small = try #require(Darkroom.photo(cell, scale: 0.3))
            // 长边是凑整的，短边由解码器定，有的照片它只给双数，所以最多差两个像素。画的时候放进固定的框里，看不出来。
            #expect(abs(Double(small.width) - Double(full.width) * 0.3) < 2, "\(cell)")
            #expect(abs(Double(small.height) - Double(full.height) * 0.3) < 2, "\(cell)")
            let a = glance(full), b = glance(small)
            // 边上半透明的影子，缩的时候差一点像素就差一点（企鹅黑白分明，差得最多），所以不要求一模一样。格子切歪了、透明的地方没了，差得远比这多。
            #expect(zip(a, b).allSatisfy { abs($0 - $1) < 0.13 }, "\(cell)")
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
        // 画得比拍的时候大的多读一点，画得小的少读一点；读原样的一直读原样。
        #expect(Board.photoScale(0.35, zoom: 1) == 0.35)
        #expect(Board.photoScale(0.35, zoom: 1.2) == 0.45)
        #expect(Board.photoScale(0.35, zoom: 0.75) == 0.3)
        #expect(Board.photoScale(0.9, zoom: 1.2) == 1)
        #expect(Board.photoScale(1, zoom: 0.75) == 1)
    }

    /// 还没轮到的日子盖得严：这一天的每一份都在盖子底下；盖子不比板子本身占得更大（皮夹本来就比画布高一点）。
    @Test(arguments: SkinID.allCases, Board.counts) func coversHideEveryPortion(id: SkinID, count: Int) {
        let skin = Skins.skin(id)
        for scheme in [ColorScheme.light, .dark] {
            guard let photo = skin.cover(count: count, scheme: scheme)?.photo else { continue }
            let room = CGRect(x: 0, y: 0, width: Board.side, height: Board.side).union(skin.back(count: count, scheme: scheme)?.subject ?? .null)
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
        case .water, .open: Heap.open
        case .safe: Heap.safe
        case .pig: Heap.pig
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
    @MainActor @Test(arguments: StoreKind.allCases) func onlyWhatFitsFallsIn(kind: StoreKind) {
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
