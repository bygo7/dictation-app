import AVFoundation
import Foundation

public enum AudioRecorderError: LocalizedError {
    case invalidInputFormat
    case converterCreationFailed
    case alreadyRecording

    public var errorDescription: String? {
        switch self {
        case .invalidInputFormat:
            return "No active microphone input device was found."
        case .converterCreationFailed:
            return "Failed to configure 16kHz mono audio converter."
        case .alreadyRecording:
            return "Audio recording is already in progress."
        }
    }
}

public enum RecordingResult: Sendable {
    case audio(wavData: Data, duration: TimeInterval)
    case tooShort(duration: TimeInterval)
}

public final class AudioRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var engine: AVAudioEngine?
    private var pcmBuffer = Data()
    private var startDate: Date?
    private var isRecordingFlag = false

    public var onAudioLevel: (@Sendable (Float) -> Void)?
    /// CoreAudio UID of the microphone to use. Empty means the system default input.
    public var inputDeviceUID: String = ""

    public init() {}

    public var isRecording: Bool {
        lock.lock()
        defer { lock.unlock() }
        return isRecordingFlag
    }

    public func start() throws {
        lock.lock()
        if isRecordingFlag {
            lock.unlock()
            throw AudioRecorderError.alreadyRecording
        }
        pcmBuffer.removeAll(keepingCapacity: true)
        lock.unlock()

        let engine = AVAudioEngine()
        AudioDevices.applyInputDevice(uid: inputDeviceUID, to: engine)
        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)

        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw AudioRecorderError.invalidInputFormat
        }

        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: Double(WAVEncoder.targetSampleRate),
            channels: AVAudioChannelCount(WAVEncoder.targetChannels),
            interleaved: true
        ) else {
            throw AudioRecorderError.converterCreationFailed
        }

        guard let converter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
            throw AudioRecorderError.converterCreationFailed
        }

        let levelCallback = onAudioLevel

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
            guard let self else { return }

            let ratio = targetFormat.sampleRate / inputFormat.sampleRate
            let outputFrameCapacity = max(1, AVAudioFrameCount(ceil(Double(buffer.frameLength) * ratio)) + 16)
            guard let convertedBuffer = AVAudioPCMBuffer(
                pcmFormat: targetFormat,
                frameCapacity: outputFrameCapacity
            ) else {
                return
            }

            var inputSupplied = false
            var conversionError: NSError?
            let status = converter.convert(to: convertedBuffer, error: &conversionError) { _, outStatus in
                if inputSupplied {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                inputSupplied = true
                outStatus.pointee = .haveData
                return buffer
            }

            guard status != .error, conversionError == nil, convertedBuffer.frameLength > 0 else {
                return
            }

            let frameCount = Int(convertedBuffer.frameLength)
            let byteCount = frameCount * MemoryLayout<Int16>.size

            if let int16ChannelData = convertedBuffer.int16ChannelData {
                let samplesPointer = int16ChannelData[0]
                let chunk = Data(bytes: samplesPointer, count: byteCount)

                var sumSquares: Double = 0
                for i in 0..<frameCount {
                    let normalized = Double(samplesPointer[i]) / Double(Int16.max)
                    sumSquares += normalized * normalized
                }
                let rms = Float(sqrt(sumSquares / Double(max(1, frameCount))))
                let boostedLevel = min(1.0, max(0.0, rms * 5.0))

                self.lock.lock()
                if self.isRecordingFlag {
                    self.pcmBuffer.append(chunk)
                }
                self.lock.unlock()

                levelCallback?(boostedLevel)
            }
        }

        engine.prepare()

        lock.lock()
        self.engine = engine
        self.startDate = Date()
        self.isRecordingFlag = true
        lock.unlock()

        do {
            try engine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            engine.stop()

            lock.lock()
            self.engine = nil
            self.startDate = nil
            self.isRecordingFlag = false
            self.pcmBuffer.removeAll(keepingCapacity: false)
            lock.unlock()

            throw error
        }
    }

    public func stop(minimumDuration: TimeInterval = AppConfig.defaultMinimumDuration) -> RecordingResult {
        lock.lock()
        let activeEngine = engine
        let startedAt = startDate
        let wasRecording = isRecordingFlag
        isRecordingFlag = false
        engine = nil
        startDate = nil
        lock.unlock()

        if let activeEngine {
            activeEngine.inputNode.removeTap(onBus: 0)
            activeEngine.stop()
        }

        lock.lock()
        let capturedPCM = pcmBuffer
        pcmBuffer.removeAll(keepingCapacity: false)
        lock.unlock()

        guard wasRecording else {
            return .tooShort(duration: 0)
        }

        let elapsed = startedAt.map { Date().timeIntervalSince($0) } ?? 0
        let sampleCount = capturedPCM.count / MemoryLayout<Int16>.size
        let audioDuration = WAVEncoder.durationSeconds(sampleCount: sampleCount)
        let effectiveDuration = min(elapsed, audioDuration > 0 ? audioDuration : elapsed)

        if elapsed < minimumDuration || audioDuration < minimumDuration || capturedPCM.isEmpty {
            return .tooShort(duration: effectiveDuration)
        }

        let wavData = WAVEncoder.encode(
            pcmData: capturedPCM,
            sampleRate: WAVEncoder.targetSampleRate,
            channels: WAVEncoder.targetChannels
        )
        return .audio(wavData: wavData, duration: audioDuration)
    }

    public func cancel() {
        _ = stop(minimumDuration: .greatestFiniteMagnitude)
    }
}
