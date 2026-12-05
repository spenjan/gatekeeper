import SwiftUI

#if DEBUG
extension OkieScenes {
    static var okiePage: [String: () -> AnyView] {
        [
            "Calib": { AnyView(Calibration()) },
            "Okie-Launch": { AnyView(LaunchMock()) },
        ]
    }
}

/// What iOS draws from the UILaunchScreen keys: LaunchPaper, and LaunchOkie centred on the
/// whole screen. Built from the same assets, so the comparison checks the assets.
private struct LaunchMock: View {
    var body: some View {
        Color("LaunchPaper")
            .overlay { Image("LaunchOkie") }
            .ignoresSafeArea()
    }
}

/// Line-height check against Chrome: two lines in each mode, box shows the frame.
private struct Calibration: View {
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(0..<4, id: \.self) { mode in
                VStack(alignment: .leading, spacing: 10) {
                    sample(mode, 52, 1.05)
                    sample(mode, 30, 1.05)
                }
            }
        }
        .padding(.top, 100).padding(.leading, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.white)
    }

    @ViewBuilder func sample(_ mode: Int, _ size: CGFloat, _ lh: CGFloat) -> some View {
        let natural = size * 1.354
        let t = Text("Hxg\nHgy").font(.custom(OkieFonts.hand, fixedSize: size)).foregroundStyle(.black)
        Group {
            switch mode {
            case 0: t.lineHeight(.exact(points: size * lh))
            case 1: CSSText(text: "Hxg\nHgy", font: OkieFonts.uiHand(size), lineHeight: size * lh, color: .black)
            case 2: CSSText(text: "Hxg\nHgy", font: OkieFonts.uiHand(size), lineHeight: size * lh, color: .black)
            default: t.padding(.vertical, -(natural - size * lh) / 2)
            }
        }
        .background(Color.red.opacity(0.3))
    }
}
#endif
