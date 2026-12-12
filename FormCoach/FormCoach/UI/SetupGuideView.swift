import FormCoachCore
import SwiftUI

/// Where to put the phone for the chosen exercise and view, as two diagrams and a short checklist.
struct SetupGuideView: View {
    let placement: PhonePlacement
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("\(placement.exercise.displayName) · \(placement.view.displayName) view")
                        .font(.headline)
                        .foregroundStyle(Theme.teal)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { diagrams }
                        VStack(spacing: 12) { diagrams }
                    }
                    chips
                    steps
                }
                .padding()
            }
            .navigationTitle("Set Up Your Phone")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .fontDesign(.rounded)
        .tint(Theme.teal)
        .presentationBackground(Theme.sheet)
    }

    @ViewBuilder
    private var diagrams: some View {
        DiagramCard(title: "From above") {
            PlacementDiagram(placement: placement, kind: .above)
        }
        DiagramCard(title: "Height") {
            PlacementDiagram(placement: placement, kind: .height)
        }
    }

    private var chips: some View {
        HStack(spacing: 8) {
            Chip(symbol: placement.orientation == .portrait ? "iphone" : "iphone.landscape", text: placement.orientation.displayName)
            Chip(symbol: "ruler", text: placement.distanceLabel)
            Chip(symbol: "arrow.up.and.down", text: placement.heightLabel)
            Chip(symbol: "camera.viewfinder", text: placement.aimLabel)
        }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(placement.steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(index + 1)")
                        .font(.subheadline.bold().monospacedDigit())
                        .foregroundStyle(Theme.navy)
                        .frame(width: 24, height: 24)
                        .background(Theme.teal, in: Circle())
                    Text(step)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct DiagramCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased())
                .font(.caption.weight(.bold))
                .tracking(1)
                .foregroundStyle(.secondary)
            content
                .frame(minWidth: 280, maxWidth: .infinity)
                .frame(height: 170)
        }
        .padding(12)
        .background(Theme.navy, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct Chip: View {
    let symbol: String
    let text: String

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(Theme.teal)
            Text(text)
                .font(.caption.weight(.medium))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 64)
        .padding(.horizontal, 4)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// A plan of the phone and the person, from above or from the side. Abstract shapes only, never a picture of a person.
/// Drawn in meters with the phone at the origin, so distances and heights are to scale within each diagram.
struct PlacementDiagram: View {
    enum Kind {
        case above
        case height
    }

    let placement: PhonePlacement
    let kind: Kind

    private static let figureColor = Color.white.opacity(0.85)

    var body: some View {
        Canvas { context, size in
            switch kind {
            case .above: drawAbove(in: &context, size: size)
            case .height: drawHeight(in: &context, size: size)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(description)
    }

    private var description: String {
        switch kind {
        case .above: "The phone \(placement.distanceLabel) away, \(placement.aimLabel.lowercased())."
        case .height: "The phone \(placement.heightLabel.lowercased()), turned to \(placement.orientation.rawValue)."
        }
    }

    private var isLying: Bool { placement.exercise != .squat }

    /// Maps meters to points, fitting `world` into `size` and flipping y when `yUp`.
    private struct Mapping {
        let world: CGRect
        let size: CGSize
        let yUp: Bool

        var scale: CGFloat { min(size.width / world.width, size.height / world.height) }

        func callAsFunction(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            let offsetX = (size.width - world.width * scale) / 2
            let offsetY = (size.height - world.height * scale) / 2
            let localY = yUp ? world.maxY - y : y - world.minY
            return CGPoint(x: offsetX + (x - world.minX) * scale, y: offsetY + localY * scale)
        }

        func length(_ meters: CGFloat) -> CGFloat { meters * scale }
    }

    // MARK: - From above

    /// The phone looks right, along +x. The person faces it in a front view and is side-on in a side view.
    private func drawAbove(in context: inout GraphicsContext, size: CGSize) {
        let distance = (placement.distanceMeters.lowerBound + placement.distanceMeters.upperBound) / 2
        let bodyLength = 1.75
        let bodyWidth = 0.42
        // The person's footprint. A lying front view is measured to the near end: the hands or the feet.
        let person: CGRect
        switch (isLying, placement.view) {
        case (false, _): person = CGRect(x: distance - 0.15, y: -0.26, width: 0.3, height: 0.52)
        case (true, .front): person = CGRect(x: distance, y: -bodyWidth / 2, width: bodyLength, height: bodyWidth)
        case (true, .side): person = CGRect(x: distance - bodyWidth / 2, y: -bodyLength / 2, width: bodyWidth, height: bodyLength)
        }
        let top = min(person.minY, -0.5) - 0.2
        let bottom = max(person.maxY, 0.5) + 0.45
        let map = Mapping(world: CGRect(x: -0.4, y: top, width: person.maxX + 0.7, height: bottom - top), size: size, yUp: false)

        // Field of view: wider across when the phone is landscape.
        let halfAngle = placement.orientation == .landscape ? 0.6 : 0.4
        let reach = person.maxX + 0.3
        var cone = Path()
        cone.move(to: map(0, 0))
        cone.addLine(to: map(reach, -reach * tan(halfAngle)))
        cone.addLine(to: map(reach, reach * tan(halfAngle)))
        cone.closeSubpath()
        context.fill(cone, with: .linearGradient(
            Gradient(colors: [Theme.teal.opacity(0.45), Theme.teal.opacity(0.05)]),
            startPoint: map(0, 0),
            endPoint: map(reach, 0)
        ))

        if isLying {
            let mat = CGRect(origin: map(person.minX - 0.12, person.minY - 0.12), size: .zero)
                .union(CGRect(origin: map(person.maxX + 0.12, person.maxY + 0.12), size: .zero))
            context.fill(Path(roundedRect: mat, cornerRadius: 6), with: .color(.white.opacity(0.1)))
            drawLyingFromAbove(in: &context, map: map, person: person)
        } else {
            drawStandingFromAbove(in: &context, map: map, center: CGPoint(x: distance, y: 0))
        }

        // The phone, edge-on: a landscape phone is wider from above.
        let phoneWidth: CGFloat = placement.orientation == .landscape ? 30 : 16
        let phone = CGRect(x: map(0, 0).x - 4, y: map(0, 0).y - phoneWidth / 2, width: 8, height: phoneWidth)
        context.fill(Path(roundedRect: phone, cornerRadius: 3), with: .color(Theme.teal))
        drawLabel("Phone", in: &context, size: size, at: CGPoint(x: phone.midX, y: phone.minY - 8))

        // The distance, below everything else.
        let near = isLying && placement.view == .front ? person.minX : distance
        let y = bottom - 0.25
        drawDimension(in: &context, from: map(0, y), to: map(near, y), label: placement.distanceLabel)
    }

    private func drawStandingFromAbove(in context: inout GraphicsContext, map: Mapping, center: CGPoint) {
        // Shoulders across the body, head in the middle, and a nose mark for the way the person faces.
        let facesPhone = placement.view == .front
        let across = map.length(0.5)
        let deep = map.length(0.2)
        let mid = map(center.x, center.y)
        let shoulders = facesPhone
            ? CGRect(x: mid.x - deep / 2, y: mid.y - across / 2, width: deep, height: across)
            : CGRect(x: mid.x - across / 2, y: mid.y - deep / 2, width: across, height: deep)
        context.fill(Path(roundedRect: shoulders, cornerRadius: min(deep, across) / 2), with: .color(Self.figureColor.opacity(0.6)))
        let head = map.length(0.12)
        context.fill(Path(ellipseIn: CGRect(x: mid.x - head, y: mid.y - head, width: head * 2, height: head * 2)), with: .color(Self.figureColor))
        var nose = Path()
        let tip = map.length(0.2)
        if facesPhone {
            nose.move(to: CGPoint(x: mid.x - tip, y: mid.y))
            nose.addLine(to: CGPoint(x: mid.x - head, y: mid.y - head * 0.5))
            nose.addLine(to: CGPoint(x: mid.x - head, y: mid.y + head * 0.5))
        } else {
            nose.move(to: CGPoint(x: mid.x, y: mid.y - tip))
            nose.addLine(to: CGPoint(x: mid.x - head * 0.5, y: mid.y - head))
            nose.addLine(to: CGPoint(x: mid.x + head * 0.5, y: mid.y - head))
        }
        nose.closeSubpath()
        context.fill(nose, with: .color(Self.figureColor))
    }

    private func drawLyingFromAbove(in context: inout GraphicsContext, map: Mapping, person: CGRect) {
        // A push-up faces the phone head first; a sit-up feet first. Side-on, the head is at the top.
        let headFirst = placement.exercise == .pushup
        let head = map.length(0.12)
        let headCenter: CGPoint
        let torso: CGRect
        switch placement.view {
        case .front:
            let y = person.midY
            let headX = headFirst ? person.minX + 0.12 : person.maxX - 0.12
            headCenter = map(headX, y)
            let start = headFirst ? person.minX + 0.26 : person.minX
            let end = headFirst ? person.maxX : person.maxX - 0.26
            torso = CGRect(origin: map(start, y - 0.16), size: .zero).union(CGRect(origin: map(end, y + 0.16), size: .zero))
        case .side:
            let x = person.midX
            headCenter = map(x, person.minY + 0.12)
            torso = CGRect(origin: map(x - 0.16, person.minY + 0.26), size: .zero).union(CGRect(origin: map(x + 0.16, person.maxY), size: .zero))
        }
        context.fill(Path(roundedRect: torso, cornerRadius: min(torso.width, torso.height) / 2), with: .color(Self.figureColor.opacity(0.6)))
        context.fill(
            Path(ellipseIn: CGRect(x: headCenter.x - head, y: headCenter.y - head, width: head * 2, height: head * 2)),
            with: .color(Self.figureColor)
        )
    }

    // MARK: - Height

    /// The phone on its stand at the left, a stick figure in the exercise's position at the right.
    private func drawHeight(in context: inout GraphicsContext, size: CGSize) {
        let distance = (placement.distanceMeters.lowerBound + placement.distanceMeters.upperBound) / 2
        let height = (placement.heightMeters.lowerBound + placement.heightMeters.upperBound) / 2
        let figure = stickFigure()
        let figureWidth = figure.flatMap { [$0.0.x, $0.1.x] }.max() ?? 0
        let figureHeight = figure.flatMap { [$0.0.y, $0.1.y] }.max() ?? 0
        let top = max(figureHeight + 0.25, height + 0.5)
        let map = Mapping(world: CGRect(x: -0.5, y: -0.1, width: distance + figureWidth + 0.8, height: top + 0.1), size: size, yUp: true)

        var floor = Path()
        floor.move(to: map(-0.5, 0))
        floor.addLine(to: map(distance + figureWidth + 0.3, 0))
        context.stroke(floor, with: .color(.white.opacity(0.35)), lineWidth: 2)

        // Stand, then the phone, turned the way the set needs.
        let phoneSize = placement.orientation == .portrait ? CGSize(width: 13, height: 24) : CGSize(width: 24, height: 13)
        let phoneCenter = CGPoint(x: map(0, height).x, y: map(0, height).y - phoneSize.height / 2)
        if height > 0.25 {
            var stand = Path()
            stand.move(to: CGPoint(x: phoneCenter.x, y: phoneCenter.y + phoneSize.height / 2))
            stand.addLine(to: map(0, 0.12))
            stand.move(to: map(-0.15, 0))
            stand.addLine(to: map(0, 0.12))
            stand.addLine(to: map(0.15, 0))
            context.stroke(stand, with: .color(.white.opacity(0.5)), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        let phone = CGRect(
            x: phoneCenter.x - phoneSize.width / 2,
            y: phoneCenter.y - phoneSize.height / 2,
            width: phoneSize.width,
            height: phoneSize.height
        )

        // Line of sight to the middle of the body.
        let target = figure.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.0.x + $1.1.x, y: $0.y + $1.0.y + $1.1.y) }
        let count = CGFloat(max(figure.count * 2, 1))
        var sight = Path()
        sight.move(to: CGPoint(x: phone.maxX, y: phone.midY))
        sight.addLine(to: map(distance + target.x / count, target.y / count))
        context.stroke(sight, with: .color(Theme.teal.opacity(0.8)), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))

        context.fill(Path(roundedRect: phone, cornerRadius: 3), with: .color(Theme.teal))
        context.fill(
            Path(ellipseIn: CGRect(x: phone.maxX - 6, y: phone.midY - 2, width: 4, height: 4)),
            with: .color(Theme.navy)
        )
        drawLabel(placement.heightLabel, in: &context, size: size, at: CGPoint(x: phone.midX, y: phone.minY - 9))

        var lines = Path()
        for (start, end) in figure {
            lines.move(to: map(distance + start.x, start.y))
            lines.addLine(to: map(distance + end.x, end.y))
        }
        context.stroke(lines, with: .color(Self.figureColor), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
        let head = headCenter()
        let radius = map.length(0.11)
        let center = map(distance + head.x, head.y)
        context.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)), with: .color(Self.figureColor))
    }

    /// Limbs as line segments in meters, x from the near edge of the body and y up from the floor, facing the phone.
    private func stickFigure() -> [(CGPoint, CGPoint)] {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        switch placement.exercise {
        case .squat:
            let neck = p(0.25, 1.45), hip = p(0.25, 0.95), knee = p(0.22, 0.5), ankle = p(0.25, 0.06), toe = p(0.1, 0.02)
            return [(neck, hip), (hip, knee), (knee, ankle), (ankle, toe), (p(0.25, 1.4), p(0.0, 1.32))]
        case .pushup:
            let shoulder = p(0.2, 0.42), hip = p(0.95, 0.33), ankle = p(1.6, 0.08)
            return [(shoulder, hip), (hip, ankle), (shoulder, p(0.2, 0.02))]
        case .situp:
            let ankle = p(0.05, 0.06), knee = p(0.4, 0.45), hip = p(0.8, 0.1), shoulder = p(0.5, 0.5)
            return [(ankle, knee), (knee, hip), (hip, shoulder), (shoulder, p(0.42, 0.6))]
        }
    }

    private func headCenter() -> CGPoint {
        switch placement.exercise {
        case .squat: CGPoint(x: 0.25, y: 1.6)
        case .pushup: CGPoint(x: 0.03, y: 0.47)
        case .situp: CGPoint(x: 0.4, y: 0.66)
        }
    }

    // MARK: - Shared

    /// A teal caption centered on `point`, moved in from the edges so it's never cut off.
    private func drawLabel(_ text: String, in context: inout GraphicsContext, size: CGSize, at point: CGPoint) {
        let resolved = context.resolve(Text(text).font(.caption2.weight(.semibold)).foregroundStyle(Theme.teal))
        let half = resolved.measure(in: size).width / 2
        let x = min(max(point.x, half + 2), size.width - half - 2)
        context.draw(resolved, at: CGPoint(x: x, y: point.y))
    }

    private func drawDimension(in context: inout GraphicsContext, from start: CGPoint, to end: CGPoint, label: String) {
        var line = Path()
        line.move(to: start)
        line.addLine(to: end)
        for (point, direction) in [(start, 1.0), (end, -1.0)] {
            line.move(to: CGPoint(x: point.x + 6 * direction, y: point.y - 4))
            line.addLine(to: point)
            line.addLine(to: CGPoint(x: point.x + 6 * direction, y: point.y + 4))
        }
        context.stroke(line, with: .color(.white.opacity(0.7)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        context.draw(
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(.white),
            at: CGPoint(x: (start.x + end.x) / 2, y: start.y - 9)
        )
    }
}

#Preview("Squat, front") {
    SetupGuideView(placement: .recommended(for: .squat, view: .front))
        .preferredColorScheme(.dark)
}

#Preview("Push-up, side") {
    SetupGuideView(placement: .recommended(for: .pushup, view: .side))
        .preferredColorScheme(.dark)
}
