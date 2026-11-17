@preconcurrency import AVFoundation

/// Appends the same sample buffers MediaPipe sees, so landmark timestamps index directly into the file.
///
/// `AVCaptureMovieFileOutput` would be simpler but gives no access to those buffers.
nonisolated final class VideoWriter: @unchecked Sendable {
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput

    private(set) var framesWritten = 0
    private(set) var framesDropped = 0

    /// Starts the file at the time of `firstBuffer`, which becomes `ptsMs` zero.
    init(url: URL, firstBuffer: CMSampleBuffer, width: Int, height: Int) throws {
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height,
            ]
        )
        input.expectsMediaDataInRealTime = true
        guard writer.canAdd(input) else { throw CameraError.configurationFailed }
        writer.add(input)
        guard writer.startWriting() else {
            throw writer.error ?? CameraError.configurationFailed
        }
        writer.startSession(atSourceTime: CMSampleBufferGetPresentationTimeStamp(firstBuffer))
    }

    func append(_ sampleBuffer: CMSampleBuffer) {
        guard writer.status == .writing, input.isReadyForMoreMediaData, input.append(sampleBuffer) else {
            framesDropped += 1
            return
        }
        framesWritten += 1
    }

    func finish(completion: @escaping @Sendable (Error?) -> Void) {
        // A writer that already failed, for example on a full disk, can't be finished; AVFoundation can raise if asked to.
        guard writer.status == .writing else {
            completion(writer.error ?? CameraError.configurationFailed)
            return
        }
        input.markAsFinished()
        writer.finishWriting { [self] in
            completion(writer.status == .completed ? nil : writer.error ?? CameraError.configurationFailed)
        }
    }

    func cancel() {
        writer.cancelWriting()
    }
}
