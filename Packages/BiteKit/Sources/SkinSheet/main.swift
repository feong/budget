import AppKit
import BiteCore
import BiteSkins
import Metal
import SwiftUI

/// 把皮肤导出成图片：`swift run SkinSheet <输出文件夹> [放大几倍] [只要哪几种皮肤…]`；`swift run SkinSheet icon <输出文件夹>` 画 App 图标；
/// `swift run SkinSheet open <输出文件夹> <皮肤> [几份] [从百分之几] [到百分之几]` 画盖子从盖着到打开的十二步；
/// `swift run SkinSheet lagoon <输出文件夹> [几份] [存了几条] [动几秒]` 画锦鲤那片水，`meadow` 画小羊那片草地，`sky` 画热气球那片天，`snow` 画企鹅那片雪地，`sea` 画水母那片海，`beach` 画螃蟹那片沙滩，`onsen` 画水豚那池温泉，`grove` 画刺猬那地落叶。
struct Sheet: View {
    var skin: any Skin
    var scheme: ColorScheme

    var body: some View {
        VStack(spacing: 24) {
            ForEach([3, 7], id: \.self) { first in
                HStack(spacing: 24) {
                    ForEach(first..<first + 4, id: \.self) { count in
                        VStack(spacing: 4) {
                            Board(skin: skin, count: count, spent: Set(0..<(count / 3)), size: 260)
                            Text("\(count - count / 3) / \(count)")
                                .font(.system(size: 20, weight: .semibold, design: .rounded))
                                .foregroundStyle(skin.palette.ink(scheme))
                        }
                    }
                }
            }
            // 还没轮到的日子：盖着、打开到三成、打开到六成。
            HStack(spacing: 24) {
                ForEach([0.0, 0.3, 0.6], id: \.self) { opened in
                    VStack(spacing: 4) {
                        covered(count: 5, opened: opened)
                        Text(opened == 0 ? "closed" : "\(Int(opened * 100))%")
                            .font(.system(size: 20, weight: .semibold, design: .rounded))
                            .foregroundStyle(skin.palette.ink(scheme))
                    }
                }
                covered(count: 9, opened: 0)
            }
            HStack(spacing: 40) {
                // 160 份哪种都装不下，画出来的是装满的样子。
                ForEach([4, 20, 160], id: \.self) { saved in
                    StoreView(skin: skin, portions: saved)
                }
                // 零点结算时开着的样子。
                StoreView(skin: skin, portions: 12, open: true)
            }
            if skin.wild == .water { Lilies(skin: skin) }
        }
        .padding(40)
        .background { Backdrop(skin: skin) }
        .environment(\.colorScheme, scheme)
    }

    private func covered(count: Int, opened: Double) -> some View {
        var board = Board(skin: skin, count: count, spent: [], size: 260, closed: true)
        board.opened = opened
        return board
    }
}

/// 盖子从盖着到打开的十二步，看中间有没有露馅。
struct Opening: View {
    var skin: any Skin
    var count: Int
    var range: ClosedRange<Double>
    var scheme: ColorScheme

    var body: some View {
        VStack(spacing: 10) {
            ForEach(0..<2, id: \.self) { row in
                HStack(spacing: 10) {
                    ForEach(0..<6, id: \.self) { column in
                        let opened = range.lowerBound + (range.upperBound - range.lowerBound) * Double(row * 6 + column) / 11
                        VStack(spacing: 2) {
                            step(opened)
                            Text("\(Int(opened * 100))%").font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(skin.palette.ink(scheme))
                        }
                    }
                }
            }
        }
        .padding(20)
        .background { Backdrop(skin: skin) }
        .environment(\.colorScheme, scheme)
    }

    private func step(_ opened: Double) -> some View {
        var board = Board(skin: skin, count: count, spent: [], size: 280, closed: true)
        board.opened = opened
        return board
    }
}

/// App 图标：照片的橘子切成 8 瓣、吃掉一瓣，摆在今天画面的底色正中，1024 × 1024（12-19 换掉原来 Pillow 画的平面橘子）。
/// 深色那版是晚上的样子（底色深，橘子照着月光）。着色那版由 `Design/AppIcon/make_icon.py` 把深色那版转成灰的。
struct Icon: View {
    var scheme: ColorScheme

    var body: some View {
        let skin = Skins.skin(.orange)
        Board(skin: skin, count: 8, spent: [1], size: 930)
            .offset(y: 4)
            .frame(width: 1024, height: 1024)
            .background(skin.palette.backdrop(scheme))
            .environment(\.colorScheme, scheme)
    }
}

/// 画成图，写成 PNG。
@MainActor func write(_ view: some View, scale: Double, to url: URL) throws {
    let renderer = ImageRenderer(content: view)
    renderer.scale = scale
    guard let image = renderer.cgImage else { fatalError("Could not draw \(url.lastPathComponent)") }
    try save(image, to: url)
}

