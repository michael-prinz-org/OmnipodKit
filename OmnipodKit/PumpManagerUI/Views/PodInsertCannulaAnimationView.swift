//
//  PodInsertCannulaAnimationView.swift
//  OmnipodKit
//
//  Copyright © 2026 LoopKit Authors. All rights reserved.
//

import SwiftUI
import QuartzCore

/// One moment of the insert cannula animation. Unlike fill and attach it does not loop: it follows the view model state.
struct PodInsertCannulaAnimationFrame {
    typealias StepState = PodFillAnimationFrame.StepState

    enum Phase: Equatable {
        case ready
        case starting
        case inserting(finishTime: CFTimeInterval)
        case checking
        case finished
        case failed

        init(_ state: InsertCannulaViewModel.InsertCannulaViewModelState) {
            switch state {
            case .ready:
                self = .ready
            case .startingInsertion:
                self = .starting
            case .inserting(let finishTime):
                self = .inserting(finishTime: finishTime)
            case .checkingInsertion:
                self = .checking
            case .finished:
                self = .finished
            case .error:
                self = .failed
            }
        }
    }

    /// The pod delivers the 0.5 U insertion bolus as 10 pulses.
    static let pulseCount = 10
    private static let firstPulse: TimeInterval = 1.0
    private static let dropTravel: TimeInterval = 0.4

    let phase: Phase
    /// Seconds since `phase` began.
    let elapsed: TimeInterval
    /// Length of the inserting phase, from the finish time the pod reported.
    let insertionDuration: TimeInterval
    let reduceMotion: Bool

    private func progress(_ start: Double, _ end: Double) -> Double {
        PodAttachAnimationFrame.progress(elapsed, from: start, to: end)
    }

    private static func easeOut(_ x: Double) -> Double {
        1 - pow(1 - x, 3)
    }

    private static func easeInOut(_ x: Double) -> Double {
        x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
    }

    private var isInserted: Bool { phase == .checking || phase == .finished }

    private var isInserting: Bool {
        if case .inserting = phase {
            return true
        }
        return false
    }

    // MARK: Pod on the skin

    /// Ring pulsing around the viewing window while waiting for the slide.
    var hint: Double? {
        guard phase == .ready && !reduceMotion else {
            return nil
        }
        return elapsed.truncatingRemainder(dividingBy: 2) / 2
    }

    /// The click of the inserter, spreading over the skin.
    var click: Double? {
        guard isInserting && !reduceMotion && elapsed < 0.9 else {
            return nil
        }
        return elapsed / 0.9
    }

    var pink: Double {
        if isInserted || (isInserting && reduceMotion) {
            return 1
        }
        return isInserting ? progress(0.85, 1.3) : 0
    }

    // MARK: Cross-section in the lens

    var insertion: Double {
        if isInserted || (isInserting && reduceMotion) {
            return 1
        }
        return isInserting ? Self.easeOut(progress(0.05, 0.22)) : 0
    }

    var needleRetraction: Double {
        if isInserted || (isInserting && reduceMotion) {
            return 1
        }
        return isInserting ? Self.easeInOut(progress(0.45, 0.85)) : 0
    }

    private var pulseInterval: TimeInterval {
        max(0.05, (insertionDuration - Self.firstPulse - 0.3) / Double(Self.pulseCount))
    }

    /// Insulin drops on their way down the cannula, 0 at the pod and 1 at the tip.
    var drops: [Double] {
        guard isInserting && !reduceMotion else {
            return []
        }
        return (0..<Self.pulseCount).compactMap { pulse in
            let travel = (elapsed - Self.firstPulse - Double(pulse) * pulseInterval) / Self.dropTravel
            return travel >= 0 && travel < 1 ? travel : nil
        }
    }

    /// Insulin delivered at the cannula tip, 0 to 1.
    var depot: Double {
        if isInserted || (isInserting && reduceMotion) {
            return 1
        }
        guard isInserting else {
            return 0
        }
        let delivered = (0..<Self.pulseCount).map { pulse in
            progress(Self.firstPulse + Double(pulse) * pulseInterval + Self.dropTravel, Self.firstPulse + Double(pulse) * pulseInterval + Self.dropTravel + 0.25)
        }
        return delivered.reduce(0, +) / Double(Self.pulseCount)
    }

