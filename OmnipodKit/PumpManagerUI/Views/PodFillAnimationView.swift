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

/// One moment of the priming animation: a lens over the pod shows a cut through it, the plunger stepping forward and the pump
/// clicking once per prime pulse, insulin filling the fluid path and dripping from the cannula inside the needle cap.
/// The lens rim has one segment per pulse. Unlike fill it does not loop: it follows the pairing view model state.
struct PodPrimeAnimationFrame {
    enum Phase: Equatable {
        /// Prime command sent, finish time not known yet.
        case starting
        case priming(finishTime: CFTimeInterval)
        case finished

        init?(_ state: PairPodViewModel.PairPodViewModelState) {
            switch state {
            case .priming(let finishTime):
                if let finishTime {
                    self = .priming(finishTime: finishTime)
                } else {
                    self = .starting
                }
            case .finished:
                self = .finished
            default:
                return nil
            }
        }
    }

    static let pulseInterval: TimeInterval = Pod.secondsPerPrimePulse
    static let pulseCount = Int((Pod.primeUnits * Pod.pulsesPerUnit).rounded())
    /// The prime bolus plus the margin PodCommsSession.prime() adds to its finish time.
    static let primeDuration: TimeInterval = Pod.primeUnits / Pod.primeDeliveryRate + 3
    static let dropTravel: TimeInterval = 0.9
    /// Share of the pulses it takes for insulin to fill the fluid path.
    static let pathFillShare: Double = 0.45

    let phase: Phase
    /// Seconds since `phase` began.
    let elapsed: TimeInterval
    /// Seconds since the lens first appeared.
    let lensElapsed: TimeInterval
    /// Seconds since the pod started its prime pulses, known once it reported the finish time.
    let primeElapsed: TimeInterval?
    let reduceMotion: Bool

    private func progress(_ start: Double, _ end: Double) -> Double {
        PodAttachAnimationFrame.progress(elapsed, from: start, to: end)
    }

    private var isPumping: Bool {
        guard case .priming = phase, let primeElapsed else {
            return false
        }
        return !reduceMotion && primeElapsed < Double(Self.pulseCount) * Self.pulseInterval
    }

    // MARK: Pulses and units

    /// Prime pulses given so far.
    var pulses: Int {
        switch phase {
        case .starting:
            return 0
        case .priming:
            guard let primeElapsed else {
                return 0
            }
            return min(Self.pulseCount, max(0, Int(primeElapsed / Self.pulseInterval) + 1))
        case .finished:
            return Self.pulseCount
        }
    }

    var pulseProgress: Double { Double(pulses) / Double(Self.pulseCount) }

    /// Units delivered so far, nil while the pod has not said when it started.
    var unitsDelivered: Double? {
        if phase == .starting {
            return nil
        }
        return Double(pulses) / Pod.pulsesPerUnit
    }

    /// How far insulin has filled the fluid path from the pump to the cannula, 0 to 1.
    var pathFill: Double {
        let continuous: Double
        if let primeElapsed, case .priming = phase {
            continuous = primeElapsed / (Double(Self.pulseCount) * Self.pulseInterval)
        } else {
            continuous = pulseProgress
        }
        let x = min(1, max(0, continuous / Self.pathFillShare))
        return 1 - pow(1 - x, 2)
    }

    // MARK: Motion

    /// Seconds since the current prime pulse.
    private var pulseElapsed: TimeInterval { (primeElapsed ?? 0).truncatingRemainder(dividingBy: Self.pulseInterval) }

    /// The click of each prime pulse, 0 to 1.
    var click: Double? {
        guard isPumping && pulseElapsed < 0.45 else {
            return nil
        }
        return pulseElapsed / 0.45
    }

    /// Plunger and pump push of the current pulse, 0 to 1.
    var push: Double {
        guard let click, click < 0.5 else {
            return 0
        }
        return sin(.pi * click / 0.5)
    }

