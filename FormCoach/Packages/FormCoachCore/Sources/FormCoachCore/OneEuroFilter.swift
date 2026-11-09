import Foundation

/// One Euro low-pass filter (Casiez et al., CHI 2012): smooths jitter at rest and lags little during fast motion.
public struct OneEuroFilter: Sendable {
    public struct Parameters: Codable, Equatable, Sendable {
        public var minCutoff: Double
        public var beta: Double
        public var derivativeCutoff: Double

        public init(minCutoff: Double = 1.5, beta: Double = 5, derivativeCutoff: Double = 1) {
            self.minCutoff = minCutoff
            self.beta = beta
            self.derivativeCutoff = derivativeCutoff
        }
    }

    private let parameters: Parameters
    private var previousValue: Double?
    private var previousDerivative = 0.0
    private var previousTime = 0.0

    public init(parameters: Parameters = Parameters()) {
        self.parameters = parameters
    }

    public mutating func filter(_ value: Double, at time: Double) -> Double {
        guard let last = previousValue, time > previousTime else {
            previousValue = previousValue ?? value
            previousTime = max(previousTime, time)
            return previousValue ?? value
        }
        let dt = time - previousTime
        let rawDerivative = (value - last) / dt
        let derivativeAlpha = Self.alpha(cutoff: parameters.derivativeCutoff, dt: dt)
        let derivative = derivativeAlpha * rawDerivative + (1 - derivativeAlpha) * previousDerivative
        let cutoff = parameters.minCutoff + parameters.beta * abs(derivative)
        let alpha = Self.alpha(cutoff: cutoff, dt: dt)
        let filtered = alpha * value + (1 - alpha) * last

        previousValue = filtered
        previousDerivative = derivative
        previousTime = time
        return filtered
    }

    private static func alpha(cutoff: Double, dt: Double) -> Double {
        let tau = 1 / (2 * .pi * cutoff)
        return 1 / (1 + tau / dt)
    }
}

/// Applies a separate One Euro filter to every coordinate of a pose; resets after a tracking gap.
public struct PoseSmoother: Sendable {
    /// After this long without a pose, old state would drag the skeleton from a stale position.
    private static let maxGapSeconds = 0.5

    public let parameters: OneEuroFilter.Parameters
    private var imageFilters: [OneEuroFilter] = []
    private var worldFilters: [OneEuroFilter] = []
    private var lastTime: Double?

    public init(parameters: OneEuroFilter.Parameters = OneEuroFilter.Parameters()) {
        self.parameters = parameters
    }

    public mutating func reset() {
        imageFilters = []
        worldFilters = []
        lastTime = nil
    }

    public mutating func smooth(_ frame: PoseFrame, at time: Double) -> PoseFrame {
        if let lastTime, time - lastTime > Self.maxGapSeconds {
            reset()
        }
        lastTime = time
        if imageFilters.count != frame.landmarks.count * 3 {
            imageFilters = Array(repeating: OneEuroFilter(parameters: parameters), count: frame.landmarks.count * 3)
        }
        if worldFilters.count != frame.world.count * 3 {
            worldFilters = Array(repeating: OneEuroFilter(parameters: parameters), count: frame.world.count * 3)
        }
        return PoseFrame(
            landmarks: Self.apply(&imageFilters, to: frame.landmarks, at: time),
            world: Self.apply(&worldFilters, to: frame.world, at: time)
        )
    }

    private static func apply(
        _ filters: inout [OneEuroFilter],
        to landmarks: [PoseLandmark],
        at time: Double
    ) -> [PoseLandmark] {
        landmarks.enumerated().map { index, landmark in
            var result = landmark
            result.x = Float(filters[index * 3].filter(Double(landmark.x), at: time))
            result.y = Float(filters[index * 3 + 1].filter(Double(landmark.y), at: time))
            result.z = Float(filters[index * 3 + 2].filter(Double(landmark.z), at: time))
            return result
        }
    }
}