    var lens: Double {
        switch phase {
        case .ready, .failed:
            return 0
        case .starting:
            return reduceMotion ? 1 : PodAttachAnimationFrame.easeOutBack(progress(0.1, 0.6))
        default:
            return 1
        }
    }

    /// Cross-fade of the lens from the cross-section to the pink viewing window.
    var lensShowsWindow: Double {
        switch phase {
        case .checking:
            return reduceMotion ? 1 : Self.easeInOut(progress(0.2, 0.9))
        case .finished:
            return 1
        default:
            return 0
        }
    }

    var badge: Double {
        guard phase == .finished else {
            return 0
        }
        return reduceMotion ? 1 : PodAttachAnimationFrame.easeOutBack(progress(0.15, 0.5))
    }

    // MARK: Instructions and action button

    func step(_ index: Int) -> StepState {
        switch phase {
        case .ready:
            return index == 0 ? .active : .waiting
        case .finished:
            return .done
        case .failed:
            return .active
        default:
            return index == 0 ? .done : .active
        }
    }

    var stepPulse: Double { sin(.pi * elapsed.truncatingRemainder(dividingBy: 1)) }

    /// Hint on the slide button while ready, then on the continue button once inserted.
    var actionPulse: Double {
        switch phase {
        case .ready:
            let time = elapsed.truncatingRemainder(dividingBy: 2.4)
            return time < 1.2 ? sin(.pi * time / 1.2) : 0
        case .finished where elapsed >= 0.4:
            return sin(.pi * (elapsed - 0.4).truncatingRemainder(dividingBy: 1.2) / 1.2)
        default:
            return 0
        }
    }
}

/// The current phase and when it began; frames are derived from it at render time.
struct PodInsertCannulaAnimationClock {
    let phase: PodInsertCannulaAnimationFrame.Phase
    let start: CFTimeInterval
    /// False for Reduce Motion and compact layouts: the scene shows still frames and the steps are a plain list.
    var isAnimated = true

    var isRunning: Bool { isAnimated && phase != .failed }

    var synchronizesInstructions: Bool { isAnimated && phase != .failed }

    func frame(at now: CFTimeInterval = CACurrentMediaTime()) -> PodInsertCannulaAnimationFrame {
        var insertionDuration: TimeInterval = 0
        if case .inserting(let finishTime) = phase {
            insertionDuration = max(0.5, finishTime - start)
        }
        return PodInsertCannulaAnimationFrame(phase: phase, elapsed: max(0, now - start), insertionDuration: insertionDuration, reduceMotion: !isAnimated)
    }
}

struct PodInsertCannulaAnimationView: View {
    let clock: PodInsertCannulaAnimationClock

    var body: some View {
        TimelineView(.animation(paused: !clock.isRunning)) { _ in
            PodInsertCannulaSceneView(moment: clock.frame())
        }
        .opacity(clock.phase == .failed ? 0.5 : 1)
        .frame(maxWidth: .infinity)
        .padding(.vertical)
        .accessibilityHidden(true)
    }
}

/// Instruction list whose two steps follow the insertion: slide, then wait.
struct PodInsertCannulaInstructionList: View {
    let instructions: [String]
    let clock: PodInsertCannulaAnimationClock

