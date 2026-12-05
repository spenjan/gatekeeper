import SwiftUI

/// Okie's moods. Only the eyes, mouth, right arm and the little marks change between them.
enum OkieMood: String, CaseIterable {
    case hello, listening, thinking, okay, hmm, napping

    /// What VoiceOver says for Okie in this mood.
    var spoken: String {
        switch self {
        case .hello: "Okie, waving hello"
        case .listening: "Okie, listening"
        case .thinking: "Okie, thinking"
        case .okay: "Okie, happy"
        case .hmm: "Okie, not so sure"
        case .napping: "Okie, napping"
        }
    }
}

/// Which crayon Okie is drawn in.
enum OkieInk: String {
    /// Blue lines on sunny (light theme).
    case blue
    /// Cream lines on sunny (dark theme).
    case cream
    /// Blue lines on white with a sunny hatch: the Okie on the sunny tally card.
    case white
}

/// Okie, always moving. The chalk drawing is cut into layers (fill, lines, eyes, mouth, right
/// arm, marks); each mood loops a small snappy motion on those layers and every awake mood
/// blinks. The drawing itself never morphs. With Reduce Motion on, Okie only blinks.
struct OkieView: View {
    var mood: OkieMood
    /// Width in points. Height follows the drawing (150/220 of the width).
    var width: CGFloat
    var ink: OkieInk? = nil
    /// Holds still in its rest pose, for the few places that must not move.
    var still = false

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Each Okie starts its loop at a random point so two Okies never blink together.
    @State private var phase = Double.random(in: 0..<12)
    @State private var start = Date.now
    @State private var shownMood: OkieMood?
    @State private var popAt: Date?

    private var height: CGFloat { (width * 150 / 220).rounded(.down) }
    private var resolvedInk: OkieInk { ink ?? (scheme == .dark ? .cream : .blue) }

    var body: some View {
        Group {
            if still || OkieMotion.frozen {
                layers(time: nil, pop: 1)
            } else {
                TimelineView(.animation) { context in
                    let t = context.date.timeIntervalSince(start) + phase
                    layers(time: t, pop: popScale(at: context.date))
                }
            }
        }
        .frame(width: width, height: height)
        .accessibilityElement()
        .accessibilityLabel(mood.spoken)
        .accessibilityAddTraits(.isImage)
        .onChange(of: mood) { _, _ in popAt = .now }
    }

    /// One pop of the whole body when the mood changes: 0.92, 1.04, 1 in 220ms.
    private func popScale(at date: Date) -> CGFloat {
        guard let popAt, !reduceMotion else { return 1 }
        let p = date.timeIntervalSince(popAt) / 0.22
        guard p < 1 else { return 1 }
        return Track.eval([(0, 0.92), (0.5, 1.04), (1, 1)], p, ease: .snap)
    }

    private func layers(time: Double?, pop: CGFloat) -> some View {
        let s = min(width / 232, height / 160)
        let ox = (width - 232 * s) / 2 + 6 * s
        let oy = (height - 160 * s) / 2 + 6 * s
        let motion = time.map { OkieMotion(mood: mood, time: $0, reduceMotion: reduceMotion) } ?? .rest
        let names = OkieGeometry.layers[mood.rawValue] ?? []
        return ZStack(alignment: .topLeading) {
            ForEach(names, id: \.self) { part in
                let asset = "okie-\(mood.rawValue)-\(resolvedInk.rawValue)-\(part)"
                if let r = OkieGeometry.rects[asset] {
                    let pose = motion.pose(for: part)
                    let local = { (p: CGPoint) in UnitPoint(x: (p.x - r.minX) / r.width, y: (p.y - r.minY) / r.height) }
                    let own = OkieGeometry.boxes["\(mood.rawValue)-\(part)"].map { CGPoint(x: $0.midX, y: $0.midY) }
                        ?? CGPoint(x: r.midX, y: r.midY)
                    Image(asset)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: r.width * s, height: r.height * s)
                        // The part's own move, about its own centre (or the arm's root).
                        .scaleEffect(x: pose.partScale.width, y: pose.partScale.height, anchor: local(own))
                        .scaleEffect(pose.partUniform, anchor: local(own))
                        .rotationEffect(.degrees(pose.partRotate), anchor: local(OkieMotion.armRoot))
                        .offset(x: pose.partOffset.width * s, y: pose.partOffset.height * s)
                        .opacity(pose.opacity)
                        // Eyes and mouth move together as the look.
                        .offset(x: pose.look.width * s, y: pose.look.height * s)
                        // The whole body, about Okie's feet.
                        .scaleEffect(x: motion.body.scale.width * pop, y: motion.body.scale.height * pop,
                                     anchor: local(OkieMotion.feet))
                        .rotationEffect(.degrees(motion.body.rotate), anchor: local(OkieMotion.feet))
                        .offset(x: motion.body.offset.width * s, y: motion.body.offset.height * s)
                        .offset(x: ox + r.minX * s, y: oy + r.minY * s)
                }
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
    }
}

/// Screenshot comparisons freeze every Okie in its rest pose.
extension OkieMotion {
    static var frozen: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "OkieFrozen")
        #else
        false
        #endif
    }
}

