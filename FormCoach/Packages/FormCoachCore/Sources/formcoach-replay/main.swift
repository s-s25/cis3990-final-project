import Foundation
import FormCoachCore

// Re-runs recorded or simulated sets through the app's own smoothing, rep counter, and form rules, the same
// way `FramePipeline` does live, and saves the reps and rule verdicts the current code produces.
//
// Usage: swift run -c release formcoach-replay <sets-directory> [--out <directory>]
//
// Each set is `<setId>/<setId>.json`. Without `--out`, sets are rewritten in place. Front-view sets keep the
// front signal they were recorded with; everything else uses the current standard settings.

struct Options {
    var input: URL
    var output: URL?
}

func parseOptions() -> Options {
    var arguments = Array(CommandLine.arguments.dropFirst())
    var output: URL?
    if let flag = arguments.firstIndex(of: "--out"), flag + 1 < arguments.count {
        output = URL(fileURLWithPath: arguments[flag + 1])
        arguments.removeSubrange(flag...(flag + 1))
    }
    guard let first = arguments.first else {
        FileHandle.standardError.write(Data("usage: formcoach-replay <sets-directory> [--out <directory>]\n".utf8))
        exit(2)
    }
    return Options(input: URL(fileURLWithPath: first), output: output)
}

/// Mirrors `FramePipeline.handle`: smooth, remember, segment, and judge each completed rep.
func replay(_ record: SetRecord) -> SetRecord {
    let signal = RepSignalConfig.standard(
        exercise: record.exercise,
        view: record.view,
        variant: record.segmenterConfig.signal.variant
    )
    let aspect = Double(record.capture.width) / Double(max(record.capture.height, 1))
    var extractor = RepSignalExtractor(config: signal, imageAspect: aspect)
    let rules = FormRules(exercise: record.exercise, view: record.view, imageAspect: aspect)
    var segmenter = RepSegmenter(config: signal)
    var smoother = PoseSmoother()
    var recent: [PoseSample] = []
    var reps: [RepRecord] = []
    var assessments: [RepAssessment] = []

    for frame in record.frames {
        var smoothed: PoseFrame?
        if let landmarks = frame.landmarks, let world = frame.world,
           landmarks.count == PoseFrame.landmarkCount, world.count == PoseFrame.landmarkCount {
            smoothed = smoother.smooth(PoseFrame(landmarks: landmarks, world: world), at: Double(frame.ptsMs) / 1000)
        }
        if let smoothed {
            recent.append(PoseSample(ptsMs: frame.ptsMs, pose: smoothed))
            let cutoff = frame.ptsMs - Int64((segmenter.thresholds.maxRepSeconds + 1) * 1000)
            if let keep = recent.firstIndex(where: { $0.ptsMs >= cutoff }), keep > 0 {
                recent.removeFirst(keep)
            }
        }
        let update = segmenter.process(signal: smoothed.flatMap { extractor.value(for: $0) }, ptsMs: frame.ptsMs)
        if var rep = update.completedRep {
            rep.source = "replay"
            reps.append(rep)
            assessments.append(rules.assess(rep: rep, samples: recent))
        }
    }

    var result = record
    result.reps = reps
    result.assessments = assessments
    result.segmenterConfig = SetRecord.SegmenterConfig(
        signal: signal, thresholds: segmenter.thresholds, smoothing: smoother.parameters
    )
    result.ruleConfig = FormRuleThresholds()
    return result
}

let options = parseOptions()
let manager = FileManager.default
let setDirectories = (try? manager.contentsOfDirectory(at: options.input, includingPropertiesForKeys: nil))?
    .filter { manager.fileExists(atPath: $0.appending(path: "\($0.lastPathComponent).json").path) }
    .sorted { $0.lastPathComponent < $1.lastPathComponent } ?? []
if setDirectories.isEmpty {
    FileHandle.standardError.write(Data("no sets found in \(options.input.path)\n".utf8))
    exit(1)
}

var total = 0
for directory in setDirectories {
    let name = directory.lastPathComponent
    let source = directory.appending(path: "\(name).json")
    do {
        let record = try SetRecord.decode(from: Data(contentsOf: source))
        let replayed = replay(record)
        var destination = source
        if let output = options.output {
            let folder = output.appending(path: name)
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            destination = folder.appending(path: "\(name).json")
        }
        try replayed.encoded().write(to: destination, options: .atomic)
        total += replayed.reps.count
        print("\(name.prefix(8))  \(record.exercise.rawValue)/\(record.view.rawValue)  reps \(record.reps.count) -> \(replayed.reps.count)")
    } catch {
        FileHandle.standardError.write(Data("\(name): \(error)\n".utf8))
    }
}
print("\(setDirectories.count) sets, \(total) reps")