    var body: some View {
        TimelineView(.animation(paused: !clock.isRunning)) { _ in
            let moment = clock.frame()
            VStack(alignment: .leading, spacing: 10) {
                ForEach(instructions.indices, id: \.self) { index in
                    let state = moment.step(index)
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

/// Pulsing ring around the slide button (capsule) or the continue button.
struct PodInsertCannulaActionPulse: View {
    let clock: PodInsertCannulaAnimationClock
    let isCapsule: Bool

    var body: some View {
        if clock.synchronizesInstructions {
            TimelineView(.animation) { _ in
                let pulse = CGFloat(clock.frame().actionPulse)
                Group {
                    if isCapsule {
                        Capsule().stroke(Color.accentColor.opacity(0.3 * Double(pulse)), lineWidth: 7 * pulse)
                    } else {
                        RoundedRectangle(cornerRadius: 10 + 3.5 * pulse)
                            .stroke(Color.accentColor.opacity(0.3 * Double(pulse)), lineWidth: 7 * pulse)
                    }
                }
                .padding(-3.5 * pulse)
            }
        }
    }
}

// MARK: - Scene

private enum PodInsertCannulaScene {
    /// The pod top lies where the attach animation leaves it on the skin plane.
    static let podFrame = CGRect(origin: PodAttachScene.targetOffset, size: PodAttachScene.topImageFrame.size)
    static let podImagePixels = CGSize(width: 238, height: 189)
    /// Viewing window in the Pod image (pink once the cannula is in), measured at (168, 101) on the @3x asset.
    static let windowPixel = CGPoint(x: 168, y: 101)
    static let site = CGPoint(
        x: podFrame.minX + windowPixel.x * podFrame.width / podImagePixels.width,
        y: podFrame.minY + windowPixel.y * podFrame.width / podImagePixels.width
    )

    static let lensCenter = CGPoint(x: 94, y: 86)
    static let lensRadius: CGFloat = 66
    /// Pod image in the lens, in pt per @3x pixel.
    static let lensZoom: CGFloat = 2.2
    static let calloutRadius: CGFloat = 9
    /// Cannula exit point of the cross-section relative to the lens centre.
    static let crossSectionOffset = CGPoint(x: -14, y: -16)
}

/// Schematic cut through pod, adhesive pad, skin and fat; the cannula points forward, towards the viewing window end.
private enum PodCannulaCrossSection {
    static let exit = CGPoint(x: 150, y: 52)
    static let length: CGFloat = 72
    static let direction = CGVector(dx: cos(CGFloat.pi / 3), dy: sin(CGFloat.pi / 3))
    static let windowX: CGFloat = 149

    static func point(_ distance: CGFloat) -> CGPoint {
        CGPoint(x: exit.x + direction.dx * distance, y: exit.y + direction.dy * distance)
    }

    static func draw(in context: inout GraphicsContext, moment: PodInsertCannulaAnimationFrame, pink: Color) {
        context.fill(Path(CGRect(x: -60, y: 80, width: 320, height: 120)), with: .color(color(0xF6E1B3)))
        for row in 0..<5 {
            for column in -1..<13 {
                let center = CGPoint(x: CGFloat(column * 17 + (row % 2 == 1 ? 8 : 0)), y: CGFloat(89 + row * 15))
                let cell = Path(ellipseIn: CGRect(x: center.x - 8, y: center.y - 6.8, width: 16, height: 13.6))
                context.fill(cell, with: .color(color(0xF9E9C6)))
                context.stroke(cell, with: .color(color(0xE7CB8E)), lineWidth: 0.8)
            }
        }
        context.fill(Path(CGRect(x: -60, y: 62, width: 320, height: 18)), with: .color(color(0xEDBFA2)))
        context.fill(Path(CGRect(x: -60, y: 56, width: 320, height: 6)), with: .color(color(0xD9A07F)))

        let depot = CGFloat(moment.depot.squareRoot())
        if depot > 0 {
            let center = point(length + 3)
            context.drawLayer { layer in
                layer.translateBy(x: center.x, y: center.y)
                layer.scaleBy(x: 1, y: 11.0 / 17)
                let radius = 17 * depot
                layer.fill(
                    Path(ellipseIn: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius)),
                    with: .radialGradient(
                        Gradient(colors: [color(0x6CC7FF, opacity: 0.75), color(0x6CC7FF, opacity: 0)]),
                        center: .zero,
                        startRadius: 0,
                        endRadius: radius
                    )
                )
            }
        }

        context.drawLayer { layer in
            // Needle and cannula only show below the pod.
            layer.clip(to: Path(CGRect(x: -60, y: exit.y, width: 320, height: 200)))
            let offset = (CGFloat(moment.insertion) - 1) * length
            layer.translateBy(x: direction.dx * offset, y: direction.dy * offset)

            let cannula = line(from: point(-30), to: point(length))
            layer.stroke(cannula, with: .color(color(0x97A1AB)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
            layer.stroke(cannula, with: .color(Color.white.opacity(0.93)), style: StrokeStyle(lineWidth: 3.2, lineCap: .round))

            for travel in moment.drops.prefix(2) {
                let center = point(length * CGFloat(travel))
                let opacity = travel < 0.85 ? 1 : (1 - travel) / 0.15
                layer.fill(Path(ellipseIn: CGRect(x: center.x - 1.9, y: center.y - 1.9, width: 3.8, height: 3.8)), with: .color(color(0x2EA8F5, opacity: opacity)))
            }

            layer.drawLayer { needle in
                let back = -CGFloat(moment.needleRetraction) * (length + 14)
                needle.translateBy(x: direction.dx * back, y: direction.dy * back)
                needle.stroke(line(from: point(-40), to: point(length + 5)), with: .color(color(0x5F6770)), lineWidth: 1.3)
                let base = point(length + 5)
                let side = CGVector(dx: -direction.dy * 0.9, dy: direction.dx * 0.9)
                var tip = Path()
                tip.move(to: CGPoint(x: base.x + side.dx, y: base.y + side.dy))
                tip.addLine(to: point(length + 9))
                tip.addLine(to: CGPoint(x: base.x - side.dx, y: base.y - side.dy))
                tip.closeSubpath()
                needle.fill(tip, with: .color(color(0x5F6770)))
            }
        }

        var adhesive = Path()
        adhesive.move(to: CGPoint(x: 18, y: 52))
        adhesive.addLine(to: CGPoint(x: 198, y: 52))
        adhesive.addQuadCurve(to: CGPoint(x: 198, y: 56), control: CGPoint(x: 201, y: 54))
        adhesive.addLine(to: CGPoint(x: 18, y: 56))
        adhesive.addQuadCurve(to: CGPoint(x: 18, y: 52), control: CGPoint(x: 15, y: 54))
        adhesive.closeSubpath()
        context.fill(adhesive, with: .color(.white))
        context.stroke(adhesive, with: .color(color(0xD2D7DD)), lineWidth: 0.7)

        let nub = Path(roundedRect: CGRect(x: 183, y: 30, width: 11, height: 14), cornerRadius: 3)
        context.fill(nub, with: .color(color(0xD5D9DE)))
        context.stroke(nub, with: .color(color(0xBFC5CC)), lineWidth: 0.7)

        var body = Path()
        body.move(to: CGPoint(x: 30, y: 52))
        body.addLine(to: CGPoint(x: 30, y: 32))
        body.addQuadCurve(to: CGPoint(x: 46, y: 16), control: CGPoint(x: 30, y: 16))
        body.addLine(to: CGPoint(x: 170, y: 16))
        body.addQuadCurve(to: CGPoint(x: 186, y: 32), control: CGPoint(x: 186, y: 16))
        body.addLine(to: CGPoint(x: 186, y: 52))
        body.closeSubpath()
        context.fill(body, with: .color(color(0xF4F5F7)))
        context.stroke(body, with: .color(color(0xBFC5CC)), lineWidth: 0.9)

        let window = line(from: CGPoint(x: windowX - 8, y: 16.6), to: CGPoint(x: windowX + 8, y: 16.6))
        let windowStyle = StrokeStyle(lineWidth: 2.4, lineCap: .round)
        context.stroke(window, with: .color(color(0xC9CED4)), style: windowStyle)
        if moment.pink > 0 {
            context.stroke(window, with: .color(pink.opacity(moment.pink)), style: windowStyle)
        }
    }

    private static func line(from start: CGPoint, to end: CGPoint) -> Path {
        Path { path in
            path.move(to: start)
            path.addLine(to: end)
        }
    }
}

private struct PodInsertCannulaSceneView: View {
    let moment: PodInsertCannulaAnimationFrame

    @Environment(\.colorScheme) private var colorScheme

    private var isDark: Bool { colorScheme == .dark }
    private var pink: Color { isDark ? color(0xF0619B) : color(0xE8508E) }
    private var lensStroke: Color { isDark ? color(0x98989D) : color(0x48484A) }

    var body: some View {
        let inset = PodAttachScene.planeInset
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                context.translateBy(x: inset, y: inset)
                drawPlane(in: &context)
            }
            .frame(width: PodAttachScene.planeSize.width + 2 * inset, height: PodAttachScene.planeSize.height + 2 * inset)
            .projectionEffect(PodAttachSceneGeometry.skinPlaneTransform)

            Canvas { context, _ in
                drawLens(in: &context)
                drawBadges(in: &context)
            }
            .frame(width: PodAttachScene.size.width, height: PodAttachScene.size.height)
        }
        .frame(width: PodAttachScene.size.width, height: PodAttachScene.size.height, alignment: .topLeading)
    }

    // MARK: Skin plane

    private func drawPlane(in context: inout GraphicsContext) {
        let site = PodInsertCannulaScene.site
        PodAttachScene.drawSkinPatch(in: &context, dark: isDark)

        if let click = moment.click {
            for ring in 0..<3 {
                let progress = (click - 0.18 * Double(ring)) / 0.64
                guard progress > 0 && progress < 1 else {
                    continue
                }
                let radius = CGFloat(12 + 58 * progress)
                context.stroke(circle(at: site, radius: radius), with: .color(Color.accentColor.opacity(0.9 * (1 - progress))), lineWidth: 2.2)
            }
        }

        context.drawLayer { layer in
            layer.opacity = 0.55
            layer.addFilter(.blur(radius: 9))
            let rect = CGRect(x: 60, y: 46, width: 140, height: 110)
            layer.fill(Path(roundedRect: rect, cornerSize: CGSize(width: 63, height: 49.5)), with: .color(Color.black.opacity(0.45)))
        }

        context.draw(Image(frameworkImage: "Pod", decorative: true), in: PodInsertCannulaScene.podFrame)
        context.fill(diamond(at: site, size: 5.5), with: .color(color(0x96A0AC, opacity: 0.4)))
        if moment.pink > 0 {
            context.fill(diamond(at: site, size: 5.5), with: .color(pink.opacity(moment.pink)))
        }

        if let hint = moment.hint {
            context.stroke(circle(at: site, radius: CGFloat(5 + 12 * hint)), with: .color(Color.accentColor.opacity(1 - hint)), lineWidth: 2)
        } else if moment.phase == .ready {
            context.stroke(circle(at: site, radius: 5), with: .color(Color.accentColor.opacity(0.8)), lineWidth: 2)
        }
    }

    // MARK: Lens

    /// Magnifier like the "Cannula Inserted" image: a small circle on the pod, joined to the lens by its tangents.
    private func drawLens(in context: inout GraphicsContext) {
        let appear = moment.lens
        guard appear > 0 else {
            return
        }
        let site = PodAttachSceneGeometry.stagePoint(onPlane: PodInsertCannulaScene.site)
        let center = PodInsertCannulaScene.lensCenter
        let radius = PodInsertCannulaScene.lensRadius
        let small = PodInsertCannulaScene.calloutRadius

        context.drawLayer { callout in
            callout.opacity = min(1, max(0, (appear - 0.6) / 0.4))
            callout.stroke(circle(at: site, radius: small), with: .color(lensStroke), lineWidth: 1.3)
            for tangent in Self.tangents(from: site, radius: small, to: center, radius: radius) {
                var path = Path()
                path.move(to: tangent.start)
                path.addLine(to: tangent.end)
                callout.stroke(path, with: .color(lensStroke), lineWidth: 1.3)
            }
        }

        context.drawLayer { lens in
            lens.opacity = min(1, 3 * appear)
            lens.translateBy(x: center.x, y: center.y)
            lens.scaleBy(x: CGFloat(appear), y: CGFloat(appear))
            let glass = circle(at: .zero, radius: radius)
            let background = Color(UIColor.secondarySystemGroupedBackground)
            lens.fill(glass, with: .color(background))
            lens.drawLayer { inside in
                inside.clip(to: glass)
                if moment.lensShowsWindow < 1 {
                    inside.drawLayer { section in
                        let offset = PodInsertCannulaScene.crossSectionOffset
                        section.translateBy(x: offset.x - PodCannulaCrossSection.exit.x, y: offset.y - PodCannulaCrossSection.exit.y)
                        PodCannulaCrossSection.draw(in: &section, moment: moment, pink: pink)
                    }
                }
                if moment.lensShowsWindow > 0 {
                    inside.drawLayer { window in
                        window.opacity = moment.lensShowsWindow
                        window.fill(glass, with: .color(background))
                        let zoom = PodInsertCannulaScene.lensZoom
                        let pixel = PodInsertCannulaScene.windowPixel
                        let size = PodInsertCannulaScene.podImagePixels
                        window.draw(
                            Image(frameworkImage: "Pod", decorative: true),
                            in: CGRect(x: -pixel.x * zoom, y: -pixel.y * zoom, width: size.width * zoom, height: size.height * zoom)
                        )
                        window.fill(diamond(at: .zero, size: 13), with: .color(color(0x96A0AC, opacity: 0.35)))
                        window.fill(diamond(at: .zero, size: 13), with: .color(pink.opacity(moment.pink)))
                    }
                }
            }
            lens.stroke(glass, with: .color(lensStroke), lineWidth: 1.6)
        }
    }

    private func drawBadges(in context: inout GraphicsContext) {
        if moment.badge > 0 {
            let center = PodInsertCannulaScene.lensCenter
            let offset = PodInsertCannulaScene.lensRadius * 0.7
            context.drawLayer { layer in
                layer.translateBy(x: center.x + offset, y: center.y - offset)
                layer.scaleBy(x: CGFloat(moment.badge), y: CGFloat(moment.badge))
                PodAttachScene.drawCheckBadge(radius: 13, lineWidth: 2.6, in: &layer)
            }
        }

        if moment.phase == .failed {
            let site = PodAttachSceneGeometry.stagePoint(onPlane: PodInsertCannulaScene.site)
            context.drawLayer { layer in
                layer.translateBy(x: site.x, y: site.y - 4)
                layer.fill(circle(at: .zero, radius: 13), with: .color(Color(UIColor.systemRed)))
                layer.fill(Path(roundedRect: CGRect(x: -1.6, y: -7, width: 3.2, height: 8.5), cornerRadius: 1.6), with: .color(.white))
                layer.fill(circle(at: CGPoint(x: 0, y: 5.2), radius: 1.8), with: .color(.white))
            }
        }
    }

    // MARK: Helpers

    /// Outer tangents between two circles.
    private static func tangents(from a: CGPoint, radius ra: CGFloat, to b: CGPoint, radius rb: CGFloat) -> [(start: CGPoint, end: CGPoint)] {
        let dx = b.x - a.x, dy = b.y - a.y
        let distance = (dx * dx + dy * dy).squareRoot()
        guard distance > abs(ra - rb) + 1 else {
            return []
        }
        let base = atan2(dy, dx)
        let spread = acos((ra - rb) / distance)
        return [base + spread, base - spread].map { angle in
            (CGPoint(x: a.x + ra * cos(angle), y: a.y + ra * sin(angle)), CGPoint(x: b.x + rb * cos(angle), y: b.y + rb * sin(angle)))
        }
    }

    private func circle(at center: CGPoint, radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
    }

    private func diamond(at center: CGPoint, size: CGFloat) -> Path {
        Path(roundedRect: CGRect(x: -size / 2, y: -size / 2, width: size, height: size), cornerRadius: size / 6)
            .applying(CGAffineTransform(rotationAngle: .pi / 4).concatenating(CGAffineTransform(translationX: center.x, y: center.y)))
    }
}

private func color(_ hex: UInt32, opacity: Double = 1) -> Color {
    Color(
        red: Double((hex >> 16) & 0xFF) / 255,
        green: Double((hex >> 8) & 0xFF) / 255,
        blue: Double(hex & 0xFF) / 255,
        opacity: opacity
    )
}

#Preview {
    PodInsertCannulaAnimationView(clock: PodInsertCannulaAnimationClock(phase: .inserting(finishTime: CACurrentMediaTime() + 10), start: CACurrentMediaTime()))
}