// MARK: - Motion

/// The keyframes from the brand book (`okie_anim.py`), evaluated by hand so every part can
/// follow its own clock. Units are Okie's drawing units; angles are degrees.
struct OkieMotion {
    struct Body { var offset = CGSize.zero; var scale = CGSize(width: 1, height: 1); var rotate: Double = 0 }
    struct Pose {
        var partOffset = CGSize.zero
        var partScale = CGSize(width: 1, height: 1)
        var partUniform: CGFloat = 1
        var partRotate: Double = 0
        var opacity: Double = 1
        var look = CGSize.zero
    }

    static let feet = CGPoint(x: 110, y: 146)
    static let armRoot = CGPoint(x: 167.7, y: 72.1)

    var body = Body()
    var look = CGSize.zero
    var blink: CGFloat = 1
    var mouthScaleX: CGFloat = 1
    var arm: Double = 0
    var extraPoses: [(offset: CGSize, scale: CGFloat, opacity: Double)] = []

    static let rest = OkieMotion()

    func pose(for part: String) -> Pose {
        var p = Pose()
        switch part {
        case "eyes":
            p.partScale = CGSize(width: 1, height: blink)
            p.look = look
        case "mouth":
            p.partScale = CGSize(width: mouthScaleX, height: 1)
            p.look = look
        case "rarm":
            p.partRotate = arm
        default:
            if part.hasPrefix("extra"), let i = Int(part.dropFirst(5)), i < extraPoses.count {
                let e = extraPoses[i]
                p.partOffset = e.offset
                p.partUniform = e.scale
                p.opacity = e.opacity
            }
        }
        return p
    }

    init() {}

    init(mood: OkieMood, time t: Double, reduceMotion: Bool) {
        // Every awake mood blinks: one blink, then a quick double, about every 4 seconds.
        if mood != .napping {
            let p = Track.progress(t, 4.4)
            blink = Track.eval([(0, 1), (0.40, 1), (0.415, 0.08), (0.43, 1), (0.80, 1), (0.815, 0.08), (0.83, 1),
                                (0.845, 1), (0.86, 0.08), (0.875, 1), (1, 1)], p, ease: .linear)
        }
        if reduceMotion { return }
        switch mood {
        case .hello:
            let p = Track.progress(t, 2.6)
            body.offset.height = Track.eval([(0, 0), (0.03, 0), (0.07, -5), (0.12, 0), (1, 0)], p)
            body.scale = CGSize(width: Track.eval([(0, 1), (0.03, 1.04), (0.07, 0.98), (0.12, 1), (1, 1)], p),
                                height: Track.eval([(0, 1), (0.03, 0.95), (0.07, 1.03), (0.12, 1), (1, 1)], p))
            arm = Track.eval([(0, 0), (0.06, -20), (0.12, 8), (0.18, -20), (0.24, 8), (0.30, -20), (0.40, 0), (1, 0)], p)
            let o = Track.eval([(0, 0), (0.03, 0), (0.06, 1), (0.30, 1), (0.36, 0), (1, 0)], p)
            let s = Track.eval([(0, 0.5), (0.03, 0.5), (0.06, 1), (0.30, 1), (0.36, 0.5), (1, 0.5)], p)
            extraPoses = [(.zero, s, o)]
        case .listening:
            let p = Track.progress(t, 4)
            body.rotate = Track.eval([(0, 0), (0.38, 0), (0.43, -3.5), (0.87, -3.5), (0.92, 0), (1, 0)], p)
            look.height = Track.eval([(0, 0), (0.60, 0), (0.64, 2.5), (0.68, 2.5), (0.72, 0), (1, 0)], p)
        case .thinking:
            let pe = Track.progress(t, 3.2)
            look.width = Track.eval([(0, 0), (0.08, 0), (0.12, -4.5), (0.44, -4.5), (0.48, 4.5), (0.84, 4.5),
                                     (0.88, 0), (1, 0)], pe)
            let pa = Track.progress(t, 1.6)
            arm = Track.eval([(0, 0), (0.07, -13), (0.14, 0), (0.17, 3), (0.24, -13), (0.34, 0), (1, 0)], pa)
            extraPoses = (0..<3).map { i in
                let p = Track.progress(t - Double(i) * 0.18, 1.6)
                let o = Track.eval([(0, 0), (0.06, 0), (0.12, 1), (0.86, 1), (0.92, 0), (1, 0)], p)
                let s = Track.eval([(0, 0.2), (0.06, 0.2), (0.12, 1.35), (0.18, 1), (0.86, 1), (0.92, 0.6), (1, 0.6)], p)
                return (.zero, s, o)
            }
        case .okay:
            let p = Track.progress(t, 1.8)
            body.offset.height = Track.eval([(0, 0), (0.07, 0), (0.16, -15), (0.22, -15), (0.30, 0), (0.37, 0),
                                             (0.44, 0), (1, 0)], p, ease: .hop)
            body.scale = CGSize(
                width: Track.eval([(0, 1), (0.07, 1.08), (0.16, 0.95), (0.22, 1), (0.30, 1.07), (0.37, 0.98),
                                   (0.44, 1), (1, 1)], p, ease: .hop),
                height: Track.eval([(0, 1), (0.07, 0.9), (0.16, 1.07), (0.22, 1), (0.30, 0.92), (0.37, 1.03),
                                    (0.44, 1), (1, 1)], p, ease: .hop))
            arm = Track.eval([(0, 0), (0.07, 0), (0.16, -18), (0.20, -6), (0.24, -18), (0.28, -6), (0.32, -18),
                              (0.48, -18), (0.60, 0), (1, 0)], p)
            let o = Track.eval([(0, 0), (0.12, 0), (0.18, 1), (0.50, 1), (0.62, 0), (1, 0)], p)
            let s = Track.eval([(0, 0.3), (0.12, 0.3), (0.18, 1.4), (0.24, 1), (0.50, 1), (0.62, 0.3), (1, 0.3)], p)
            extraPoses = [(.zero, s, o)]
        case .hmm:
            let p = Track.progress(t, 3.4)
            body.offset.width = Track.eval([(0, 0), (0.52, 0), (0.57, -4), (0.63, 4), (0.69, -4), (0.75, 4),
                                            (0.82, 0), (1, 0)], p)
            mouthScaleX = Track.eval([(0, 1), (0.05, 0.72), (0.10, 1), (0.15, 1.1), (0.20, 0.72), (0.30, 1), (1, 1)], p)
            look.width = Track.eval([(0, 0), (0.06, 0), (0.10, 5.5), (0.42, 5.5), (0.46, 0), (1, 0)], p)
        case .napping:
            // The one smooth motion: a slow breath.
            let p = Track.progress(t, 3.8)
            body.scale = CGSize(width: Track.eval([(0, 1), (0.55, 1.015), (0.70, 1.015), (1, 1)], p, ease: .inOut),
                                height: Track.eval([(0, 1), (0.55, 1.04), (0.70, 1.04), (1, 1)], p, ease: .inOut))
            extraPoses = (0..<2).map { i in
                let p = Track.progress(t - Double(i) * 1.9, 3.8)
                let o = Track.eval([(0, 0), (0.08, 1), (0.14, 1), (0.70, 1), (1, 0)], p, ease: .out)
                let x = Track.eval([(0, -4), (0.08, -3), (0.14, -2), (1, 6)], p, ease: .out)
                let y = Track.eval([(0, 8), (0.08, 6), (0.14, 4), (1, -14)], p, ease: .out)
                let s = Track.eval([(0, 0.3), (0.08, 1.2), (0.14, 1), (1, 1.1)], p, ease: .out)
                return (CGSize(width: x, height: y), s, o)
            }
        }
    }
}