/// 没有容器的皮肤待的地方：先照着动几秒，再拍。今天、存放处、镜头走到一半，还没轮到的那天，浅色、深色各一张。
@MainActor func wild(_ kind: Wild.Kind, _ folder: URL, count: Int, stored: Int, seconds: Double) async throws {
    let place = kind.habitat()
    guard let device = MTLCreateSystemDefaultDevice(), let draw = await place.painter(on: device) else { fatalError("Could not start Metal") }
    let size = CGSize(width: 402, height: 874), today = Day(2026, 12, 24)
    place.arrange(.init(size: size, leaf: CGPoint(x: 201, y: 340), leafRadius: 165, words: CGRect(x: 90, y: 560, width: 222, height: 130),
                        clear: CGRect(x: 0, y: 200, width: 402, height: 330), floor: size.height))
    place.lens.along = Double(today.number)
    place.fill(.init(pages: [.init(day: today, count: count, gone: []), .init(day: today + 1, count: count, gone: [], closed: true)], stored: stored))
    var now = 0.0
    func go(_ seconds: Double) {
        let end = now + seconds
        while now < end {
            now += 1 / 60
            place.advance(to: now)
        }
    }
    go(seconds)
    for (rise, ahead, name) in [(0.0, 0.0, "today"), (0, 0.4, "turning"), (0, 1, "tomorrow"), (0.5, 0, "between"), (1.0, 0, "store")] {
        place.lens.rise = rise
        place.lens.along = Double(today.number) + ahead
        go(name == "today" ? 0.1 : 3)
        for (night, scheme) in [(0.0, "light"), (1.0, "dark")] {
            place.night = night
            guard let image = Easel.picture(size, scale: 3, device, draw) else { fatalError("Could not draw") }
            try save(image, to: folder.appending(path: "\(kind)-\(name)-\(scheme).png"))
        }
    }
}

/// 写成 PNG。
func save(_ image: CGImage, to url: URL) throws {
    guard let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { fatalError("Could not write \(url.lastPathComponent)") }
    try data.write(to: url)
}

var words = CommandLine.arguments.dropFirst()
// `swift run SkinSheet icon <输出文件夹>`：只画 App 图标的浅色、深色两版。
if words.first == "icon" {
    words = words.dropFirst()
    let folder = URL(fileURLWithPath: words.first ?? "icon", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try write(Icon(scheme: .light), scale: 1, to: folder.appending(path: "AppIcon.png"))
    try write(Icon(scheme: .dark), scale: 1, to: folder.appending(path: "AppIcon-Dark.png"))
    exit(0)
}
// `swift run SkinSheet open <输出文件夹> <皮肤> [几份] [从百分之几] [到百分之几]`：盖子打开的十二步，浅色、深色各一张。
if words.first == "open" {
    words = words.dropFirst()
    let folder = URL(fileURLWithPath: words.first ?? "sheets", isDirectory: true)
    guard let id = words.dropFirst().first.flatMap(SkinID.init) else { fatalError("Which skin?") }
    let numbers = words.dropFirst(2).compactMap(Double.init), count = numbers.first.map { Int($0) } ?? 6
    let range = numbers.count > 2 ? numbers[1] / 100...numbers[2] / 100 : 0...1
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for (scheme, name) in [(ColorScheme.light, "light"), (.dark, "dark")] {
        try write(Opening(skin: Skins.skin(id), count: count, range: range, scheme: scheme), scale: 1, to: folder.appending(path: "\(id.rawValue)-open-\(count)-\(name).png"))
    }
    exit(0)
}
// `swift run SkinSheet lagoon <输出文件夹> [几份] [存了几条] [动几秒]`、`swift run SkinSheet meadow …`、`swift run SkinSheet sky …`、`swift run SkinSheet snow …`、`swift run SkinSheet sea …`、`swift run SkinSheet beach …`、`swift run SkinSheet onsen …`、`swift run SkinSheet grove …`。
if let word = words.first, let kind = ["lagoon": Wild.Kind.water, "meadow": .meadow, "sky": .sky, "snow": .snow, "sea": .sea, "beach": .beach, "onsen": .onsen, "grove": .grove][word] {
    words = words.dropFirst()
    let folder = URL(fileURLWithPath: words.first ?? "sheets", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let numbers = words.dropFirst().compactMap(Double.init)
    try await wild(kind, folder, count: numbers.first.map { Int($0) } ?? 6, stored: numbers.count > 1 ? Int(numbers[1]) : 24, seconds: numbers.count > 2 ? numbers[2] : 6)
    exit(0)
}
let folder = URL(fileURLWithPath: words.first ?? "sheets", isDirectory: true)
let zoom = words.dropFirst().first.flatMap(Double.init) ?? 1
let wanted = words.dropFirst(2).compactMap(SkinID.init)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for id in wanted.isEmpty ? SkinID.allCases : wanted {
    for (scheme, name) in [(ColorScheme.light, "light"), (.dark, "dark")] {
        try write(Sheet(skin: Skins.skin(id), scheme: scheme), scale: zoom, to: folder.appending(path: "\(id.rawValue)-\(name).png"))
    }
}
