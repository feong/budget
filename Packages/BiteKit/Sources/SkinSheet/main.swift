import AppKit
import BiteCore
import BiteSkins
import SwiftUI

/// 把皮肤导出成图片：`swift run SkinSheet <输出文件夹>`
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
            HStack(spacing: 40) {
                ForEach([4, 40, 160], id: \.self) { saved in
                    StoreView(skin: skin, portions: saved)
                }
            }
        }
        .padding(40)
        .background(skin.palette.backdrop(scheme))
        .environment(\.colorScheme, scheme)
    }
}

let folder = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "sheets", isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for id in SkinID.allCases {
    for (scheme, name) in [(ColorScheme.light, "light"), (.dark, "dark")] {
        let renderer = ImageRenderer(content: Sheet(skin: Skins.skin(id), scheme: scheme))
        guard let image = renderer.cgImage,
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { fatalError("Could not draw \(id)") }
        try data.write(to: folder.appending(path: "\(id.rawValue)-\(name).png"))
    }
}
