import AppKit
import BiteCore
import BiteSkins
import SwiftUI

/// 把皮肤导出成图片：`swift run SkinSheet <输出文件夹> [放大几倍]`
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
        }
        .padding(40)
        .background(skin.palette.backdrop(scheme))
        .environment(\.colorScheme, scheme)
    }

    private func covered(count: Int, opened: Double) -> some View {
        var board = Board(skin: skin, count: count, spent: [], size: 260, closed: true)
        board.opened = opened
        return board
    }
}

let words = CommandLine.arguments.dropFirst()
let folder = URL(fileURLWithPath: words.first ?? "sheets", isDirectory: true)
let zoom = words.dropFirst().first.flatMap(Double.init) ?? 1
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for id in SkinID.allCases {
    for (scheme, name) in [(ColorScheme.light, "light"), (.dark, "dark")] {
        let renderer = ImageRenderer(content: Sheet(skin: Skins.skin(id), scheme: scheme))
        renderer.scale = zoom
        guard let image = renderer.cgImage,
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { fatalError("Could not draw \(id)") }
        try data.write(to: folder.appending(path: "\(id.rawValue)-\(name).png"))
    }
}
