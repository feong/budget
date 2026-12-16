import AppKit
import SwiftUI

let screen = CGSize(width: 393, height: 780)

enum Scene: String, CaseIterable { case orange, sheep, cash, safe }

struct ScreenView: View {
    var look: Look
    var scene: Scene

    private var backdrop: Color {
        switch (scene, look) {
        case (.orange, .flat): Color(0xFFEFD6)
        case (.orange, _): Color(0xFDF8F0)
        case (.sheep, .flat): Color(0xDCEBCB)
        case (.sheep, _): Color(0xF3F7EC)
        case (_, .flat): Color(0xE1E8E6)
        case (_, _): Color(0xF5F7F7)
        }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            backdrop
            switch scene {
            case .orange:
                OrangeView(look: look, gone: [0, 1, 2]).position(x: 196, y: 285)
                OrangeView(look: look, radius: 92).position(x: 462, y: 285).opacity(0.75)
                JarView(look: look).position(x: 196, y: 838)
            case .sheep:
                Ellipse().fill(look == .line ? Color(0xEAF2DB) : Color(look == .soft ? 0xE2EDCF : 0xC4DDA6))
                    .frame(width: 1500, height: 1500).position(x: 196, y: 930)
                FlockView(look: look, gone: [6, 7, 8]).position(x: 198, y: 300)
                FenceView(look: look).position(x: 196, y: 760)
            case .cash:
                WalletView(look: look).position(x: 190, y: 278)
                WalletView(look: look, gone: 0).scaleEffect(0.66).position(x: 468, y: 278).opacity(0.75)
                SafeTopView(look: look).position(x: 196, y: 830)
            case .safe:
                SafeView(look: look).position(x: 204, y: 370)
            }
            if scene == .safe {
                VStack(spacing: 4) {
                    Text("存下").font(.system(size: 16, weight: .medium)).foregroundStyle(inkColor.opacity(0.5))
                    Text("¥1,240").font(look.numeral(50)).foregroundStyle(inkColor)
                }
                .position(x: 196, y: 130)
                month.position(x: 196, y: 635)
            } else {
                VStack(spacing: 0) {
                    Text("6").font(look.numeral(92)).foregroundStyle(inkColor)
                    Text("¥120").font(.system(size: 19, weight: .medium, design: look == .line ? .serif : .rounded)).foregroundStyle(inkColor.opacity(0.5))
                }
                .position(x: 196, y: 575)
            }
        }
        .frame(width: screen.width, height: screen.height)
        .clipShape(RoundedRectangle(cornerRadius: 46, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 46, style: .continuous).stroke(.black.opacity(0.12), lineWidth: 1))
    }

    private var month: some View {
        let saved = [3, 2, 0, 5, 4, 1, 3, 2, 4, 0, 3, 6, 2, 1, 3]
        return VStack(spacing: 12) {
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: 13) {
                    ForEach(0..<7, id: \.self) { col in
                        let i = row * 7 + col
                        ZStack {
                            if i < saved.count, saved[i] > 0 {
                                let r = 10 + CGFloat(saved[i]) * 1.4
                                Inked(path: circle(CGPoint(x: 18, y: 18), r), tone: Tone(light: Color(0xCFE8D6), base: Color(0xA9D3B8), dark: Color(0x3F7A59)), look: look, lift: 0.2, lineWidth: 1.2)
                                Text("\(saved[i])").font(look.numeral(14)).foregroundStyle(Color(0x235239))
                            } else {
                                Circle().fill(inkColor.opacity(0.14)).frame(width: 5, height: 5)
                            }
                        }
                        .frame(width: 36, height: 36)
                    }
                }
            }
        }
    }
}

struct Sheet: View {
    var looks: [Look]
    var scenes: [Scene]

    var body: some View {
        VStack(spacing: 44) {
            ForEach(looks, id: \.self) { look in
                VStack(alignment: .leading, spacing: 18) {
                    Text(look.title).font(.system(size: 34, weight: .semibold)).foregroundStyle(inkColor)
                    HStack(spacing: 32) {
                        ForEach(scenes, id: \.self) { ScreenView(look: look, scene: $0) }
                    }
                }
            }
        }
        .padding(48)
        .background(Color(0xE9E7E3))
        .environment(\.colorScheme, .light)
    }
}

@MainActor func export(_ view: some View, to url: URL, scale: CGFloat) throws {
    let renderer = ImageRenderer(content: view)
    renderer.scale = scale
    guard let image = renderer.cgImage,
          let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { throw CocoaError(.fileWriteUnknown) }
    try data.write(to: url)
    print(url.path, image.width, image.height)
}

let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "out", isDirectory: true)
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for look in Look.allCases {
    try export(Sheet(looks: [look], scenes: Scene.allCases), to: out.appending(path: "\(look.rawValue).png"), scale: 1.2)
}
try export(Sheet(looks: Look.allCases, scenes: Scene.allCases), to: out.appending(path: "all.png"), scale: 1)