    /// Insulin drops on their way along the fluid path, 0 at the pump and 1 at the cannula.
    var drops: [Double] {
        guard isPumping, let primeElapsed else {
            return []
        }
        let last = Int(primeElapsed / Self.pulseInterval)
        let first = max(0, Int(((primeElapsed - Self.dropTravel) / Self.pulseInterval).rounded(.down)))
        guard first <= last else {
            return []
        }
        return (first...last).compactMap { pulse in
            let travel = (primeElapsed - Double(pulse) * Self.pulseInterval) / Self.dropTravel
            // A drop only gets as far as the insulin has reached.
            return travel >= 0 && travel < 1 && travel <= pathFill + 0.05 ? travel : nil
        }
    }

    /// The drop forming at the cannula tip and falling off, 0 to 1, once the fluid path is full.
    var outletDrop: Double? {
        guard isPumping, pathFill >= 1, let primeElapsed, primeElapsed >= Self.dropTravel else {
            return nil
        }
        let sinceArrival = (primeElapsed - Self.dropTravel).truncatingRemainder(dividingBy: Self.pulseInterval)
        return sinceArrival < 0.6 ? sinceArrival / 0.6 : nil
    }

    var podBounce: Double {
        guard let click, click < 0.4 else {
            return 0
        }
        return 0.3 * sin(.pi * click / 0.4)
    }

    /// Breathing of the rim while waiting for the pod to report its finish time.
    var waitingPulse: Double {
        guard phase == .starting && !reduceMotion else {
            return 0
        }
        return 0.5 - 0.5 * cos(2 * .pi * elapsed / 1.6)
    }

    var podGlow: Double {
        switch phase {
        case .starting:
            return 0.15 + 0.35 * waitingPulse
        case .priming:
            return 0.25 + 0.35 * pulseProgress + (click.map { 0.2 * (1 - $0) } ?? 0)
        case .finished:
            return reduceMotion ? 0.3 : 0.6 - 0.3 * progress(0.4, 1.6)
        }
    }

    /// The lens pops open when priming starts.
    var lens: Double {
        reduceMotion ? 1 : PodAttachAnimationFrame.easeOutBack(PodAttachAnimationFrame.progress(lensElapsed, from: 0, to: 0.5))
    }

    /// Check mark on the lens once priming is done.
    var badge: Double {
        guard phase == .finished else {
            return 0
        }
        return reduceMotion ? 1 : PodAttachAnimationFrame.easeOutBack(progress(0.15, 0.55))
    }
}

/// The current priming phase, when it began and when the lens first appeared; frames are derived from it at render time.
struct PodPrimeAnimationClock {
    let phase: PodPrimeAnimationFrame.Phase
    let start: CFTimeInterval
    let lensStart: CFTimeInterval
    /// False for Reduce Motion: the scene updates its counts but does not move.
    var isAnimated = true

    init(phase: PodPrimeAnimationFrame.Phase, start: CFTimeInterval, lensStart: CFTimeInterval? = nil) {
        self.phase = phase
        self.start = start
        self.lensStart = lensStart ?? start
    }

    func frame(at now: CFTimeInterval = CACurrentMediaTime()) -> PodPrimeAnimationFrame {
        var primeElapsed: TimeInterval?
        if case .priming(let finishTime) = phase {
            // The finish time includes the margin after the last pulse, so the pulses began a full prime duration before it.
            primeElapsed = max(0, now - (finishTime - PodPrimeAnimationFrame.primeDuration))
        }
        return PodPrimeAnimationFrame(
            phase: phase,
            elapsed: max(0, now - start),
            lensElapsed: max(0, now - lensStart),
            primeElapsed: primeElapsed,
            reduceMotion: !isAnimated
        )
    }
}

struct PodFillAnimationView: View {
    let podImageName: String
    let clock: PodFillAnimationClock
    /// While priming, the scene shows the lens with the pod pumping insulin to the cannula instead of the fill steps.
    var primeClock: PodPrimeAnimationClock? = nil

    /// Priming keeps the pulse count current even without motion, so it then ticks once a second.
    private var schedule: AnimationTimelineSchedule {
        if let primeClock {
            return .animation(minimumInterval: primeClock.isAnimated ? nil : 1, paused: false)
        }
        return .animation(paused: !clock.isRunning)
    }

