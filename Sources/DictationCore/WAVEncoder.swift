import Foundation

public enum WAVEncoder {
    public static let targetSampleRate: UInt32 = 16_000
    public static let targetChannels: UInt16 = 1
    public static let bitsPerSample: UInt16 = 16
    public static let headerSize: Int = 44

    public static func encode(
        samples: [Int16],
        sampleRate: UInt32 = targetSampleRate,
        channels: UInt16 = targetChannels
    ) -> Data {
        var pcmData = Data(capacity: samples.count * MemoryLayout<Int16>.size)
        for sample in samples {
            var littleEndian = sample.littleEndian
            withUnsafeBytes(of: &littleEndian) { pcmData.append(contentsOf: $0) }
        }
        return encode(pcmData: pcmData, sampleRate: sampleRate, channels: channels)
    }

    public static func encode(
        pcmData: Data,
        sampleRate: UInt32 = targetSampleRate,
        channels: UInt16 = targetChannels
    ) -> Data {
        let byteRate = sampleRate * UInt32(channels) * UInt32(bitsPerSample / 8)
        let blockAlign = channels * (bitsPerSample / 8)
        let subchunk2Size = UInt32(pcmData.count)
        let chunkSize = UInt32(36) &+ subchunk2Size

        var data = Data(capacity: headerSize + pcmData.count)

        // RIFF chunk descriptor
        data.append(contentsOf: "RIFF".utf8)
        appendLittleEndian(chunkSize, to: &data)
        data.append(contentsOf: "WAVE".utf8)

        // fmt sub-chunk
        data.append(contentsOf: "fmt ".utf8)
        appendLittleEndian(UInt32(16), to: &data)      // Subchunk1Size (PCM = 16)
        appendLittleEndian(UInt16(1), to: &data)       // AudioFormat (PCM = 1)
        appendLittleEndian(channels, to: &data)        // NumChannels
        appendLittleEndian(sampleRate, to: &data)      // SampleRate
        appendLittleEndian(byteRate, to: &data)        // ByteRate
        appendLittleEndian(blockAlign, to: &data)      // BlockAlign
        appendLittleEndian(bitsPerSample, to: &data)   // BitsPerSample

        // data sub-chunk
        data.append(contentsOf: "data".utf8)
        appendLittleEndian(subchunk2Size, to: &data)
        data.append(pcmData)

        return data
    }

    public static func durationSeconds(
        sampleCount: Int,
        sampleRate: UInt32 = targetSampleRate,
        channels: UInt16 = targetChannels
    ) -> Double {
        let framesPerSecond = Double(sampleRate) * Double(channels)
        guard framesPerSecond > 0 else { return 0 }
        return Double(sampleCount) / framesPerSecond
    }

    private static func appendLittleEndian<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        var little = value.littleEndian
        withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
    }
}
