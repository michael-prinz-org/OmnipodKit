//
//  PodFillAnimationView.swift
//  OmnipodKit
//
//  Copyright © 2026 LoopKit Authors. All rights reserved.
//

import SwiftUI
import QuartzCore

enum PodFillAnimationClock {
    case running(since: Date)
    case paused(at: TimeInterval)

    var isRunning: Bool {
        if case .running = self {
            return true
        }
        return false
    }

    func time(at date: Date) -> TimeInterval {
        switch self {
        case .running(let start):
            return max(0, date.timeIntervalSince(start)).truncatingRemainder(dividingBy: PodFillAnimationFrame.loopDuration)
        case .paused(let time):
            return time
        }
    }
}

/// One moment of the looping animation: syringe in, plunger down, syringe out, two beeps.
struct PodFillAnimationFrame {
    enum StepState {
        case waiting
        case active
        case done
    }

    struct Beep {
        /// Seconds since the beep started; negative before it.
        let elapsed: TimeInterval

        var bounce: Double {
            elapsed >= 0 && elapsed < 0.2 ? sin(.pi * elapsed / 0.2) : 0
        }
    }

    static let loopDuration: TimeInterval = 7.4
    static let reducedMotionTime: TimeInterval = 2.6
    static let syringeRemovedTime: TimeInterval = 4.6
    static let beepStartTimes: [TimeInterval] = [4.8, 5.4]
    static let beepsFinishedTime: TimeInterval = 6.15
    static let needleInsertionDepth: Double = 20

    let time: TimeInterval

    private static func progress(_ time: TimeInterval, from start: TimeInterval, to end: TimeInterval) -> Double {
        min(1, max(0, (time - start) / (end - start)))
    }

    private static func easeOut(_ x: Double) -> Double {
        1 - pow(1 - x, 3)
    }

    private static func easeInOut(_ x: Double) -> Double {
        x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
    }

    private var isWithdrawing: Bool { time >= 3.8 }
    private var approach: Double { Self.easeOut(Self.progress(time, from: 0, to: 0.9)) }
    private var entering: Double { Self.easeInOut(Self.progress(time, from: 0.9, to: 1.3)) }
    private var withdrawal: Double { Self.easeInOut(Self.progress(time, from: 3.8, to: 4.6)) }
    private var plunger: Double { Self.easeInOut(Self.progress(time, from: 1.5, to: 3.6)) }

    var insertion: Double {
        isWithdrawing ? 1 - Self.progress(time, from: 3.8, to: 4.0) : entering
    }

    /// Height of the needle tip above the fill port in syringe units; negative while it is inside the pod.
    var needleTipHeight: Double {
        let distance = isWithdrawing ? 51 * withdrawal : 45 * (1 - approach) + 6 * (1 - entering)
        return 0.5 * distance - Self.needleInsertionDepth * insertion
    }

    var syringeOpacity: Double { isWithdrawing ? 1 - withdrawal : approach }
    var syringeFill: Double { 1 - plunger }
    var podGlow: Double { plunger * (1 - Self.progress(time, from: 6.35, to: 7.1)) }

    var portRipple: Double? {
        guard time >= 1.5 && time < 3.6 else {
            return nil
        }
        return (time - 1.5).truncatingRemainder(dividingBy: 0.7) / 0.7
    }

    var beeps: [Beep] { Self.beepStartTimes.map { Beep(elapsed: time - $0) } }
    var podBounce: Double { beeps.map(\.bounce).max() ?? 0 }

    var fillStep: StepState { time < Self.syringeRemovedTime ? .active : .done }

    var beepStep: StepState {
        if time < Self.syringeRemovedTime {
            return .waiting
        }
        return time < Self.beepsFinishedTime ? .active : .done
    }

    var stepPulse: Double { sin(.pi * time.truncatingRemainder(dividingBy: 1)) }

    var buttonPulse: Double {
        guard time >= Self.beepsFinishedTime else {
            return 0
        }
        return sin(.pi * (time - Self.beepsFinishedTime).truncatingRemainder(dividingBy: 1.2) / 1.2)
    }
}

struct PodFillAnimationView: View {
    let podImageName: String
    let clock: PodFillAnimationClock

    var body: some View {
        TimelineView(.animation(paused: !clock.isRunning)) { context in
            PodFillSceneView(moment: PodFillAnimationFrame(time: clock.time(at: context.date)), podImageName: podImageName)
        }
        .frame(maxWidth: .infinity)
        .padding(.top)
        .accessibilityHidden(true)
    }
}