    var body: some View {
        TimelineView(schedule) { context in
            PodFillSceneView(
                moment: PodFillAnimationFrame(time: clock.time(at: context.date)),
                prime: primeClock?.frame(),
                podImageName: podImageName
            )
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
    /// Pump in the middle of the pod, measured at (160, 98) on the @2x asset.
    static let pump = CGPoint(x: 109.2, y: 66.9)
    /// Priming lens above the pod, in scene coordinates.
    static let lensCenter = CGPoint(x: 100, y: 96)
    static let lensRadius: CGFloat = 70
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

    init(moment: PodFillAnimationFrame, bounce: Double) {
        let turn = CGFloat(PodFillScene.turn.radians)
        let tilt = CGFloat(PodFillScene.tilt.radians)
        // Pod plane: turned about z, then tilted back about x; z points towards the viewer.
        let u = Vector3(x: cos(turn), y: sin(turn) * cos(tilt), z: sin(turn) * sin(tilt))
        let v = Vector3(x: -sin(turn), y: cos(turn) * cos(tilt), z: cos(turn) * sin(tilt))
        let normal = Vector3(x: 0, y: -sin(tilt), z: cos(tilt))

        let center = Vector3(
            x: PodFillScene.podCenter.x - PodFillScene.vanishingPoint.x,
            y: PodFillScene.podCenter.y - PodFillScene.vanishingPoint.y,
            z: PodFillScene.bounceHeight * CGFloat(bounce)
        )
        let podOrigin = center + u * (-PodFillScene.podSize.width / 2) + v * (-PodFillScene.podSize.height / 2)
        podTransform = Self.projection(origin: podOrigin, u: u, v: v)

        // The syringe stands upright on the fill port, in the plane spanned by the pod's x axis and its normal.
        let port = podOrigin + u * PodFillScene.fillPort.x + v * PodFillScene.fillPort.y
        let tipHeight = PodFillScene.syringeScale * CGFloat(moment.needleTipHeight)
        let syringeOrigin = port + u * (-PodFillScene.syringeCanvas.width / 2) + normal * (PodFillScene.syringeCanvas.height + tipHeight)
        syringeTransform = Self.projection(origin: syringeOrigin, u: u, v: normal * -1)
    }

    /// Where a point of the pod image ends up in the scene.
    func scenePoint(onPod point: CGPoint) -> CGPoint {
        let m = podTransform
        let w = point.x * m.m13 + point.y * m.m23 + m.m33
        return CGPoint(
            x: (point.x * m.m11 + point.y * m.m21 + m.m31) / w,
            y: (point.x * m.m12 + point.y * m.m22 + m.m32) / w
        )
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
    let prime: PodPrimeAnimationFrame?
    let podImageName: String

    var body: some View {
        let geometry = PodFillSceneGeometry(moment: moment, bounce: prime?.podBounce ?? moment.podBounce)
        ZStack(alignment: .topLeading) {
            pod
                .projectionEffect(geometry.podTransform)
            if prime == nil {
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
            } else if let prime {
                let callout = geometry.scenePoint(onPod: PodFillScene.pump)
                Canvas { context, _ in
                    PodPrimeLens.draw(in: &context, moment: prime, callout: callout)
                }
                .frame(width: PodFillScene.size.width, height: PodFillScene.size.height)
            }
        }
        .frame(width: PodFillScene.size.width, height: PodFillScene.size.height, alignment: .topLeading)
    }

    private var pod: some View {
        let glow = prime?.podGlow ?? moment.podGlow
        return ZStack(alignment: .topLeading) {
            Image(frameworkImage: podImageName, decorative: true)
                .resizable()
                .frame(width: PodFillScene.podSize.width, height: PodFillScene.podSize.height)
                .shadow(color: Color.accentColor.opacity(0.75 * glow), radius: CGFloat(2 + 6 * glow))
            Canvas { context, _ in
                if let prime {
                    drawPumpMarks(prime, in: &context)
                } else {
                    drawPortMarks(in: &context)
                }
            }
        }
        .frame(width: PodFillScene.podSize.width, height: PodFillScene.podSize.height, alignment: .topLeading)
    }

    /// Ring marking the pump the lens looks into, and a ripple with each prime pulse.
    private func drawPumpMarks(_ prime: PodPrimeAnimationFrame, in context: inout GraphicsContext) {
        let pump = PodFillScene.pump
        context.stroke(
            Path(ellipseIn: CGRect(x: pump.x - 6, y: pump.y - 6, width: 12, height: 12)),
            with: .color(Color.accentColor.opacity(0.9 * min(1, prime.lens))),
            lineWidth: 1.6
        )
        if let click = prime.click {
            let radius = CGFloat(6 + 9 * click)
            context.stroke(
                Path(ellipseIn: CGRect(x: pump.x - radius, y: pump.y - radius, width: 2 * radius, height: 2 * radius)),
                with: .color(Color.accentColor.opacity(0.8 * (1 - click))),
                lineWidth: 1.6
            )
        }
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

/// Lens over the pod during priming: a schematic cut with reservoir and plunger, pump, fluid path and the cannula in the
/// needle cap, a units counter, and a rim with one segment per prime pulse.
private enum PodPrimeLens {
    private static let insulin = color(0x2EA8F5)
    private static let dropCore = color(0x0A78C8)
    private static let outline = color(0x9AA4AE)
    /// Fluid path from the pump to the cannula, in lens coordinates.
    private static let fluidPath: [CGPoint] = [
        CGPoint(x: -4, y: -14), CGPoint(x: 10, y: -14), CGPoint(x: 10, y: -2), CGPoint(x: 20, y: -2),
        CGPoint(x: 20, y: -14), CGPoint(x: 32, y: -14), CGPoint(x: 32, y: 22)
    ]
    private static let fluidPathLength: CGFloat = zip(fluidPath, fluidPath.dropFirst()).reduce(0) { $0 + distance($1.0, $1.1) }
    private static let cannulaTip = CGPoint(x: 32, y: 36)

    private static let unitsFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        return formatter
    }()

    static func draw(in context: inout GraphicsContext, moment: PodPrimeAnimationFrame, callout: CGPoint) {
        let scale = CGFloat(moment.lens)
        guard scale > 0 else {
            return
        }
        let center = PodFillScene.lensCenter
        let radius = PodFillScene.lensRadius

        // Dashed line from the lens to the pump on the pod.
        let lineStart = CGPoint(x: center.x + (callout.x - center.x) * 0.55, y: center.y + (callout.y - center.y) * 0.55)
        context.stroke(
            line(from: lineStart, to: callout),
            with: .color(Color.accentColor.opacity(0.6 * min(1, Double(scale)))),
            style: StrokeStyle(lineWidth: 1.4, dash: [3, 3])
        )

        context.translateBy(x: center.x, y: center.y)
        context.scaleBy(x: scale, y: scale)

        let lens = Path(ellipseIn: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius))
        context.drawLayer { layer in
            layer.addFilter(.shadow(color: Color.black.opacity(0.18), radius: 6))
            layer.fill(lens, with: .color(color(0xF4F7FA)))
        }

        context.drawLayer { layer in
            layer.clip(to: lens)
            drawCut(in: &layer, moment: moment)
            drawCounter(in: &layer, moment: moment)
        }

        drawRim(in: &context, moment: moment, radius: radius)

        if moment.badge > 0 {
            context.drawLayer { layer in
                layer.translateBy(x: 48, y: 48)
                layer.scaleBy(x: CGFloat(moment.badge), y: CGFloat(moment.badge))
                PodAttachScene.drawCheckBadge(radius: 13, lineWidth: 2.6, in: &layer)
            }
        }
    }

    private static func drawCut(in context: inout GraphicsContext, moment: PodPrimeAnimationFrame) {
        let housing = Path(roundedRect: CGRect(x: -62, y: -40, width: 124, height: 58), cornerRadius: 16)
        context.fill(housing, with: .color(.white))
        context.stroke(housing, with: .color(color(0xC9D0D7)), lineWidth: 1.2)

        // Reservoir with the plunger stepping forward pulse by pulse.
        let barrel = CGRect(x: -56, y: -26, width: 46, height: 24)
        let barrelPath = Path(roundedRect: barrel, cornerRadius: 5)
        context.fill(barrelPath, with: .color(color(0xEEF3F8)))
        let plungerX = barrel.minX + 4 + 8 * CGFloat(moment.pulseProgress)
        context.fill(Path(CGRect(x: plungerX + 4, y: barrel.minY + 2, width: barrel.maxX - 2 - (plungerX + 4), height: barrel.height - 4)), with: .color(insulin.opacity(0.55)))
        context.fill(Path(CGRect(x: plungerX, y: barrel.minY + 1.5, width: 4, height: barrel.height - 3)), with: .color(color(0x3A3D42)))
        context.fill(Path(CGRect(x: barrel.minX - 6, y: barrel.midY - 2, width: plungerX - barrel.minX + 6, height: 4)), with: .color(color(0xBFC7CF)))
        context.stroke(barrelPath, with: .color(outline), lineWidth: 1.2)
        context.stroke(line(from: CGPoint(x: barrel.maxX, y: -14), to: CGPoint(x: -4, y: -14)), with: .color(insulin.opacity(0.9)), lineWidth: 3)

        // Pump, lighting up with each pulse.
        let pump = Path(roundedRect: CGRect(x: -8, y: -24, width: 8, height: 20), cornerRadius: 2)
        let push = moment.push
        context.fill(pump, with: .color(push > 0 ? Color.accentColor.opacity(0.25 + 0.5 * push) : color(0xDDE3E9)))
        context.stroke(pump, with: .color(outline), lineWidth: 1)

        // Fluid path: empty, then filled up to a glowing front.
        let round = StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round)
        context.stroke(fluidPath(upTo: 1), with: .color(color(0xD3DAE1)), style: round)
        context.stroke(fluidPath(upTo: 1), with: .color(.white), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
        if moment.pathFill > 0 {
            context.stroke(fluidPath(upTo: moment.pathFill), with: .color(insulin.opacity(0.9)), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            if moment.pathFill < 1 {
                let front = point(onFluidPath: moment.pathFill)
                context.fill(
                    Path(ellipseIn: CGRect(x: front.x - 6, y: front.y - 6, width: 12, height: 12)),
                    with: .radialGradient(Gradient(colors: [insulin.opacity(0.9), insulin.opacity(0)]), center: front, startRadius: 0, endRadius: 6)
                )
            }
        }
        for travel in moment.drops {
            let center = point(onFluidPath: travel)
            let opacity = travel < 0.85 ? 1 : (1 - travel) / 0.15
            context.fill(Path(ellipseIn: CGRect(x: center.x - 2.2, y: center.y - 2.2, width: 4.4, height: 4.4)), with: .color(Color.white.opacity(opacity)))
            context.fill(Path(ellipseIn: CGRect(x: center.x - 1.4, y: center.y - 1.4, width: 2.8, height: 2.8)), with: .color(dropCore.opacity(opacity)))
        }

        // Needle cap with the cannula, and the drop at its tip.
        context.fill(Path(roundedRect: CGRect(x: 22, y: 14, width: 20, height: 36), cornerRadius: 5), with: .color(color(0x1E78E6, opacity: 0.85)))
        context.stroke(line(from: CGPoint(x: 32, y: 18), to: cannulaTip), with: .color(color(0xE8EEF3)), lineWidth: 2.4)
        if let drop = moment.outletDrop {
            if drop < 0.55 {
                let r = CGFloat(1 + 2.6 * drop / 0.55)
                context.fill(Path(ellipseIn: CGRect(x: cannulaTip.x - r, y: cannulaTip.y + 1, width: 2 * r, height: 2 * r)), with: .color(insulin))
            } else {
                let k = (drop - 0.55) / 0.45
                let r = CGFloat(3.2 * (1 - 0.3 * k))
                let y = cannulaTip.y + 4.6 + CGFloat(7 * k * k)
                context.fill(Path(ellipseIn: CGRect(x: cannulaTip.x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(insulin.opacity(1 - k)))
            }
        }
        if moment.phase == .finished {
            context.fill(Path(ellipseIn: CGRect(x: cannulaTip.x - 3, y: cannulaTip.y + 1, width: 6, height: 6)), with: .color(insulin.opacity(0.9)))
        }

        // "click" rising from the pump with each pulse.
        if let click = moment.click {
            context.draw(
                Text(LocalizedString("click", comment: "Sound of a pod pump pulse, shown in the priming animation"))
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(Color.accentColor.opacity(1 - click)),
                at: CGPoint(x: -4, y: -33 - 8 * CGFloat(click))
            )
        }
    }

    private static func drawCounter(in context: inout GraphicsContext, moment: PodPrimeAnimationFrame) {
        let units = moment.unitsDelivered.map(formatUnits) ?? "…"
        context.draw(
            Text(units)
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .foregroundColor(moment.phase == .finished ? Color(UIColor.systemGreen) : color(0x3A3A3C)),
            at: CGPoint(x: -8, y: 36)
        )
        let total = String(format: LocalizedString("of %@", comment: "Total prime amount under the units counter of the priming animation (1: amount with unit)"), formatUnits(Pod.primeUnits))
        context.draw(
            Text(total)
                .font(.system(size: 10))
                .foregroundColor(Color(UIColor.systemGray)),
            at: CGPoint(x: -8, y: 50)
        )
    }

    private static func drawRim(in context: inout GraphicsContext, moment: PodPrimeAnimationFrame, radius: CGFloat) {
        let rim = Path(ellipseIn: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius))
        context.stroke(rim, with: .color(.white), lineWidth: 7)

        let count = PodPrimeAnimationFrame.pulseCount
        let pulses = moment.pulses
        let gap = 0.9 * Double.pi / 180
        for index in 0..<count {
            let start = -Double.pi / 2 + 2 * Double.pi * Double(index) / Double(count) + gap / 2
            let end = -Double.pi / 2 + 2 * Double.pi * Double(index + 1) / Double(count) - gap / 2
            let segment = Path { path in
                path.addArc(center: .zero, radius: radius, startAngle: .radians(start), endAngle: .radians(end), clockwise: false)
            }
            let segmentColor: Color
            switch moment.phase {
            case .finished:
                segmentColor = Color(UIColor.systemGreen)
            case .starting:
                segmentColor = Color.accentColor.opacity(0.12 + 0.25 * moment.waitingPulse)
            case .priming:
                segmentColor = index < pulses ? Color.accentColor : color(0xE1E5EA)
            }
            var lineWidth: CGFloat = 4
            if index == pulses - 1, let click = moment.click {
                lineWidth += 3 * CGFloat(1 - click)
            }
            context.stroke(segment, with: .color(segmentColor), lineWidth: lineWidth)
        }
    }

    private static func formatUnits(_ units: Double) -> String {
        let number = unitsFormatter.string(from: NSNumber(value: units)) ?? String(format: "%.2f", units)
        return String(format: LocalizedString("%@ U", comment: "Format string for total delivery on pod details screen"), number)
    }

    private static func point(onFluidPath t: Double) -> CGPoint {
        var remaining = CGFloat(t) * fluidPathLength
        for (a, b) in zip(fluidPath, fluidPath.dropFirst()) {
            let length = distance(a, b)
            if remaining <= length {
                let k = remaining / length
                return CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)
            }
            remaining -= length
        }
        return fluidPath[fluidPath.count - 1]
    }

    private static func fluidPath(upTo end: Double) -> Path {
        Path { path in
            path.move(to: fluidPath[0])
            var remaining = CGFloat(end) * fluidPathLength
            for (a, b) in zip(fluidPath, fluidPath.dropFirst()) {
                let length = distance(a, b)
                if remaining >= length {
                    path.addLine(to: b)
                    remaining -= length
                } else {
                    let k = remaining / length
                    path.addLine(to: CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k))
                    break
                }
            }
        }
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(b.x - a.x, b.y - a.y)
    }

    private static func line(from start: CGPoint, to end: CGPoint) -> Path {
        Path { path in
            path.move(to: start)
            path.addLine(to: end)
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

#Preview("Priming") {
    PodFillAnimationView(
        podImageName: "PodBottomBlueTab",
        clock: .paused(at: 0),
        primeClock: PodPrimeAnimationClock(phase: .priming(finishTime: CACurrentMediaTime() + PodPrimeAnimationFrame.primeDuration), start: CACurrentMediaTime())
    )
}
