//
//  PodAttachAnimationView.swift
//  OmnipodKit
//
//  Copyright © 2026 LoopKit Authors. All rights reserved.
//

import SwiftUI
import QuartzCore

extension PodFillAnimationClock {
    func time(at date: Date, loopingEvery duration: TimeInterval) -> TimeInterval {
        switch self {
        case .running(let start):
            return max(0, date.timeIntervalSince(start)).truncatingRemainder(dividingBy: duration)
        case .paused(let time):
            return time
        }
    }
}

/// One moment of the looping animation: clean the site, uncap and unpeel the pod, then flip it onto the skin.
struct PodAttachAnimationFrame {
    typealias StepState = PodFillAnimationFrame.StepState

    struct Swab {
        /// In skin plane coordinates.
        let center: CGPoint
        let opacity: Double
        let rotation: Angle
    }

    struct Sheen {
        let radius: CGFloat
        let opacity: Double
    }

    static let loopDuration: TimeInterval = 11.4
    static let reducedMotionTime: TimeInterval = 10.4
    static let stepsFinishedTime: TimeInterval = 10.2
    private static let stepTimes: [(start: TimeInterval, end: TimeInterval)] = [(0, 2.6), (2.6, 6.8), (6.8, stepsFinishedTime)]
    static let siteCenter = CGPoint(x: 130, y: 100)

    let time: TimeInterval

    static func progress(_ time: Double, from start: Double, to end: Double) -> Double {
        min(1, max(0, (time - start) / (end - start)))
    }

    static func easeOutBack(_ x: Double) -> Double {
        1 + 2.70158 * pow(x - 1, 3) + 1.70158 * pow(x - 1, 2)
    }

    private static func easeOut(_ x: Double) -> Double {
        1 - pow(1 - x, 3)
    }

    private static func easeIn(_ x: Double) -> Double {
        x * x * x
    }

    private static func easeInOut(_ x: Double) -> Double {
        x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
    }

    private func progress(_ start: Double, _ end: Double) -> Double {
        Self.progress(time, from: start, to: end)
    }

    /// Bell curve from 0 to 1 and back over the window, 0 outside it.
    private func bump(_ start: Double, _ end: Double) -> Double {
        time >= start && time < end ? sin(.pi * progress(start, end)) : 0
    }

    private var outro: Double { 1 - progress(10.9, 11.4) }
    private var enter: Double { Self.easeOut(progress(2.6, 3.2)) }

    // MARK: Step 1, prepare site

    var swab: Swab? {
        let site = Self.siteCenter
        if time < 0.4 {
            let p = Self.easeOut(progress(0, 0.4))
            return Swab(center: CGPoint(x: 215 + (site.x + 8 - 215) * p, y: 25 + (site.y - 25) * p), opacity: p, rotation: .degrees(12))
        }
        if time < 2.0 {
            let q = progress(0.4, 2.0)
            let angle = 4 * .pi * q
            let radius = 8 + 42 * q
            return Swab(
                center: CGPoint(x: site.x + radius * cos(angle), y: site.y + 0.8 * radius * sin(angle)),
                opacity: 1,
                rotation: .degrees(12 + 40 * q)
            )
        }
        if time < 2.4 {
            let p = Self.easeIn(progress(2.0, 2.4))
            return Swab(center: CGPoint(x: site.x + 50 + (190 - site.x) * p, y: site.y + (50 - site.y) * p), opacity: 1 - p, rotation: .degrees(52))
        }
        return nil
    }

    var sheen: Sheen? {
        guard time >= 0.4 && time < 2.8 else {
            return nil
        }
        let q = progress(0.4, 2.0)
        let opacity = time < 2.0 ? 0.9 * min(1, 4 * q) : 0.9 * (1 - progress(2.0, 2.8))
        return Sheen(radius: CGFloat(30 + 48 * q), opacity: opacity)
    }

    var sparkle: Double? { time >= 2.2 && time < 2.9 ? progress(2.2, 2.9) : nil }
    var target: Double { progress(2.4, 2.9) * outro }

    // MARK: Step 2, needle cap and paper backing

    var podOpacity: Double { enter * outro }
    var cap: Double { Self.easeInOut(progress(3.3, 3.9)) }
    var lens: Double { progress(3.9, 4.2) * (1 - progress(4.7, 4.95)) }
    var lensCheck: Double { progress(4.3, 4.6) }
    var paper: Double { Self.easeInOut(progress(4.95, 5.9)) }
    var paperOpacity: Double { 1 - progress(5.5, 6.0) }
    /// Before the peel the paper is part of the photo; the drawn sheet only shows once it lifts.
    var paperSheet: Double { progress(4.95, 5.1) }
    var gloss: Double? { time >= 5.8 && time < 6.6 ? progress(5.8, 6.6) : nil }

    // MARK: Step 3, flip and apply