/// Instruction list whose steps follow the animation: fill step, then the beep step, each ticked off when done.
struct PodFillInstructionList: View {
    let instructions: [String]
    let clock: PodFillAnimationClock

    var body: some View {
        TimelineView(.animation(paused: !clock.isRunning)) { context in
            let moment = PodFillAnimationFrame(time: clock.time(at: context.date))
            VStack(alignment: .leading, spacing: 10) {
                ForEach(instructions.indices, id: \.self) { index in
                    let state = index == 0 ? moment.fillStep : moment.beepStep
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

/// Numbered step badge: grey while waiting, pulsing while active, green check when done.
struct PodInstructionBadge: View {
    let number: Int
    let state: PodFillAnimationFrame.StepState
    let pulse: Double

    var body: some View {
        let ring = state == .active ? CGFloat(pulse) : 0
        return Text("\(number)")
            .opacity(state == .done ? 0 : 1)
            .overlay {
                if state == .done {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                }
            }
            .padding(6)
            .background(Circle().fill(badgeColor(for: state)))
            .overlay {
                Circle()
                    .stroke(Color.accentColor.opacity(0.28 * Double(ring)), lineWidth: 6 * ring)
                    .padding(-3 * ring)
            }
            .foregroundColor(.white)
            .font(.caption)
            .accessibilityLabel(Text("\(number), "))
    }

    private func badgeColor(for state: PodFillAnimationFrame.StepState) -> Color {
        switch state {
        case .waiting:
            return Color(UIColor.systemGray)
        case .active:
            return .accentColor
        case .done:
            return Color(UIColor.systemGreen)
        }
    }
}

/// Pulsing ring around the action button once both steps are ticked off.
struct PodFillButtonPulse: View {
    let clock: PodFillAnimationClock

    var body: some View {
        if clock.isRunning {
            TimelineView(.animation) { context in
                let pulse = CGFloat(PodFillAnimationFrame(time: clock.time(at: context.date)).buttonPulse)
                RoundedRectangle(cornerRadius: 10 + 3.5 * pulse)
                    .stroke(Color.accentColor.opacity(0.3 * Double(pulse)), lineWidth: 7 * pulse)
                    .padding(-3.5 * pulse)
            }
        }
    }
}

private enum PodFillScene {
    static let size = CGSize(width: 290, height: 350)
    static let podSize = CGSize(width: 179.5, height: 150)
    /// Fill port in the PodBottom images, measured at (317, 94.5) on the @3x asset.
    static let fillPort = CGPoint(x: 144.05, y: 42.95)
    static let podCenter = CGPoint(x: 145, y: 267)
    static let vanishingPoint = CGPoint(x: 145, y: 160)
    static let cameraDistance: CGFloat = 700
    static let tilt = Angle.degrees(52)
    static let turn = Angle.degrees(-16)
    static let bounceHeight: CGFloat = 5
    static let syringeScale: CGFloat = 1.4
    static let syringeCanvas = CGSize(width: 40, height: 240)
    static let soundWaveCenter = CGPoint(x: 150, y: 272)
}

private struct Vector3 {
    var x: CGFloat
    var y: CGFloat
    var z: CGFloat

    static func + (lhs: Vector3, rhs: Vector3) -> Vector3 {
        Vector3(x: lhs.x + rhs.x, y: lhs.y + rhs.y, z: lhs.z + rhs.z)
    }

    static func * (lhs: Vector3, rhs: CGFloat) -> Vector3 {
        Vector3(x: lhs.x * rhs, y: lhs.y * rhs, z: lhs.z * rhs)
    }
}

private struct PodFillSceneGeometry {
    let podTransform: ProjectionTransform
    let syringeTransform: ProjectionTransform

    init(moment: PodFillAnimationFrame) {
        let turn = CGFloat(PodFillScene.turn.radians)
        let tilt = CGFloat(PodFillScene.tilt.radians)
        // Pod plane: turned about z, then tilted back about x; z points towards the viewer.
        let u = Vector3(x: cos(turn), y: sin(turn) * cos(tilt), z: sin(turn) * sin(tilt))
        let v = Vector3(x: -sin(turn), y: cos(turn) * cos(tilt), z: cos(turn) * sin(tilt))
        let normal = Vector3(x: 0, y: -sin(tilt), z: cos(tilt))

        let center = Vector3(
            x: PodFillScene.podCenter.x - PodFillScene.vanishingPoint.x,
            y: PodFillScene.podCenter.y - PodFillScene.vanishingPoint.y,
            z: PodFillScene.bounceHeight * CGFloat(moment.podBounce)
        )
        let podOrigin = center + u * (-PodFillScene.podSize.width / 2) + v * (-PodFillScene.podSize.height / 2)
        podTransform = Self.projection(origin: podOrigin, u: u, v: v)

        // The syringe stands upright on the fill port, in the plane spanned by the pod's x axis and its normal.
        let port = podOrigin + u * PodFillScene.fillPort.x + v * PodFillScene.fillPort.y
        let tipHeight = PodFillScene.syringeScale * CGFloat(moment.needleTipHeight)
        let syringeOrigin = port + u * (-PodFillScene.syringeCanvas.width / 2) + normal * (PodFillScene.syringeCanvas.height + tipHeight)
        syringeTransform = Self.projection(origin: syringeOrigin, u: u, v: normal * -1)
    }

    /// Perspective projection of a flat view whose x axis runs along `u` and y axis along `v`.
    private static func projection(origin: Vector3, u: Vector3, v: Vector3) -> ProjectionTransform {
        let d = PodFillScene.cameraDistance
        let p = PodFillScene.vanishingPoint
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

private struct PodFillSceneView: View {
    let moment: PodFillAnimationFrame
    let podImageName: String

    var body: some View {
        let geometry = PodFillSceneGeometry(moment: moment)
        ZStack(alignment: .topLeading) {
            pod
                .projectionEffect(geometry.podTransform)
            Canvas { context, _ in
                PodFillSyringe.draw(in: &context, fill: moment.syringeFill, hiddenNeedleLength: max(0, -moment.needleTipHeight))
            }
            .frame(width: PodFillScene.syringeCanvas.width, height: PodFillScene.syringeCanvas.height)
            .opacity(moment.syringeOpacity)
            .projectionEffect(geometry.syringeTransform)
            Canvas { context, _ in
                drawSoundWaves(in: &context)
            }
            .frame(width: PodFillScene.size.width, height: PodFillScene.size.height)
        }
        .frame(width: PodFillScene.size.width, height: PodFillScene.size.height, alignment: .topLeading)
    }

    private var pod: some View {
        let glow = moment.podGlow
        return ZStack(alignment: .topLeading) {
            Image(frameworkImage: podImageName, decorative: true)
                .resizable()
                .frame(width: PodFillScene.podSize.width, height: PodFillScene.podSize.height)
                .shadow(color: Color.accentColor.opacity(0.75 * glow), radius: CGFloat(2 + 6 * glow))
            Canvas { context, _ in
                drawPortMarks(in: &context)
            }
        }
        .frame(width: PodFillScene.podSize.width, height: PodFillScene.podSize.height, alignment: .topLeading)
    }

    private func drawPortMarks(in context: inout GraphicsContext) {
        let port = PodFillScene.fillPort
        if moment.insertion > 0 {
            context.stroke(
                Path(ellipseIn: CGRect(x: port.x - 4.5, y: port.y - 4.5, width: 9, height: 9)),
                with: .color(Color.accentColor.opacity(0.9 * moment.insertion)),
                lineWidth: 1.6
            )
        }
        if let ripple = moment.portRipple {
            let radius = CGFloat(14 * (0.3 + 0.7 * ripple))
            context.stroke(
                Path(ellipseIn: CGRect(x: port.x - radius, y: port.y - radius, width: 2 * radius, height: 2 * radius)),
                with: .color(Color.accentColor.opacity(0.8 * (1 - ripple))),
                lineWidth: 1.6
            )
        }
    }

    /// Per beep, three arcs travel outwards on both sides of the pod.
    private func drawSoundWaves(in context: inout GraphicsContext) {
        for beep in moment.beeps {
            for ring in 0..<3 {
                let progress = (beep.elapsed - 0.1 * Double(ring)) / 0.42
                guard progress > 0 && progress < 1 else {
                    continue
                }
                let opacity = progress < 0.25 ? progress / 0.25 : 1 - (progress - 0.25) / 0.75
                let radius = CGFloat(100 + 14 * Double(ring) + 8 * progress)
                let style = StrokeStyle(lineWidth: CGFloat(3.4 - 0.5 * Double(ring)), lineCap: .round)
                for middle in [180.0, 0.0] {
                    context.stroke(
                        Self.arc(center: PodFillScene.soundWaveCenter, radius: radius, middleDegrees: middle, spreadDegrees: 32),
                        with: .color(Color.accentColor.opacity(opacity)),
                        style: style
                    )
                }
            }
        }
    }

    private static func arc(center: CGPoint, radius: CGFloat, middleDegrees: Double, spreadDegrees: Double) -> Path {
        Path { path in
            let steps = 16
            for step in 0...steps {
                let degrees = middleDegrees - spreadDegrees + 2 * spreadDegrees * Double(step) / Double(steps)
                let radians = degrees * .pi / 180
                let point = CGPoint(x: center.x + radius * CGFloat(cos(radians)), y: center.y + radius * CGFloat(sin(radians)))
                if step == 0 {
                    path.move(to: point)
                } else {
                    path.addLine(to: point)
                }
            }
        }
    }
}

/// Fill syringe modelled on the one shipped with the pods: long needle, clear barrel with marks, milky plunger.
private enum PodFillSyringe {
    /// Plunger travel for 200 U, in syringe units.
    static let plungerTravel: CGFloat = 52

    private static let outline = color(0x8F98A1)
    private static let milkStops: [Gradient.Stop] = [
        .init(color: color(0xE4E8EC), location: 0),
        .init(color: .white, location: 0.4),
        .init(color: color(0xD2D8DE), location: 1)
    ]
    private static let glassStops: [Gradient.Stop] = [
        .init(color: Color.white.opacity(0.85), location: 0),
        .init(color: color(0xE6ECF2, opacity: 0.45), location: 0.5),
        .init(color: color(0xCBD3DB, opacity: 0.7), location: 1)
    ]
    private static let steelStops: [Gradient.Stop] = [
        .init(color: color(0x868D95), location: 0),
        .init(color: color(0xEEF1F3), location: 0.45),
        .init(color: color(0x7B828A), location: 1)
    ]

    /// Draws the syringe with its needle tip at the bottom centre of the canvas, pointing down.
    static func draw(in context: inout GraphicsContext, fill: Double, hiddenNeedleLength: Double) {
        let scale = PodFillScene.syringeScale
        context.translateBy(x: PodFillScene.syringeCanvas.width / 2, y: PodFillScene.syringeCanvas.height)
        context.scaleBy(x: -scale, y: -scale)
        // From here on syringe units: needle tip at the origin, body along +y.
        context.clip(to: Path(CGRect(x: -20, y: CGFloat(hiddenNeedleLength), width: 40, height: 200)))

        let content = plungerTravel * CGFloat(fill)

        let rod = CGRect(x: -3.6, y: 55 + content, width: 7.2, height: 57)
        context.fill(Path(rod), with: gradient(milkStops, across: rod))
        context.stroke(Path(rod), with: .color(color(0xAAB2BA)), lineWidth: 0.5)
        context.fill(Path(CGRect(x: -0.9, y: 55 + content, width: 1.8, height: 57)), with: .color(color(0xCDD3D9)))
        let thumb = CGRect(x: -8.5, y: 112 + content, width: 17, height: 2.8)
        context.fill(Path(roundedRect: thumb, cornerRadius: 1.4), with: gradient(milkStops, across: thumb))
        context.stroke(Path(roundedRect: thumb, cornerRadius: 1.4), with: .color(color(0xA0A8B0)), lineWidth: 0.6)

        let barrel = CGRect(x: -6, y: 49, width: 12, height: 58)
        context.fill(Path(roundedRect: barrel, cornerRadius: 1), with: gradient(glassStops, across: barrel))
        context.fill(Path(CGRect(x: -5.5, y: 49, width: 11, height: content)), with: .color(color(0x6EAFFF, opacity: 0.5)))

        var stopper = Path()
        stopper.move(to: CGPoint(x: -5.6, y: 50.6))
        stopper.addQuadCurve(to: CGPoint(x: 5.6, y: 50.6), control: CGPoint(x: 0, y: 48.4))
        stopper.addLine(to: CGPoint(x: 5.6, y: 55))
        stopper.addLine(to: CGPoint(x: -5.6, y: 55))
        stopper.closeSubpath()
        context.fill(stopper.offsetBy(dx: 0, dy: content), with: .color(color(0x262628)))
        context.stroke(line(from: CGPoint(x: -5.6, y: 52.7 + content), to: CGPoint(x: 5.6, y: 52.7 + content)), with: .color(color(0x505055)), lineWidth: 0.7)

        context.stroke(Path(roundedRect: barrel, cornerRadius: 1), with: .color(outline), lineWidth: 0.8)
        context.stroke(line(from: CGPoint(x: -4, y: 51), to: CGPoint(x: -4, y: 105)), with: .color(Color.white.opacity(0.9)), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
        for units in stride(from: 0, through: 200, by: 10) {
            let y = 49 + plungerTravel * CGFloat(units) / 200
            let isMajor = units % 50 == 0
            context.stroke(line(from: CGPoint(x: 6, y: y), to: CGPoint(x: isMajor ? 0.8 : 3.2, y: y)), with: .color(color(0x2C2C2E)), lineWidth: isMajor ? 0.55 : 0.4)
        }

        let flange = Path(roundedRect: CGRect(x: -13.5, y: 107, width: 27, height: 2.8), cornerRadius: 1.4)
        context.fill(flange, with: .color(color(0xEEF1F4)))
        context.stroke(flange, with: .color(outline), lineWidth: 0.6)

        let barrelTip = polygon([CGPoint(x: -6, y: 49), CGPoint(x: -4.6, y: 46), CGPoint(x: 4.6, y: 46), CGPoint(x: 6, y: 49)])
        context.fill(barrelTip, with: .color(color(0xE8ECF0)))
        context.stroke(barrelTip, with: .color(outline), lineWidth: 0.5)

        let luerLock = Path(roundedRect: CGRect(x: -4.6, y: 40, width: 9.2, height: 6), cornerRadius: 0.8)
        context.fill(luerLock, with: .color(color(0xEDF0F3)))
        context.stroke(luerLock, with: .color(outline), lineWidth: 0.5)
        var thread = line(from: CGPoint(x: -4.6, y: 41.6), to: CGPoint(x: 4.6, y: 43.1))
        thread.addPath(line(from: CGPoint(x: -4.6, y: 43.6), to: CGPoint(x: 4.6, y: 45.1)))
        context.stroke(thread, with: .color(color(0xB3BAC1)), lineWidth: 0.5)

        let hub = polygon([
            CGPoint(x: -1.3, y: 30), CGPoint(x: 1.3, y: 30), CGPoint(x: 3.1, y: 34),
            CGPoint(x: 3.1, y: 40), CGPoint(x: -3.1, y: 40), CGPoint(x: -3.1, y: 34)
        ])
        context.fill(hub, with: .color(color(0xFAFBFC)))
        context.stroke(hub, with: .color(outline), lineWidth: 0.5)
        for x: CGFloat in [3.1, -4.2] {
            let fin = Path(CGRect(x: x, y: 35, width: 1.1, height: 5))
            context.fill(fin, with: .color(color(0xE6EAEE)))
            context.stroke(fin, with: .color(outline), lineWidth: 0.35)
        }

        let needle = polygon([CGPoint(x: -0.6, y: 30.5), CGPoint(x: 0.6, y: 30.5), CGPoint(x: 0.6, y: 2.4), CGPoint(x: -0.6, y: 0)])
        context.fill(needle, with: gradient(steelStops, across: CGRect(x: -0.6, y: 0, width: 1.2, height: 30.5)))
    }

    private static func gradient(_ stops: [Gradient.Stop], across rect: CGRect) -> GraphicsContext.Shading {
        .linearGradient(Gradient(stops: stops), startPoint: CGPoint(x: rect.minX, y: rect.midY), endPoint: CGPoint(x: rect.maxX, y: rect.midY))
    }

    private static func line(from start: CGPoint, to end: CGPoint) -> Path {
        Path { path in
            path.move(to: start)
            path.addLine(to: end)
        }
    }

    private static func polygon(_ points: [CGPoint]) -> Path {
        Path { path in
            path.addLines(points)
            path.closeSubpath()
        }
    }

    private static func color(_ hex: UInt32, opacity: Double = 1) -> Color {
        Color(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

#Preview {
    PodFillAnimationView(podImageName: "PodBottomBlueTab", clock: .running(since: Date()))
}
