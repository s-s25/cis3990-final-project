import Foundation

/// One rep's features for the trained form classifiers, computed the way `analysis/dataset.py` computes them for
/// training.
///
/// This must match `dataset.py` exactly: a model only works on the features it was trained on, and small drift
/// here would quietly make its answers wrong. `RepFeatureTests` checks it against Python's numbers for a
/// simulated set, written by `analysis/feature_fixture.py`. Change both sides together, and bump `version`.
///
/// Features are computed from raw landmarks, as saved in set files, not from the smoothed ones the rules read.
public struct RepFeatures: Equatable, Sendable {
    /// Matches `FEATURE_VERSION` in `dataset.py`.
    public static let version = 1
    /// Every rep is resampled to this many frames, evenly spaced in time from the rep's start to its end.
    public static let framesPerRep = 32
    /// The last input of both models: 1 for a front view, 0 for a side view.
    public static let viewFlagName = "view_front"

    /// `framesPerRep` rows of `frameNames.count` values.
    public var sequence: [[Float]]
    /// `summaryNames.count` values: for each scalar feature, its min, max, and mean over the rep, and its value at
    /// the frame nearest the bottom.
    public var summary: [Float]
    /// The share of the rep's frames that had a pose.
    public var trackedFraction: Double

    // MARK: - Names

    private static let nose = 0, leftEar = 7, rightEar = 8
    private static let leftShoulder = 11, rightShoulder = 12, leftElbow = 13, rightElbow = 14, leftWrist = 15, rightWrist = 16
    private static let leftHip = 23, rightHip = 24, leftKnee = 25, rightKnee = 26, leftAnkle = 27, rightAnkle = 28
    private static let leftHeel = 29, rightHeel = 30, leftToe = 31, rightToe = 32

    /// `KEY_JOINTS` in `dataset.py`.
    static let keyJoints = [
        nose, leftShoulder, rightShoulder, leftElbow, rightElbow, leftWrist, rightWrist,
        leftHip, rightHip, leftKnee, rightKnee, leftAnkle, rightAnkle,
    ]

    /// Joint angles as (end, vertex, end), measured once in the image and once in 3D.
    private static let angles: [(name: String, a: Int, vertex: Int, b: Int)] = [
        ("knee_l", leftHip, leftKnee, leftAnkle), ("knee_r", rightHip, rightKnee, rightAnkle),
        ("hip_l", leftShoulder, leftHip, leftKnee), ("hip_r", rightShoulder, rightHip, rightKnee),
        ("elbow_l", leftShoulder, leftElbow, leftWrist), ("elbow_r", rightShoulder, rightElbow, rightWrist),
        ("shoulder_l", leftHip, leftShoulder, leftElbow), ("shoulder_r", rightHip, rightShoulder, rightElbow),
        ("ankle_l", leftKnee, leftAnkle, leftToe), ("ankle_r", rightKnee, rightAnkle, rightToe),
    ]

    /// `SCALAR_FEATURES` in `dataset.py`.
    public static let scalarNames: [String] =
        angles.map { "\($0.name)_2d" } + angles.map { "\($0.name)_3d" } + [
            "torso_lean_2d", "torso_lean_3d", "body_line_offset", "knee_ankle_ratio_2d", "knee_ankle_ratio_3d",
            "heel_lift_l", "heel_lift_r", "feet_height", "wrist_ear_distance", "neck_flexion", "visibility",
        ]

    /// `COORDINATE_FEATURES` in `dataset.py`.
    public static let coordinateNames: [String] =
        keyJoints.flatMap { joint in ["x", "y"].map { "img_\(joint)_\($0)" } }
        + keyJoints.flatMap { joint in ["x", "y", "z"].map { "world_\(joint)_\($0)" } }

    /// `FRAME_FEATURES` in `dataset.py`: the values for one frame.
    public static let frameNames = scalarNames + coordinateNames

    /// `SUMMARY_FEATURES` in `dataset.py`.
    public static let summaryNames: [String] = scalarNames.flatMap { name in
        ["min", "max", "mean", "bottom"].map { "\(name)_\($0)" }
    }

    /// The sequence model's (CNN's) inputs, in order. Matches `frameFeatures` in the exported model's metadata.
    public static let sequenceInputNames = frameNames + [viewFlagName]
    /// The summary model's (MLP's) inputs, in order. Matches `summaryFeatures` in the exported model's metadata.
    public static let summaryInputNames = summaryNames + [viewFlagName]

    // MARK: - Model inputs

