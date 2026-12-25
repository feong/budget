import BiteCore
import BiteSkins
import SwiftUI

/// 新用户的引导（12-24 Feong）：第一次设置好，接着在真的今天上练三步：花了钱点掉一份，点错了放回去，剩下的看着它存进去。
/// 不做欢迎页：板子、数字、存放处都是平时那些，只多了这个文件里的两样——顶上两行字、底下一个按钮。
/// 练到哪一步、练手的账在 `Budget.lesson`，什么时候开始、最后一步怎么演在 `CanvasView` 的「引导」一节。

/// 顶上两行字：这一步做什么、怎么做。
struct GuideWords: View {
    var lesson: Budget.Lesson
    var skin: any Skin

    @Environment(\.colorScheme) private var scheme
    @Environment(\.quiet) private var quiet

    var body: some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("guide-title")
            hint
                .font(.subheadline.weight(.medium))
                .opacity(quiet)
                .accessibilityIdentifier("guide-hint")
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .background {
            if let glow = skin.palette.glow(scheme) { Capsule().fill(glow).padding(.horizontal, -18).padding(.vertical, -8).blur(radius: 12) }
        }
        .foregroundStyle(skin.palette.ink(scheme))
        .fontDesign(.rounded)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity)
        // 换了一步，旁白的光标还停在板子上，不会自己过来：等它报完数，念出来。
        .task {
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            let note = lesson == .spend ? " " + String(localized: "guide.practice") : ""
            AccessibilityNotification.Announcement(String(localized: title) + note).post()
        }
    }

    private var title: LocalizedStringResource {
        switch lesson {
        case .spend: "guide.spend.title"
        case .putBack: "guide.putBack.title"
        case .save: "guide.save.title"
        }
    }

    private var hint: Text {
        switch lesson {
        case .spend: Text("guide.spend.hint")
        // 板子上点空出来的地方就放回；钞票和没有容器的几种没有空位可点，只能靠数字右边的按钮。
        case .putBack where skin.wild == nil && !skin.drawsUp: Text("guide.putBack.gap")
        case .putBack:
            Text("guide.putBack.button \(Image(systemName: "arrow.uturn.backward"))")
                .accessibilityLabel(Text("guide.putBack.button \(Text("undo"))"))
        case .save: Text("guide.save.hint")
        }
    }
}

/// 数字和罐子中间的一个按钮：练的时候是「跳过」，剩下的都存进去了换成「开始用」。两样都是回到真的账。
/// 用点按手势而不用 Button，理由同回退按钮（见 `CanvasView.undoButton`）。
struct GuideButton: View {
    /// 三步都走完了。
    var done: Bool
    var skin: any Skin
    /// 「开始用」多高。小屏幕上那里很窄。
    var height: CGFloat
    var tap: () -> Void

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let ink = skin.palette.ink(scheme)
        Text(done ? "guide.start" : "guide.skip")
            .font(.system(size: done ? 17 : 16, weight: .semibold, design: .rounded))
            .foregroundStyle(done ? skin.palette.backdrop(scheme) : ink.opacity(0.7))
            .frame(width: done ? 200 : nil, height: done ? height : 34)
            .padding(.horizontal, done ? 0 : 18)
            .background { Capsule().fill(done ? ink : skin.palette.plate(scheme)) }
            // 按得到的地方比看得见的高一点。
            .contentShape(Rectangle().inset(by: -6))
            .onTapGesture(perform: tap)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(done ? "guide.start" : "guide.skip")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, tap)
            .accessibilityIdentifier(done ? "guide-start" : "guide-skip")
    }
}
