import Foundation

public enum RepPhase: String, Codable, Sendable {
    case rest
    case descending
    case bottom
    case ascending
}

public struct RepRecord: Codable, Equatable, Sendable {
    public var index: Int
    public var startPtsMs: Int64
    public var bottomPtsMs: Int64
    public var endPtsMs: Int64
    public var source: String

    public init(index: Int, startPtsMs: Int64, bottomPtsMs: Int64, endPtsMs: Int64, source: String = "live") {
        self.index = index
        self.startPtsMs = startPtsMs
        self.bottomPtsMs = bottomPtsMs
        self.endPtsMs = endPtsMs
        self.source = source
    }
}

/// State machine thresholds, in units of rep progress where 0 is the start position and 1 is a full rep.
public struct RepThresholds: Codable, Equatable, Sendable {
    public var leaveRest = 0.25
    /// Well below 1 so that shallow reps still count and can be labeled as errors later.
    public var reachBottom = 0.45
    public var bottomRelease = 0.10
    public var returnToRest = 0.18
    public var minRepSeconds = 0.5
    public var maxRepSeconds = 15.0
    public var maxGapSeconds = 1.0
    /// How fast the remembered start position may drift, in spans per second, to follow a user shifting stance.
    public var restDriftPerSecond = 0.05

    public init() {}
}

public struct SegmenterUpdate: Equatable, Sendable {
    public var phase: RepPhase
    /// Nil when the pose was too uncertain to measure.
    public var signal: Double?
    public var progress: Double
    public var completedRep: RepRecord?
    public var repCount: Int
}

/// Detects rep start, bottom, and end from one scalar signal.
public struct RepSegmenter: Sendable {
    public let config: RepSignalConfig
    public let thresholds: RepThresholds

    public private(set) var phase = RepPhase.rest
    public private(set) var repCount = 0

    private var restValue: Double?
    private var lastSampleMs: Int64?
    private var lastRestMs: Int64 = 0
    private var startMs: Int64 = 0
    private var peakMs: Int64 = 0
    private var peakProgress = 0.0
    private var lastProgress = 0.0
    /// The point closest to the start position since the bottom, in case the next rep begins from there.
    private var troughProgress = 0.0
    private var troughMs: Int64 = 0
    private var troughSignal = 0.0

    public init(config: RepSignalConfig, thresholds: RepThresholds = RepThresholds()) {
        self.config = config
        self.thresholds = thresholds
    }

    public mutating func reset() {
        phase = .rest
        repCount = 0
        restValue = nil
        lastSampleMs = nil
        peakProgress = 0
        lastProgress = 0
    }

    /// Feeds one sample in timestamp order; pass nil when the pose can't be measured at that time.
    public mutating func process(signal: Double?, ptsMs: Int64) -> SegmenterUpdate {
        guard let signal else {
            if let lastSampleMs, Double(ptsMs - lastSampleMs) / 1000 > thresholds.maxGapSeconds {
                abandonRep()
            }
            return SegmenterUpdate(phase: phase, signal: nil, progress: lastProgress, completedRep: nil, repCount: repCount)
        }

        if let lastSampleMs, Double(ptsMs - lastSampleMs) / 1000 > thresholds.maxGapSeconds {
            abandonRep()
        }
        let dt = lastSampleMs.map { Double(ptsMs - $0) / 1000 } ?? 0
        lastSampleMs = ptsMs

        updateRestValue(with: signal, dt: dt)
        let completed = advance(progress: progress(for: signal), signal: signal, ptsMs: ptsMs)
        // Read again, because finishing a rep can move the start position.
        lastProgress = progress(for: signal)
        return SegmenterUpdate(phase: phase, signal: signal, progress: lastProgress, completedRep: completed, repCount: repCount)
    }

    private mutating func abandonRep() {
        phase = .rest
        restValue = nil
        peakProgress = 0
    }

    private func signed(_ value: Double) -> Double {
        config.direction == .decreasing ? value : -value
    }

    private func progress(for signal: Double) -> Double {
        guard let restValue else { return 0 }
        return max(0, signed(restValue) - signed(signal)) / config.span
    }

    /// The start position is learned, not fixed, because it varies by person and camera placement.
    private mutating func updateRestValue(with signal: Double, dt: Double) {
        guard let rest = restValue else {
            restValue = signal
            return
        }
        guard phase == .rest else { return }
        if signed(signal) > signed(rest) {
            restValue = signal
        } else {
            let maxStep = thresholds.restDriftPerSecond * config.span * dt
            let difference = signal - rest
            restValue = rest + max(-maxStep, min(maxStep, difference))
        }
    }

    private mutating func advance(progress: Double, signal: Double, ptsMs: Int64) -> RepRecord? {
        // No rep lasts this long, so the start position was learned wrong, for example from a spike in the
        // signal as the person turned. Learn it again; otherwise every later rep would be missed.
        if phase != .rest, Double(ptsMs - startMs) / 1000 > thresholds.maxRepSeconds {
            abandonRep()
            return nil
        }
        switch phase {
        case .rest:
            if progress < thresholds.returnToRest / 2 {
                lastRestMs = ptsMs
            }
            if progress > thresholds.leaveRest {
                phase = .descending
                startMs = lastRestMs
                peakProgress = progress
                peakMs = ptsMs
            }
        case .descending:
            trackPeak(progress, ptsMs)
            if progress >= thresholds.reachBottom {
                phase = .bottom
            } else if progress < thresholds.returnToRest {
                phase = .rest
                peakProgress = 0
            }
        case .bottom:
            trackPeak(progress, ptsMs)
            if progress < peakProgress - thresholds.bottomRelease {
                phase = .ascending
                trackTrough(progress, signal, ptsMs)
            }
        case .ascending:
            if progress > peakProgress {
                phase = .bottom
                trackPeak(progress, ptsMs)
            } else if progress < thresholds.returnToRest {
                return finishRep(endMs: ptsMs)
            } else if progress < troughProgress {
                trackTrough(progress, signal, ptsMs)
            } else if peakProgress - troughProgress >= thresholds.reachBottom,
                      progress - troughProgress > thresholds.leaveRest {
                return finishRepAtTrough(signal: signal, ptsMs: ptsMs)
            }
        }
        return nil
    }

    private mutating func trackTrough(_ progress: Double, _ signal: Double, _ ptsMs: Int64) {
        troughProgress = progress
        troughMs = ptsMs
        troughSignal = signal
    }

    /// The person came most of the way up and went down again without reaching the start position, as in
    /// reps with no lockout. The rep ends where they turned around, which becomes the next rep's start position.
    private mutating func finishRepAtTrough(signal: Double, ptsMs: Int64) -> RepRecord? {
        let rep = finishRep(endMs: troughMs)
        restValue = troughSignal
        phase = .descending
        startMs = troughMs
        peakProgress = progress(for: signal)
        peakMs = ptsMs
        return rep
    }

    private mutating func trackPeak(_ progress: Double, _ ptsMs: Int64) {
        if progress > peakProgress {
            peakProgress = progress
            peakMs = ptsMs
        }
    }

    private mutating func finishRep(endMs: Int64) -> RepRecord? {
        phase = .rest
        peakProgress = 0
        lastRestMs = endMs
        let duration = Double(endMs - startMs) / 1000
        guard duration >= thresholds.minRepSeconds, duration <= thresholds.maxRepSeconds else { return nil }
        let rep = RepRecord(index: repCount, startPtsMs: startMs, bottomPtsMs: peakMs, endPtsMs: endMs)
        repCount += 1
        return rep
    }
}