    /// The CNN's input: features by frames, flattened with frames varying fastest, so shape
    /// `[1, sequenceInputNames.count, framesPerRep]`. The view flag fills the last feature's row.
    public func sequenceInput(view: CameraView) -> [Float] {
        let flag: Float = view == .front ? 1 : 0
        var input = [Float]()
        input.reserveCapacity(Self.sequenceInputNames.count * Self.framesPerRep)
        for feature in 0..<Self.frameNames.count {
            for frame in sequence {
                input.append(frame[feature])
            }
        }
        input.append(contentsOf: repeatElement(flag, count: sequence.count))
        return input
    }

    /// The MLP's input, shape `[1, summaryInputNames.count]`.
    public func summaryInput(view: CameraView) -> [Float] {
        summary + [view == .front ? 1 : 0]
    }

    // MARK: - Reps

    /// `rep_examples` in `dataset.py` for one rep. Nil when none of the rep's frames has a pose.
    ///
    /// - Parameters:
    ///   - frames: raw poses in timestamp order, including frames with no pose, on the rep's clock. Frames outside
    ///     the rep are ignored.
    ///   - width: the camera frame's width in pixels, as saved in `SetRecord.Capture`.
    ///   - height: its height in pixels.
    public init?(rep: RepRecord, frames: [SetRecord.Frame], width: Int, height: Int) {
        let inside = frames.filter { $0.ptsMs >= rep.startPtsMs && $0.ptsMs <= rep.endPtsMs }
        let posed = inside.count { Self.hasPose($0) }
        guard posed > 0 else { return nil }

        let times = inside.map { Double($0.ptsMs) }
        var span = inside.map { frame -> [Float] in
            guard Self.hasPose(frame), let landmarks = frame.landmarks, let world = frame.world else {
                return [Float](repeating: .nan, count: Self.frameNames.count)
            }
            return Self.frameFeatures(landmarks: landmarks, world: world, width: Double(width), height: Double(height))
        }
        Self.fillGaps(&span)

        // `np.linspace(start, end, FRAMES_PER_REP)`, which sets the last target to exactly `end`.
        let start = Double(rep.startPtsMs)
        let end = Double(rep.endPtsMs)
        let step = (end - start) / Double(Self.framesPerRep - 1)
        let targets = (0..<Self.framesPerRep).map { $0 == Self.framesPerRep - 1 ? end : Double($0) * step + start }
        let columns = (0..<Self.frameNames.count).map { column in span.map { Double($0[column]) } }
        sequence = targets.map { target in
            columns.map { Float(Self.interpolate(target, times, $0)) }
        }

        // The frame nearest the bottom; the first one on a tie, like `np.argmin`.
        let bottomTime = Double(rep.bottomPtsMs)
        var bottom = 0
        for index in times.indices where abs(times[index] - bottomTime) < abs(times[bottom] - bottomTime) {
            bottom = index
        }
        var summary = [Float]()
        summary.reserveCapacity(Self.summaryNames.count)
        for column in 0..<Self.scalarNames.count {
            let values = span.map { $0[column] }
            // NumPy sums float32 columns in float32, one row at a time, then divides; this does the same.
            let mean = values.reduce(Float(0), +) / Float(values.count)
            summary += [values.min() ?? 0, values.max() ?? 0, mean, values[bottom]]
        }
        self.summary = summary
        trackedFraction = Double(posed) / Double(inside.count)
    }

    /// For tests: features already computed.
    init(sequence: [[Float]], summary: [Float], trackedFraction: Double) {
        self.sequence = sequence
        self.summary = summary
        self.trackedFraction = trackedFraction
    }

    private static func hasPose(_ frame: SetRecord.Frame) -> Bool {
        (frame.landmarks?.count ?? 0) >= PoseFrame.landmarkCount && (frame.world?.count ?? 0) >= PoseFrame.landmarkCount
    }

    // MARK: - Frames