    var flip: Double { Self.easeInOut(progress(6.8, 7.6)) }
    var glow: Double { bump(7.6, 8.0) }
    var lay: Double { Self.easeInOut(progress(8.0, 9.0)) }
    var press: Double { bump(9.0, 9.35) }
    var podOffset: (x: Double, y: Double, z: Double) {
        (
            -26.5 * (1 - flip),
            (-120 - 30 * (1 - enter)) * (1 - lay),
            1 + 30 * (1 - lay) + 12 * sin(.pi * flip)
        )
    }
    var shadow: Double { lay * outro }
    var trace: Double { Self.easeInOut(progress(9.35, 10.1)) }
    var traceOpacity: Double { time >= 9.35 ? outro : 0 }
    var badge: Double { Self.easeOutBack(progress(10.0, 10.3)) }
    var badgeOpacity: Double { time >= 10.0 ? outro : 0 }

    // MARK: Instructions

    func step(_ index: Int) -> StepState {
        let window = Self.stepTimes[index]
        if time < window.start {
            return .waiting
        }
        return time < window.end ? .active : .done
    }

    var stepPulse: Double { sin(.pi * time.truncatingRemainder(dividingBy: 1)) }

    var buttonPulse: Double {
        guard time >= Self.stepsFinishedTime else {
            return 0
        }
        return sin(.pi * (time - Self.stepsFinishedTime).truncatingRemainder(dividingBy: 1.2) / 1.2)
    }
}

struct PodAttachAnimationView: View {
    let podBottomImageName: String
    let clock: PodFillAnimationClock

    var body: some View {
        TimelineView(.animation(paused: !clock.isRunning)) { context in
            PodAttachSceneView(
                moment: PodAttachAnimationFrame(time: clock.time(at: context.date, loopingEvery: PodAttachAnimationFrame.loopDuration)),
                bottom: PodAttachBottom(imageName: podBottomImageName)
            )
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical)
        .accessibilityHidden(true)
    }
}

/// Instruction list whose three steps are highlighted and ticked off along with the animation.
struct PodAttachInstructionList: View {
    let instructions: [String]
    let clock: PodFillAnimationClock

