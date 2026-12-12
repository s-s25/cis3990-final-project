import Foundation

/// The end-of-set summary: what each rep was flagged for, the most common issue, and a tip for it.
///
/// Built from the set's record, so it matches what was saved. The headline counts use the source that drove the cues
/// during the set, so the summary agrees with what the person heard. Each rep still lists both sources.
public struct SetRecap: Identifiable, Equatable, Sendable {
    public struct Rep: Identifiable, Equatable, Sendable {
        /// The rep's index in the set, from 0.
        public var index: Int
        public var seconds: Double
        /// What the rules found, in priority order. Nil when they couldn't judge any error on this rep.
        public var rules: [FormError]?
        /// What the model found, in priority order. Nil when the model didn't run on this rep.
        public var model: [FormError]?
        /// The source the headline counts use for this rep: the model only when it drove the cues and ran on this rep.
        public var source: FeedbackSource

        public init(index: Int, seconds: Double, rules: [FormError]?, model: [FormError]?, source: FeedbackSource) {
            self.index = index
            self.seconds = seconds
            self.rules = rules
            self.model = model
            self.source = source
        }

        public var id: Int { index }
        public var number: Int { index + 1 }

        /// The errors the headline counts, or nil when the rep couldn't be checked.
        public var errors: [FormError]? { source == .model ? model : rules }
    }

    public struct Issue: Equatable, Sendable {
        public var error: FormError
        /// How many reps it was found on.
        public var reps: Int

        public init(error: FormError, reps: Int) {
            self.error = error
            self.reps = reps
        }

        public var tip: String { error.tip }
    }

    public var id: String
    public var exercise: Exercise
    public var view: CameraView
    /// The source that drove the cues during the set.
    public var source: FeedbackSource
    public var seconds: Double
    public var reps: [Rep]

    public init(id: String, exercise: Exercise, view: CameraView, source: FeedbackSource, seconds: Double, reps: [Rep]) {
        self.id = id
        self.exercise = exercise
        self.view = view
        self.source = source
        self.seconds = seconds
        self.reps = reps
    }

    public init(record: SetRecord) {
        let source = record.feedbackSource ?? .rules
        let rules = Dictionary(record.assessments.map { ($0.repIndex, $0) }) { first, _ in first }
        let model = Dictionary((record.modelAssessments ?? []).map { ($0.repIndex, $0) }) { first, _ in first }
        let reps = record.reps.map { rep in
            // A rep where every verdict is "can't tell" wasn't checked, which is different from a clean rep.
            let ruleErrors = rules[rep.index].flatMap { assessment in
                assessment.verdicts.values.contains { $0 != .cantTell } ? assessment.errorsFound : nil
            }
            let modelErrors = model[rep.index]?.errorsFound
            return Rep(
                index: rep.index,
                seconds: Double(rep.endPtsMs - rep.startPtsMs) / 1000,
                rules: ruleErrors,
                model: modelErrors,
                source: source == .model && modelErrors != nil ? .model : .rules
            )
        }
        self.init(
            id: record.setId,
            exercise: record.exercise,
            view: record.view,
            source: source,
            // Frame times start at the set's first camera frame, and every pose result is saved, with or without a person.
            seconds: Double(record.frames.last?.ptsMs ?? 0) / 1000,
            reps: reps
        )
    }

    /// Every error found, with the number of reps it was found on: most common first, then by priority.
    public var issues: [Issue] {
        var counts: [FormError: Int] = [:]
        for rep in reps {
            for error in rep.errors ?? [] {
                counts[error, default: 0] += 1
            }
        }
        return counts
            .map { Issue(error: $0.key, reps: $0.value) }
            .sorted { ($0.reps, -$0.error.priority) > ($1.reps, -$1.error.priority) }
    }

    /// Nil when no rep had an error, including a set with no reps.
    public var mostCommon: Issue? { issues.first }

    /// Reps that were checked and had no errors.
    public var cleanReps: Int { reps.count { $0.errors?.isEmpty == true } }

    /// Reps that couldn't be checked, usually because the joints weren't in view.
    public var uncheckedReps: Int { reps.count { $0.errors == nil } }
}