    /// `frame_features` in `dataset.py`. Image landmarks are scaled to pixels first, so angles in a non-square frame
    /// aren't distorted. Undefined values, such as the angle at a joint that sits on its neighbor, are NaN.
    public static func frameFeatures(landmarks: [PoseLandmark], world: [PoseLandmark], width: Double, height: Double) -> [Float] {
        let p = landmarks.map { Point3(x: Double($0.x) * width, y: Double($0.y) * height) }
        let w = world.map { Point3(x: Double($0.x), y: Double($0.y), z: Double($0.z)) }
        let shouldersP = Point3.midpoint(p[leftShoulder], p[rightShoulder])
        let hipsP = Point3.midpoint(p[leftHip], p[rightHip])
        let anklesP = Point3.midpoint(p[leftAnkle], p[rightAnkle])
        let shouldersW = Point3.midpoint(w[leftShoulder], w[rightShoulder])
        let hipsW = Point3.midpoint(w[leftHip], w[rightHip])
        let torsoP = max((shouldersP - hipsP).length, 1e-6)
        let torsoW = max((shouldersW - hipsW).length, 1e-6)

        var values = [Double]()
        values.reserveCapacity(frameNames.count)
        values += angles.map { angle(p[$0.a], p[$0.vertex], p[$0.b]) }
        values += angles.map { angle(w[$0.a], w[$0.vertex], w[$0.b]) }
        // Image y and world y both point down, so up is negative y.
        let origin = Point3(x: 0, y: 0)
        values.append(angle(shouldersP - hipsP, origin, Point3(x: 0, y: -1)))
        values.append(angle(shouldersW - hipsW, origin, Point3(x: 0, y: -1, z: 0)))

        // How far the hips sit off the shoulder-to-ankle line, as a share of its length; positive is lower in the image.
        let line = anklesP - shouldersP
        let length = max(line.length, 1e-6)
        let along = (hipsP - shouldersP).dot(line) / (length * length)
        values.append((hipsP.y - (shouldersP.y + along * line.y)) / length)

        values.append((p[leftKnee] - p[rightKnee]).length / max((p[leftAnkle] - p[rightAnkle]).length, 1e-6))
        values.append((w[leftKnee] - w[rightKnee]).length / max((w[leftAnkle] - w[rightAnkle]).length, 1e-6))

        for (heel, toe, knee, ankle) in [(leftHeel, leftToe, leftKnee, leftAnkle), (rightHeel, rightToe, rightKnee, rightAnkle)] {
            let shin = max((p[knee] - p[ankle]).length, 1e-6)
            values.append((p[toe].y - p[heel].y) / shin)
        }
        values.append((hipsP.y - anklesP.y) / torsoP)

        let shoulderWidth = max((w[leftShoulder] - w[rightShoulder]).length, 1e-6)
        let wristToEar = [leftWrist, rightWrist].flatMap { wrist in
            [leftEar, rightEar].map { ear in (w[wrist] - w[ear]).length }
        }
        values.append((wristToEar.min() ?? .nan) / shoulderWidth)
        values.append(angle(w[nose], shouldersW, hipsW))
        values.append(keyJoints.reduce(0) { $0 + Double(landmarks[$1].visibility) } / Double(keyJoints.count))

        for joint in keyJoints {
            let point = p[joint] - hipsP
            values += [point.x / torsoP, point.y / torsoP]
        }
        for joint in keyJoints {
            let point = w[joint] - hipsW
            values += [point.x / torsoW, point.y / torsoW, point.z / torsoW]
        }
        return values.map { Float($0) }
    }

    /// `angle` in `dataset.py`: the angle at `vertex` in degrees, or NaN when a side has (nearly) zero length.
    private static func angle(_ a: Point3, _ vertex: Point3, _ b: Point3) -> Double {
        let u = a - vertex
        let v = b - vertex
        let norm = u.length * v.length
        guard norm >= 1e-9 else { return .nan }
        return acos(max(-1, min(1, u.dot(v) / norm))) * (180 / .pi)
    }

    // MARK: - Gaps and resampling

    /// `fill_gaps` in `dataset.py`: per feature, replaces NaN with a straight line between the nearest known frames,
    /// by frame number, holding the first and last known values at the ends. A feature never known in the rep is 0.
    static func fillGaps(_ rows: inout [[Float]]) {
        guard let width = rows.first?.count else { return }
        let steps = rows.indices.map(Double.init)
        for column in 0..<width {
            let known = rows.indices.filter { rows[$0][column].isFinite }
            guard known.count < rows.count else { continue }
            guard !known.isEmpty else {
                for row in rows.indices { rows[row][column] = 0 }
                continue
            }
            let knownSteps = known.map { steps[$0] }
            let knownValues = known.map { Double(rows[$0][column]) }
            for row in rows.indices where !rows[row][column].isFinite {
                rows[row][column] = Float(interpolate(steps[row], knownSteps, knownValues))
            }
        }
    }

    /// `numpy.interp` for one point: linear between the surrounding `xs`, holding the end values outside them.
    /// `xs` must be increasing and not empty.
    static func interpolate(_ x: Double, _ xs: [Double], _ ys: [Double]) -> Double {
        guard let first = xs.first, let last = xs.last else { return .nan }
        if x <= first { return ys[0] }
        if x >= last { return ys[ys.count - 1] }
        // The last index with xs[j] <= x, so xs[j] <= x < xs[j + 1].
        var low = 0
        var high = xs.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if xs[middle] <= x { low = middle } else { high = middle }
        }
        if xs[low] == x { return ys[low] }
        let slope = (ys[low + 1] - ys[low]) / (xs[low + 1] - xs[low])
        return slope * (x - xs[low]) + ys[low]
    }
}