/// Keyframe tracks with CSS semantics: the timing function runs between each pair of keys.
enum Track {
    enum Ease {
        /// cubic-bezier(.3, 1.5, .5, 1): snap into place with a small overshoot.
        case snap
        /// cubic-bezier(.3, .9, .5, 1): the hop.
        case hop
        case linear, inOut, out

        func apply(_ x: Double) -> Double {
            switch self {
            case .snap: return Bezier.y(atX: x, 0.3, 1.5, 0.5, 1)
            case .hop: return Bezier.y(atX: x, 0.3, 0.9, 0.5, 1)
            case .linear: return x
            case .inOut: return Bezier.y(atX: x, 0.42, 0, 0.58, 1)
            case .out: return Bezier.y(atX: x, 0, 0, 0.58, 1)
            }
        }
    }

    static func progress(_ t: Double, _ period: Double) -> Double {
        let r = t.truncatingRemainder(dividingBy: period) / period
        return r < 0 ? r + 1 : r
    }

    static func eval(_ keys: [(Double, CGFloat)], _ p: Double, ease: Ease = .snap) -> CGFloat {
        guard let first = keys.first else { return 0 }
        if p <= first.0 { return first.1 }
        for i in 1..<keys.count where p <= keys[i].0 {
            let (p0, v0) = keys[i - 1], (p1, v1) = keys[i]
            let x = p1 > p0 ? (p - p0) / (p1 - p0) : 1
            return v0 + (v1 - v0) * CGFloat(ease.apply(x))
        }
        return keys[keys.count - 1].1
    }
}

/// CSS cubic-bezier timing.
enum Bezier {
    static func y(atX x: Double, _ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> Double {
        func bx(_ t: Double) -> Double { 3 * (1 - t) * (1 - t) * t * x1 + 3 * (1 - t) * t * t * x2 + t * t * t }
        func by(_ t: Double) -> Double { 3 * (1 - t) * (1 - t) * t * y1 + 3 * (1 - t) * t * t * y2 + t * t * t }
        var lo = 0.0, hi = 1.0, t = x
        for _ in 0..<24 {
            t = (lo + hi) / 2
            if bx(t) < x { lo = t } else { hi = t }
        }
        return by(t)
    }
}
