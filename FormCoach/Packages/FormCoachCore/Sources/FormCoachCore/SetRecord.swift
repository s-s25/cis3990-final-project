import Foundation

/// The on-disk format for one recorded set, read by the Python analysis tools.
public struct SetRecord: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 2

    public struct Capture: Codable, Equatable, Sendable {
        public var camera: String
        public var orientation: String
        public var rotationAngle: Double
        public var width: Int
        public var height: Int
        public var fps: Int

        public init(camera: String, orientation: String, rotationAngle: Double, width: Int, height: Int, fps: Int) {
            self.camera = camera
            self.orientation = orientation
            self.rotationAngle = rotationAngle
            self.width = width
            self.height = height
            self.fps = fps
        }
    }

    public struct Pose: Codable, Equatable, Sendable {
        public var model: String
        public var delegate: String
        public var mediapipeVersion: String

        public init(model: String, delegate: String, mediapipeVersion: String) {
            self.model = model
            self.delegate = delegate
            self.mediapipeVersion = mediapipeVersion
        }
    }

    public struct Device: Codable, Equatable, Sendable {
        public var model: String
        public var os: String

        public init(model: String, os: String) {
            self.model = model
            self.os = os
        }
    }

    public struct Frame: Codable, Equatable, Sendable {
        public var ptsMs: Int64
        public var landmarks: [PoseLandmark]?
        public var world: [PoseLandmark]?

        public init(ptsMs: Int64, landmarks: [PoseLandmark]?, world: [PoseLandmark]?) {
            self.ptsMs = ptsMs
            self.landmarks = landmarks
            self.world = world
        }

        enum CodingKeys: String, CodingKey {
            case ptsMs, landmarks, world
        }

        /// Writes no-pose frames as explicit nulls so pandas sees a consistent shape.
        public func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(ptsMs, forKey: .ptsMs)
            try container.encode(landmarks, forKey: .landmarks)
            try container.encode(world, forKey: .world)
        }
    }

    public struct SegmenterConfig: Codable, Equatable, Sendable {
        public var signal: RepSignalConfig
        public var thresholds: RepThresholds
        public var smoothing: OneEuroFilter.Parameters

        public init(signal: RepSignalConfig, thresholds: RepThresholds, smoothing: OneEuroFilter.Parameters) {
            self.signal = signal
            self.thresholds = thresholds
            self.smoothing = smoothing
        }
    }

    public struct RuntimeSummary: Codable, Equatable, Sendable {
        public var framesCaptured: Int
        public var framesWithPose: Int
        public var videoFramesDropped: Int
        public var meanInferenceMs: Double
        public var thermalPeak: String
        /// Battery level at the start and end of the set, for measuring drain over a long session.
        /// Missing when the level couldn't be read, as on the simulator.
        public var battery: Battery?
        /// Each change of thermal state during the set, starting with the state at the first frame.
        public var thermalTimeline: [ThermalChange]?
        /// The app's physical memory footprint, sampled about once a second, in megabytes. Missing in sets
        /// recorded before December 11, 2026.
        public var memoryPeakMB: Double?
        public var memoryMeanMB: Double?

        public init(
            framesCaptured: Int,
            framesWithPose: Int,
            videoFramesDropped: Int,
            meanInferenceMs: Double,
            thermalPeak: String,
            battery: Battery? = nil,
            thermalTimeline: [ThermalChange]? = nil,
            memoryPeakMB: Double? = nil,
            memoryMeanMB: Double? = nil
        ) {
            self.framesCaptured = framesCaptured
            self.framesWithPose = framesWithPose
            self.videoFramesDropped = videoFramesDropped
            self.meanInferenceMs = meanInferenceMs
            self.thermalPeak = thermalPeak
            self.battery = battery
            self.thermalTimeline = thermalTimeline
            self.memoryPeakMB = memoryPeakMB
            self.memoryMeanMB = memoryMeanMB
        }
    }

    public struct BatteryReading: Codable, Equatable, Sendable {
        /// From 0 to 1. iOS reports it in steps of 0.05 (5%).
        public var level: Double
        /// True when plugged in, which makes a drain measurement meaningless.
        public var charging: Bool

        public init(level: Double, charging: Bool) {
            self.level = level
            self.charging = charging
        }
    }

    public struct Battery: Codable, Equatable, Sendable {
        public var start: BatteryReading
        public var end: BatteryReading

        public init(start: BatteryReading, end: BatteryReading) {
            self.start = start
            self.end = end
        }
    }

    public struct ThermalChange: Codable, Equatable, Sendable {
        public var ptsMs: Int64
        public var state: String

        public init(ptsMs: Int64, state: String) {
            self.ptsMs = ptsMs
            self.state = state
        }
    }

    public var schemaVersion: Int
    public var setId: String
    public var participantId: String
    public var exercise: Exercise
    public var view: CameraView
    public var intent: SetIntent
    public var intendedErrors: [FormError]
    public var capture: Capture
    public var pose: Pose
    public var device: Device
    public var appBuild: String
    public var startedAt: Date
    public var hasVideo: Bool
    /// Whether the participant heard and saw cues during the set, which changes how they move.
    public var feedbackEnabled: Bool
    public var frames: [Frame]
    public var reps: [RepRecord]
    /// The rule baseline's verdicts, one per rep, matched by `repIndex`.
    public var assessments: [RepAssessment]
    /// The trained classifier's results, one per rep, matched by `repIndex`. Missing when no model ran: in sets
    /// recorded before December 12, 2026, for sit-ups, which have no model, and when the model failed to load.
    public var modelAssessments: [ModelAssessment]?
    /// Which result drove the cues during the set, when `feedbackEnabled`. Missing in sets recorded before
    /// December 12, 2026, which always used the rules.
    public var feedbackSource: FeedbackSource?
    public var segmenterConfig: SegmenterConfig
    public var ruleConfig: FormRuleThresholds
    public var runtimeSummary: RuntimeSummary

    public init(
        setId: String,
        participantId: String,
        exercise: Exercise,
        view: CameraView,
        intent: SetIntent,
        intendedErrors: [FormError],
        capture: Capture,
        pose: Pose,
        device: Device,
        appBuild: String,
        startedAt: Date,
        hasVideo: Bool,
        feedbackEnabled: Bool,
        frames: [Frame],
        reps: [RepRecord],
        assessments: [RepAssessment],
        segmenterConfig: SegmenterConfig,
        ruleConfig: FormRuleThresholds,
        runtimeSummary: RuntimeSummary,
        modelAssessments: [ModelAssessment]? = nil,
        feedbackSource: FeedbackSource? = nil
    ) {
        self.schemaVersion = Self.currentSchemaVersion
        self.setId = setId
        self.participantId = participantId
        self.exercise = exercise
        self.view = view
        self.intent = intent
        self.intendedErrors = intendedErrors
        self.capture = capture
        self.pose = pose
        self.device = device
        self.appBuild = appBuild
        self.startedAt = startedAt
        self.hasVideo = hasVideo
        self.feedbackEnabled = feedbackEnabled
        self.frames = frames
        self.reps = reps
        self.assessments = assessments
        self.segmenterConfig = segmenterConfig
        self.ruleConfig = ruleConfig
        self.runtimeSummary = runtimeSummary
        self.modelAssessments = modelAssessments
        self.feedbackSource = feedbackSource
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    public static func decode(from data: Data) throws -> SetRecord {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(SetRecord.self, from: data)
    }
}

/// The fields the recordings list needs, without materializing every frame.
public struct SetSummary: Codable, Equatable, Sendable {
    public struct Rep: Codable, Equatable, Sendable {}

    public var setId: String
    public var participantId: String
    public var exercise: Exercise
    public var view: CameraView
    public var intent: SetIntent
    public var startedAt: Date
    public var hasVideo: Bool
    public var reps: [Rep]

    public static func decode(from data: Data) throws -> SetSummary {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(SetSummary.self, from: data)
    }
}