    var body: some View {
        TimelineView(.animation(paused: !clock.isRunning)) { context in
            let moment = PodAttachAnimationFrame(time: clock.time(at: context.date, loopingEvery: PodAttachAnimationFrame.loopDuration))
            VStack(alignment: .leading, spacing: 10) {
                ForEach(instructions.indices, id: \.self) { index in
                    let state = moment.step(min(index, 2))
                    HStack(alignment: .top) {
                        PodInstructionBadge(number: index + 1, state: state, pulse: moment.stepPulse)
                        Text(instructions[index])
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(2)
                            .foregroundColor(state == .waiting ? .secondary : .primary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// Pulsing ring around the action button once all steps are ticked off.
struct PodAttachButtonPulse: View {
    let clock: PodFillAnimationClock

    var body: some View {
        if clock.isRunning {
            TimelineView(.animation) { context in
                let time = clock.time(at: context.date, loopingEvery: PodAttachAnimationFrame.loopDuration)
                let pulse = CGFloat(PodAttachAnimationFrame(time: time).buttonPulse)
                RoundedRectangle(cornerRadius: 10 + 3.5 * pulse)
                    .stroke(Color.accentColor.opacity(0.3 * Double(pulse)), lineWidth: 7 * pulse)
                    .padding(-3.5 * pulse)
            }
        }
    }
}

// MARK: - Scene

enum PodAttachScene {
    static let size = CGSize(width: 300, height: 330)
    static let vanishingPoint = CGPoint(x: 150, y: 165)
    static let cameraDistance: CGFloat = 700
    static let tilt: CGFloat = 52 * .pi / 180
    static let turn: CGFloat = -16 * .pi / 180

    /// Skin plane: 260 × 200, centred at this stage point.
    static let planeCenter = CGPoint(x: 150, y: 250)
    static let planeSize = CGSize(width: 260, height: 200)
    /// The skin gradient reaches 20 pt beyond the plane on every side.
    static let planeInset: CGFloat = 20

    static let podSize = CGSize(width: 179.5, height: 150)
    /// Pod centre relative to the plane centre before it moves.
    static let podCenterOffset = CGPoint(x: 13.25, y: -1)
    /// Room around the pod face for the parts that move off it (cap, paper, lens, glow).
    static let facePadding = CGSize(width: 70, height: 80)

    static let topImageFrame = CGRect(x: 0.5, y: 15.5, width: 152, height: 120.7)
    /// Where the pod top lands on the skin plane.
    static let targetOffset = CGPoint(x: 54, y: 39.65)

    static let badgeCenter = CGPoint(x: 203, y: 196)
    static let sparkles: [(center: CGPoint, scale: CGFloat)] = [
        (CGPoint(x: 122, y: 242), 1),
        (CGPoint(x: 180, y: 230), 0.8),
        (CGPoint(x: 158, y: 278), 0.65)
    ]

    /// Skin patch around the site: an elliptical gradient over 300 × 240, sized to its corners like CSS `ellipse at center`.
    static func drawSkinPatch(in context: inout GraphicsContext, dark: Bool) {
        let site = PodAttachAnimationFrame.siteCenter
        let skin = dark ? Color(red: 176 / 255, green: 128 / 255, blue: 100 / 255) : Color(red: 236 / 255, green: 190 / 255, blue: 160 / 255)
        context.drawLayer { layer in
            let radius = 150 * CGFloat(2).squareRoot()
            layer.translateBy(x: site.x, y: site.y)
            layer.scaleBy(x: 1, y: 0.8)
            layer.fill(
                Path(ellipseIn: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius)),
                with: .radialGradient(
                    Gradient(stops: [
                        .init(color: skin.opacity(0.95), location: 0),
                        .init(color: skin.opacity(0.8), location: 0.52),
                        .init(color: skin.opacity(0), location: 0.71)
                    ]),
                    center: .zero,
                    startRadius: 0,
                    endRadius: radius
                )
            )
        }
    }

    /// Green disc with a white check mark, drawn around the origin; the check is laid out for a 13 pt radius.
    static func drawCheckBadge(radius: CGFloat, lineWidth: CGFloat, in context: inout GraphicsContext) {
        context.fill(Path(ellipseIn: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius)), with: .color(Color(UIColor.systemGreen)))
        let k = radius / 13
        var check = Path()
        check.move(to: CGPoint(x: -5.6 * k, y: 0.4 * k))
        check.addLine(to: CGPoint(x: -1.6 * k, y: 4.3 * k))
        check.addLine(to: CGPoint(x: 6 * k, y: -4 * k))
        context.stroke(check, with: .color(.white), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
    }
}

/// Measured outlines of the PodBottom images (395 × 330 px @3x, drawn at 179.5 × 150 pt).
private struct PodAttachBottom {
    struct Tab {
        let center: CGPoint
        let radius: CGFloat
        /// Top edge of the adhesive pad, where the tab starts.
        let chord: CGFloat
    }

    static let scale: CGFloat = 179.5 / 395
    /// Pod top image, 238 × 189 px @3x drawn at 152 pt wide: [y, left, right] per row in px.
    static let topRows: [[CGFloat]] = [
        [14, 70, 130], [18, 44, 156], [27, 30, 183], [36, 22, 199], [45, 18, 210], [54, 15, 217], [63, 13, 222],
        [72, 12, 226], [81, 11, 228], [90, 10, 229], [99, 10, 229], [108, 12, 227], [117, 13, 225], [126, 14, 221],
        [135, 16, 216], [144, 19, 208], [153, 23, 196], [162, 30, 179], [171, 45, 150], [175, 70, 125]
    ]
    static let topScale: CGFloat = 152 / 238

    private static let dashOutline: [[CGFloat]] = [
        [48, 171, 300], [50, 171, 315], [60, 164, 343], [70, 138, 354], [80, 118, 361], [90, 102, 366], [100, 91, 370],
        [110, 81, 373], [120, 73, 376], [130, 67, 378], [140, 63, 380], [150, 60, 381], [160, 58, 382], [170, 57, 383],
        [180, 57, 383], [190, 57, 383], [200, 58, 382], [210, 60, 381], [220, 63, 379], [230, 68, 377], [240, 74, 374],
        [250, 79, 371], [260, 90, 366], [270, 103, 359], [280, 124, 348], [290, 154, 327], [300, 209, 276], [302, 230, 255]
    ]
    // Left edge under the clear needle cap is estimated, the rest comes from the alpha channel.
    private static let clearOutline: [[CGFloat]] = [
        [37.4, 164, 250], [42, 164, 287], [45, 164, 303], [48, 158, 315], [50, 150, 319], [60, 120, 335], [70, 98, 344],
        [80, 82, 348], [90, 72, 353], [100, 63, 356], [110, 57, 359], [120, 51, 365], [130, 48, 369], [140, 47, 372],
        [150, 46, 376], [160, 45, 377], [170, 45, 381], [180, 45, 382], [190, 45, 383], [200, 45, 383], [210, 46, 383],
        [220, 47, 383], [230, 48, 382], [240, 49, 381], [250, 52, 378], [260, 80, 376], [270, 93, 372], [280, 105, 369],
        [290, 118, 363], [300, 141, 354], [310, 169, 340], [320, 227, 297]
    ]

    let imageName: String
    /// Needle cap including its coloured fringe, in px.
    let capOutline: [CGPoint]
    let cannula: CGPoint
    /// Shading of the paper under the needle cap: x in pt, colour.
    let paperStops: [(x: CGFloat, color: UInt32)]
    let tab: Tab
    /// Adhesive pad with the paper on; its top row is the tab chord.
    let outlineRows: [[CGFloat]]
    /// Adhesive pad after the paper and tab are gone: rounded where the tab was.
    let peeledRows: [[CGFloat]]

    init(imageName: String) {
        self.imageName = imageName
        let k = Self.scale
        if imageName == "PodBottomBlueTab" {
            capOutline = Self.points([
                [158, 137], [70, 137], [50, 144], [30, 154], [18, 165], [10, 177], [5, 190], [4, 200], [7, 212], [13, 222],
                [22, 232], [40, 244], [60, 253], [158, 253]
            ])
            cannula = CGPoint(x: k * 110, y: k * 193)
            paperStops = [(26, 0xD1CED2), (45, 0xE0DDDF), (72, 0xE6E3E4)]
            tab = Tab(center: CGPoint(x: 93.61, y: 21.81), radius: 16.2, chord: 21.8)
            outlineRows = Self.dashOutline
            peeledRows = [[46, 235, 295], [48.5, 200, 306], [52, 176, 325], [58, 158, 340]] + Self.dashOutline.dropFirst(3)
        } else {
            capOutline = Self.points([
                [152, 122], [46, 122], [27, 140], [13, 150], [6, 160], [2, 170], [0, 180], [2, 190], [7, 200], [15, 210],
                [30, 220], [32, 230], [41, 240], [50, 250], [152, 250]
            ])
            cannula = CGPoint(x: k * 100, y: k * 180)
            paperStops = [(20, 0xD9D9D9), (69, 0xDBDBDB)]
            tab = Tab(center: CGPoint(x: 89.52, y: 17.27), radius: 15.3, chord: 17)
            outlineRows = Self.clearOutline
            peeledRows = [[38, 215, 255], [42, 185, 287], [45, 170, 303]] + Self.clearOutline.dropFirst(3)
        }
    }

    var outline: Path { Self.outline(rows: outlineRows, scale: Self.scale) }
    var peeledOutline: Path { Self.outline(rows: peeledRows, scale: Self.scale) }

    private static func points(_ pixels: [[CGFloat]]) -> [CGPoint] {
        pixels.map { CGPoint(x: scale * $0[0], y: scale * $0[1]) }
    }

    var capPath: Path {
        Path { path in
            path.addLines(capOutline)
            path.closeSubpath()
        }
    }

    /// The tab above the chord; `overlap` extends it into the paper so the lifted tab stays attached to the sheet.
    func tabPath(overlap: CGFloat = 0) -> Path {
        Path { path in
            let ends = tabEnds
            path.move(to: ends.left)
            addTabArc(to: &path)
            if overlap > 0 {
                path.addLine(to: CGPoint(x: ends.right.x, y: tab.chord + overlap))
                path.addLine(to: CGPoint(x: ends.left.x, y: tab.chord + overlap))
            }
            path.closeSubpath()
        }
    }

    /// Outline of the tab, starting a little below the chord on the left so it meets the sheet edge.
    var tabEdge: Path {
        Path { path in
            let ends = tabEnds
            path.move(to: CGPoint(x: ends.left.x, y: tab.chord + 2.2))
            path.addLine(to: ends.left)
            addTabArc(to: &path)
        }
    }

    private var tabEnds: (left: CGPoint, right: CGPoint) {
        let dx = sqrt(tab.radius * tab.radius - pow(tab.center.y - tab.chord, 2))
        return (CGPoint(x: tab.center.x - dx, y: tab.chord), CGPoint(x: tab.center.x + dx, y: tab.chord))
    }

    private func addTabArc(to path: inout Path) {
        let ends = tabEnds
        let start = atan2(ends.left.y - tab.center.y, ends.left.x - tab.center.x)
        let end = atan2(ends.right.y - tab.center.y, ends.right.x - tab.center.x)
        // Both ends lie just above the centre, so increasing the angle runs over the top.
        path.addRelativeArc(center: tab.center, radius: tab.radius, startAngle: .radians(Double(start)), delta: .radians(Double(end - start)))
    }

    static func outline(rows: [[CGFloat]], scale k: CGFloat, offset: CGPoint = .zero) -> Path {
        let right = rows.map { CGPoint(x: offset.x + k * $0[2], y: offset.y + k * $0[0]) }
        let left = rows.reversed().map { CGPoint(x: offset.x + k * $0[1], y: offset.y + k * $0[0]) }
        return smoothClosed(right + left)
    }

    /// Closed curve through the midpoints of the given points, using the points as control points.
    private static func smoothClosed(_ points: [CGPoint]) -> Path {
        func midpoint(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
            CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        }
        return Path { path in
            let count = points.count
            path.move(to: midpoint(points[count - 1], points[0]))
            for index in 0..<count {
                path.addQuadCurve(to: midpoint(points[index], points[(index + 1) % count]), control: points[index])
            }
            path.closeSubpath()
        }
    }
}

struct PodAttachVector {
    var x: CGFloat
    var y: CGFloat
    var z: CGFloat

    static func + (lhs: PodAttachVector, rhs: PodAttachVector) -> PodAttachVector {
        PodAttachVector(x: lhs.x + rhs.x, y: lhs.y + rhs.y, z: lhs.z + rhs.z)
    }

    static func - (lhs: PodAttachVector, rhs: PodAttachVector) -> PodAttachVector {
        PodAttachVector(x: lhs.x - rhs.x, y: lhs.y - rhs.y, z: lhs.z - rhs.z)
    }

    static func * (lhs: PodAttachVector, rhs: CGFloat) -> PodAttachVector {
        PodAttachVector(x: lhs.x * rhs, y: lhs.y * rhs, z: lhs.z * rhs)
    }

    func dot(_ other: PodAttachVector) -> CGFloat {
        x * other.x + y * other.y + z * other.z
    }

    /// Turn about z, then tilt back about x (CSS `rotateX(tilt) rotateZ(turn)`); z points towards the viewer.
    func rotated(tilt: CGFloat, turn: CGFloat) -> PodAttachVector {
        let x1 = x * cos(turn) - y * sin(turn)
        let y1 = x * sin(turn) + y * cos(turn)
        return PodAttachVector(x: x1, y: y1 * cos(tilt) - z * sin(tilt), z: y1 * sin(tilt) + z * cos(tilt))
    }

    /// CSS `rotateY(angle)`.
    func rotatedAboutY(_ angle: CGFloat) -> PodAttachVector {
        PodAttachVector(x: x * cos(angle) + z * sin(angle), y: y, z: -x * sin(angle) + z * cos(angle))
    }
}

struct PodAttachSceneGeometry {
    let planeTransform: ProjectionTransform
    let faceTransform: ProjectionTransform
    let showsFront: Bool

    private static let planeCenter = PodAttachVector(
        x: PodAttachScene.planeCenter.x - PodAttachScene.vanishingPoint.x,
        y: PodAttachScene.planeCenter.y - PodAttachScene.vanishingPoint.y,
        z: 0
    )

    /// Projection of the skin canvas, which includes `PodAttachScene.planeInset` on every side.
    static let skinPlaneTransform: ProjectionTransform = {
        typealias Vector = PodAttachVector
        let scene = PodAttachScene.self
        let planeOrigin = Vector(
            x: -scene.planeSize.width / 2 - scene.planeInset,
            y: -scene.planeSize.height / 2 - scene.planeInset,
            z: 0
        ).rotated(tilt: scene.tilt, turn: scene.turn)
        return PodAttachSceneGeometry.projection(
            origin: PodAttachSceneGeometry.planeCenter + planeOrigin,
            u: Vector(x: 1, y: 0, z: 0).rotated(tilt: scene.tilt, turn: scene.turn),
            v: Vector(x: 0, y: 1, z: 0).rotated(tilt: scene.tilt, turn: scene.turn)
        )
    }()

    /// Stage position of a point given in skin plane coordinates (260 × 200, without the inset).
    static func stagePoint(onPlane point: CGPoint) -> CGPoint {
        let scene = PodAttachScene.self
        let vector = planeCenter + PodAttachVector(x: point.x - scene.planeSize.width / 2, y: point.y - scene.planeSize.height / 2, z: 0)
            .rotated(tilt: scene.tilt, turn: scene.turn)
        let w = 1 - vector.z / scene.cameraDistance
        return CGPoint(x: scene.vanishingPoint.x + vector.x / w, y: scene.vanishingPoint.y + vector.y / w)
    }

    init(moment: PodAttachAnimationFrame) {
        typealias Vector = PodAttachVector
        let scene = PodAttachScene.self
        let center = Self.planeCenter
        planeTransform = Self.skinPlaneTransform

        // The pod hovers flat above the plane, then tilts with it as it is laid on the skin.
        let tilt = scene.tilt * CGFloat(moment.lay)
        let turn = scene.turn * CGFloat(moment.lay)
        let flip = CGFloat.pi * CGFloat(moment.flip)
        let scale = CGFloat(1 - 0.035 * moment.press)
        let offset = moment.podOffset
        let podCenter = center + Vector(
            x: scene.podCenterOffset.x + CGFloat(offset.x),
            y: scene.podCenterOffset.y + CGFloat(offset.y),
            z: CGFloat(offset.z)
        ).rotated(tilt: tilt, turn: turn)
        func place(_ vector: Vector) -> Vector {
            (vector * scale).rotatedAboutY(flip).rotated(tilt: tilt, turn: turn)
        }

        let normal = place(Vector(x: 0, y: 0, z: 1))
        let camera = Vector(x: 0, y: 0, z: scene.cameraDistance)
        showsFront = normal.dot(camera - podCenter) > 0

        let padding = scene.facePadding
        let halfPod = CGSize(width: scene.podSize.width / 2, height: scene.podSize.height / 2)
        // The back face is mirrored about the pod's vertical axis, so a full flip shows it the right way round.
        let start = Vector(x: showsFront ? -halfPod.width - padding.width : halfPod.width + padding.width, y: -halfPod.height - padding.height, z: 0)
        faceTransform = Self.projection(
            origin: podCenter + place(start),
            u: place(Vector(x: showsFront ? 1 : -1, y: 0, z: 0)),
            v: place(Vector(x: 0, y: 1, z: 0))
        )
    }

    /// Perspective projection of a flat view whose x axis runs along `u` and y axis along `v`.
    static func projection(origin: PodAttachVector, u: PodAttachVector, v: PodAttachVector) -> ProjectionTransform {
        let d = PodAttachScene.cameraDistance
        let p = PodAttachScene.vanishingPoint
        var m = CATransform3DIdentity
        m.m11 = u.x - p.x * u.z / d
        m.m12 = u.y - p.y * u.z / d
        m.m14 = -u.z / d
        m.m21 = v.x - p.x * v.z / d
        m.m22 = v.y - p.y * v.z / d
        m.m24 = -v.z / d
        m.m41 = origin.x + p.x * (1 - origin.z / d)
        m.m42 = origin.y + p.y * (1 - origin.z / d)
        m.m44 = 1 - origin.z / d
        return ProjectionTransform(m)
    }
}

private struct PodAttachSceneView: View {
    let moment: PodAttachAnimationFrame
    let bottom: PodAttachBottom

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let geometry = PodAttachSceneGeometry(moment: moment)
        let inset = PodAttachScene.planeInset
        let padding = PodAttachScene.facePadding
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                context.translateBy(x: inset, y: inset)
                drawSkin(in: &context)
            }
            .frame(width: PodAttachScene.planeSize.width + 2 * inset, height: PodAttachScene.planeSize.height + 2 * inset)
            .projectionEffect(geometry.planeTransform)

            Canvas { context, _ in
                context.translateBy(x: padding.width, y: padding.height)
                if geometry.showsFront {
                    drawPodBottom(in: &context)
                } else {
                    drawPodTop(in: &context)
                }
            }
            .frame(width: PodAttachScene.podSize.width + 2 * padding.width, height: PodAttachScene.podSize.height + 2 * padding.height)
            .opacity(moment.podOpacity)
            .projectionEffect(geometry.faceTransform)

            Canvas { context, _ in
                drawEffects(in: &context)
            }
            .frame(width: PodAttachScene.size.width, height: PodAttachScene.size.height)
        }
        .frame(width: PodAttachScene.size.width, height: PodAttachScene.size.height, alignment: .topLeading)
    }

    // MARK: Skin plane

    private func drawSkin(in context: inout GraphicsContext) {
        let site = PodAttachAnimationFrame.siteCenter
        PodAttachScene.drawSkinPatch(in: &context, dark: colorScheme == .dark)

        if let sheen = moment.sheen {
            let r = sheen.radius
            context.drawLayer { layer in
                layer.opacity = sheen.opacity
                layer.clip(to: Path(ellipseIn: CGRect(x: site.x - r, y: site.y - 0.8 * r, width: 2 * r, height: 1.6 * r)))
                layer.fill(
                    Path(CGRect(x: site.x - r, y: site.y - r, width: 2 * r, height: 2 * r)),
                    with: .radialGradient(
                        Gradient(stops: [
                            .init(color: Color.white.opacity(0.75), location: 0),
                            .init(color: Color.white.opacity(0.35), location: 0.55),
                            .init(color: Color.white.opacity(0), location: 0.72)
                        ]),
                        center: site,
                        startRadius: 0,
                        endRadius: 1.28 * r
                    )
                )
            }
        }

        if moment.target > 0 {
            let target = PodAttachBottom.outline(rows: PodAttachBottom.topRows, scale: PodAttachBottom.topScale, offset: PodAttachScene.targetOffset)
            context.drawLayer { layer in
                layer.opacity = moment.target
                layer.fill(target, with: .color(Color.white.opacity(0.18)))
                layer.stroke(target, with: .color(.accentColor), style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
            }
        }

        if moment.shadow > 0 {
            context.drawLayer { layer in
                layer.opacity = 0.55 * moment.shadow
                layer.addFilter(.blur(radius: 9))
                let scale = CGFloat(1.15 - 0.15 * moment.shadow + 0.04 * moment.press)
                layer.translateBy(x: 130, y: 101)
                layer.scaleBy(x: scale, y: scale)
                let rect = CGRect(x: -70, y: -55, width: 140, height: 110)
                layer.fill(Path(roundedRect: rect, cornerSize: CGSize(width: 63, height: 49.5)), with: .color(Color.black.opacity(0.45)))
            }
        }

        if let swab = moment.swab {
            drawSwab(swab, in: &context)
        }
    }

    private func drawSwab(_ swab: PodAttachAnimationFrame.Swab, in context: inout GraphicsContext) {
        context.drawLayer { layer in
            layer.opacity = swab.opacity
            layer.translateBy(x: swab.center.x, y: swab.center.y)
            layer.rotate(by: swab.rotation)
            layer.addFilter(.shadow(color: Color.black.opacity(0.22), radius: 3.5, x: 0, y: 3))
            layer.drawLayer { pad in
                let rect = CGRect(x: -23, y: -23, width: 46, height: 46)
                let shape = Path(roundedRect: rect, cornerRadius: 7)
                pad.fill(shape, with: .color(.white))
                pad.drawLayer { weave in
                    weave.clip(to: shape)
                    var lines = Path()
                    for offset in stride(from: CGFloat(-72), through: 72, by: 4 * CGFloat(2).squareRoot()) {
                        lines.move(to: CGPoint(x: offset - 30, y: 30))
                        lines.addLine(to: CGPoint(x: offset + 30, y: -30))
                    }
                    weave.stroke(lines, with: .color(color(0xF3F5F7)), lineWidth: 1)
                }
                let corner = UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 7, bottomTrailingRadius: 0, topTrailingRadius: 7)
                    .path(in: CGRect(x: 10, y: -24, width: 14, height: 14))
                pad.fill(corner, with: .color(color(0xC9D2DB)))
                pad.stroke(shape, with: .color(color(0xD5DADF)), lineWidth: 1)
            }
        }
    }

    // MARK: Pod bottom

    private func drawPodBottom(in context: inout GraphicsContext) {
        let photo = context.resolve(Image(frameworkImage: bottom.imageName, decorative: true))
        let podRect = CGRect(origin: .zero, size: PodAttachScene.podSize)
        let peeled = bottom.peeledOutline
        let cannula = bottom.cannula

        // What shows through the hole the needle cap leaves behind.
        context.fill(
            peeled,
            with: .linearGradient(
                Gradient(stops: bottom.paperStops.map { Gradient.Stop(color: color($0.color), location: $0.x / podRect.width) }),
                startPoint: .zero,
                endPoint: CGPoint(x: podRect.width, y: 0)
            )
        )
        drawCannulaWindow(at: cannula, radius: 7, in: &context, outlineWidth: 0.8)

        context.drawLayer { layer in
            var cutouts = Path(podRect)
            cutouts.addPath(bottom.capPath)
            cutouts.addPath(bottom.tabPath())
            layer.clip(to: cutouts, style: FillStyle(eoFill: true))
            // Swapped while the lifting sheet still covers it.
            if moment.paperSheet > 0 {
                layer.clip(to: peeled)
            }
            layer.draw(photo, in: podRect)
        }

        if let gloss = moment.gloss {
            context.drawLayer { layer in
                layer.clip(to: bottom.outline)
                layer.opacity = sin(.pi * gloss)
                layer.concatenate(CGAffineTransform(a: 1, b: 0, c: tan(-18 * .pi / 180), d: 1, tx: CGFloat(-10 + 210 * gloss), ty: 0))
                let band = CGRect(x: -40, y: 0, width: 34, height: podRect.height)
                layer.fill(
                    Path(band),
                    with: .linearGradient(
                        Gradient(colors: [Color.white.opacity(0), Color.white.opacity(0.85), Color.white.opacity(0)]),
                        startPoint: CGPoint(x: band.minX, y: 0),
                        endPoint: CGPoint(x: band.maxX, y: 0)
                    )
                )
            }
        }

        drawPaper(photo: photo, in: &context)
        drawCap(photo: photo, in: &context)
        drawLens(in: &context)
    }

    private func drawPaper(photo: GraphicsContext.ResolvedImage, in context: inout GraphicsContext) {
        let paper = CGFloat(moment.paper)
        let tab = bottom.tab
        context.drawLayer { layer in
            layer.opacity = moment.paperOpacity
            layer.translateBy(x: 16 * paper, y: -52 * paper)
            layer.translateBy(x: 93, y: 22)
            layer.rotate(by: .degrees(9 * Double(paper)))
            layer.translateBy(x: -93, y: -22)
            layer.scaleBy(x: 1, y: 1 - 0.3 * paper)

            if moment.paperSheet > 0 {
                layer.drawLayer { shadowed in
                    shadowed.opacity = moment.paperSheet
                    shadowed.addFilter(.shadow(color: Color.black.opacity(0.22), radius: 4, x: 0, y: 4))
                    shadowed.drawLayer { sheet in
                        let paperColor = color(0xFBFBFC)
                        let edgeColor = color(0xC9CFD6)
                        var outline = bottom.outline
                        outline.addEllipse(in: CGRect(x: bottom.cannula.x - 8, y: bottom.cannula.y - 8, width: 16, height: 16))
                        sheet.fill(outline, with: .color(paperColor), style: FillStyle(eoFill: true))
                        sheet.stroke(outline, with: .color(edgeColor), lineWidth: 0.7)
                        sheet.fill(bottom.tabPath(overlap: 2.2), with: .color(paperColor))
                        sheet.stroke(bottom.tabEdge, with: .color(edgeColor), lineWidth: 0.7)
                        var seam = Path()
                        seam.move(to: CGPoint(x: tab.center.x, y: tab.center.y - tab.radius + 1))
                        seam.addLine(to: CGPoint(x: tab.center.x, y: 137))
                        sheet.stroke(seam, with: .color(color(0xC3C9D0)), lineWidth: 0.8)
                    }
                }
            }

            // The photo's own tab, so nothing changes until the peel starts.
            layer.drawLayer { tabLayer in
                tabLayer.opacity = 1 - moment.paperSheet
                tabLayer.clip(to: bottom.tabPath(overlap: 2.2))
                tabLayer.draw(photo, in: CGRect(origin: .zero, size: PodAttachScene.podSize))
            }
        }
    }

    private func drawCap(photo: GraphicsContext.ResolvedImage, in context: inout GraphicsContext) {
        let cap = moment.cap
        let opacity = 1 - PodAttachAnimationFrame.progress(cap, from: 0.35, to: 1)
        guard opacity > 0 else {
            return
        }
        let pivot = bottom.cannula
        context.drawLayer { layer in
            layer.opacity = opacity
            layer.translateBy(x: pivot.x - 42 * CGFloat(cap), y: pivot.y + 8 * CGFloat(cap))
            layer.rotate(by: .degrees(-16 * cap))
            layer.translateBy(x: -pivot.x, y: -pivot.y)
            layer.clip(to: bottom.capPath)
            layer.draw(photo, in: CGRect(origin: .zero, size: PodAttachScene.podSize))
        }
    }

    private func drawLens(in context: inout GraphicsContext) {
        guard moment.lens > 0 else {
            return
        }
        let scale = CGFloat(0.6 + 0.4 * PodAttachAnimationFrame.easeOutBack(min(1, moment.lens * 1.2)))
        context.drawLayer { layer in
            layer.opacity = moment.lens
            layer.translateBy(x: bottom.cannula.x, y: bottom.cannula.y)
            layer.scaleBy(x: scale, y: scale)

            var handle = Path()
            handle.move(to: CGPoint(x: 13, y: 13))
            handle.addLine(to: CGPoint(x: 25, y: 25))
            layer.stroke(handle, with: .color(.accentColor), style: StrokeStyle(lineWidth: 4, lineCap: .round))
            let glass = Path(ellipseIn: CGRect(x: -18, y: -18, width: 36, height: 36))
            layer.fill(glass, with: .color(Color.white.opacity(0.9)))
            layer.stroke(glass, with: .color(.accentColor), lineWidth: 2.2)
            drawCannulaWindow(at: .zero, radius: 11, in: &layer, outlineWidth: 1.2, holeRadius: 4)

            if moment.lensCheck > 0 {
                layer.drawLayer { check in
                    check.opacity = moment.lensCheck
                    check.translateBy(x: 14, y: -14)
                    PodAttachScene.drawCheckBadge(radius: 7.5, lineWidth: 1.8, in: &check)
                }
            }
        }
    }

    private func drawCannulaWindow(at center: CGPoint, radius: CGFloat, in context: inout GraphicsContext, outlineWidth: CGFloat, holeRadius: CGFloat = 2.4) {
        let window = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
        context.fill(window, with: .color(color(0xE2E5E9)))
        context.stroke(window, with: .color(color(0xB4BAC1)), lineWidth: outlineWidth)
        context.fill(
            Path(ellipseIn: CGRect(x: center.x - holeRadius, y: center.y - holeRadius, width: 2 * holeRadius, height: 2 * holeRadius)),
            with: .color(color(0x99A0A8))
        )
    }

    // MARK: Pod top

    private func drawPodTop(in context: inout GraphicsContext) {
        let glow = moment.glow
        context.drawLayer { layer in
            if glow > 0.001 {
                layer.addFilter(.shadow(color: Color.accentColor.opacity(0.8 * glow), radius: CGFloat(2 + 8 * glow)))
            }
            layer.draw(Image(frameworkImage: "Pod", decorative: true), in: PodAttachScene.topImageFrame)
        }

        if moment.traceOpacity > 0 && moment.trace > 0 {
            let frame = PodAttachScene.topImageFrame
            let edge = PodAttachBottom.outline(rows: PodAttachBottom.topRows, scale: PodAttachBottom.topScale, offset: frame.origin)
            context.drawLayer { layer in
                layer.opacity = moment.traceOpacity
                layer.stroke(edge.trimmedPath(from: 0, to: CGFloat(moment.trace)), with: .color(.accentColor), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }
        }
    }

    // MARK: Screen-space effects

    private func drawEffects(in context: inout GraphicsContext) {
        if let sparkle = moment.sparkle {
            for (index, star) in PodAttachScene.sparkles.enumerated() {
                let local = PodAttachAnimationFrame.progress(sparkle, from: 0.12 * Double(index), to: 0.12 * Double(index) + 0.6)
                guard local > 0 && local < 1 else {
                    continue
                }
                let grow = PodAttachAnimationFrame.easeOutBack(PodAttachAnimationFrame.progress(local, from: 0, to: 0.45))
                let scale = star.scale * CGFloat(grow * (1 - 0.4 * PodAttachAnimationFrame.progress(local, from: 0.45, to: 1)))
                context.drawLayer { layer in
                    layer.opacity = 1 - PodAttachAnimationFrame.progress(local, from: 0.6, to: 1)
                    layer.translateBy(x: star.center.x, y: star.center.y)
                    layer.rotate(by: .degrees(20 * local))
                    layer.scaleBy(x: scale, y: scale)
                    layer.fill(Self.sparklePath, with: .color(.accentColor))
                }
            }
        }

        if moment.badgeOpacity > 0 && moment.badge > 0 {
            let scale = CGFloat(moment.badge)
            context.drawLayer { layer in
                layer.opacity = moment.badgeOpacity
                layer.translateBy(x: PodAttachScene.badgeCenter.x, y: PodAttachScene.badgeCenter.y)
                layer.scaleBy(x: scale, y: scale)
                PodAttachScene.drawCheckBadge(radius: 13, lineWidth: 2.6, in: &layer)
            }
        }
    }

    private static let sparklePath = Path { path in
        path.move(to: CGPoint(x: 0, y: -9))
        path.addQuadCurve(to: CGPoint(x: 9, y: 0), control: CGPoint(x: 1.5, y: -1.5))
        path.addQuadCurve(to: CGPoint(x: 0, y: 9), control: CGPoint(x: 1.5, y: 1.5))
        path.addQuadCurve(to: CGPoint(x: -9, y: 0), control: CGPoint(x: -1.5, y: 1.5))
        path.addQuadCurve(to: CGPoint(x: 0, y: -9), control: CGPoint(x: -1.5, y: -1.5))
        path.closeSubpath()
    }

    private func color(_ hex: UInt32, opacity: Double = 1) -> Color {
        Color(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

#Preview {
    PodAttachAnimationView(podBottomImageName: "PodBottomBlueTab", clock: .running(since: Date()))
}
