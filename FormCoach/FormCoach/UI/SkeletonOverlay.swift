import AVFoundation
import FormCoachCore
import SwiftUI

struct SkeletonOverlay: View {
    private static let minVisibility: Float = 0.5

    let pose: PoseFrame?
    let rotationAngle: Double
    let layer: AVCaptureVideoPreviewLayer
    /// Well-tracked bones. The coach view draws them in the app's teal.
    var color: Color = .green
    /// Replaces `color` on well-tracked bones, to flag a rep with an error.
    var highlight: Color?

    var body: some View {
        Canvas { context, _ in
            guard let pose else { return }
            for (start, end) in Skeleton.bones {
                let a = pose.landmarks[start.rawValue]
                let b = pose.landmarks[end.rawValue]
                var path = Path()
                path.move(to: point(for: a))
                path.addLine(to: point(for: b))
                let isReliable = min(a.visibility, b.visibility) >= Self.minVisibility
                context.stroke(path, with: .color(isReliable ? highlight ?? color : .yellow.opacity(0.4)), lineWidth: 3)
            }
            for joint in Joint.allCases where joint != .nose {
                let landmark = pose.landmarks[joint.rawValue]
                let center = point(for: landmark)
                let dot = CGRect(x: center.x - 4, y: center.y - 4, width: 8, height: 8)
                context.fill(Path(ellipseIn: dot), with: .color(landmark.visibility >= Self.minVisibility ? .white : .yellow.opacity(0.4)))
            }
        }
    }

    /// Goes through the preview layer so its aspect fit, rotation, and selfie mirroring are all applied.
    private func point(for landmark: PoseLandmark) -> CGPoint {
        let device = CaptureGeometry.devicePoint(
            uprightX: CGFloat(landmark.x),
            y: CGFloat(landmark.y),
            rotationAngle: rotationAngle
        )
        return layer.layerPointConverted(fromCaptureDevicePoint: device)
    }
}
