import AVFoundation
import CoreMedia
import Foundation
import Testing

@testable import SRTHaishinKit

@Suite struct TSWriterTests {
    @Test func programCountsUpAndKeepsOneEntryPerTrack() async throws {
        let packets = try await written { writer in
            writer.audioFormat = try audioFormat()
            for (index, size) in [Int32(640), 1280, 1280].enumerated() {
                let sample = try video(at: Double(10 + 3 * index), size: size)
                writer.videoFormat = sample.formatDescription
                writer.append(sample)
            }
        }
        for pid in [TSWriter.defaultPATPID, TSWriter.defaultPMTPID] {
            let counters = packets.filter { $0.pid == pid }.map(\.continuityCounter)
            #expect(2 < counters.count)
            #expect(counters == (0..<counters.count).map { UInt8($0 & 0x0f) })
        }
        let maps = packets.filter { $0.pid == TSWriter.defaultPMTPID }.compactMap { TSProgramMap($0.payload) }
        #expect(maps.allSatisfy { $0.elementaryStreamSpecificData.count == 2 })
        let video = packets.filter { $0.pid == TSWriter.defaultVideoPID }.map(\.continuityCounter)
        #expect(video == (0..<video.count).map { UInt8($0 & 0x0f) })
    }

    private func written(_ body: (TSWriter) throws -> Void) async throws -> [TSPacket] {
        let writer = TSWriter()
        writer.expectedMedias = [.audio, .video]
        let output = writer.output
        try body(writer)
        writer.clear()
        var data = Data()
        for await chunk in output { data.append(chunk) }
        return stride(from: 0, to: data.count, by: TSPacket.size).compactMap { TSPacket(data: data.subdata(in: $0..<$0 + TSPacket.size)) }
    }

    private func audioFormat() throws -> AVAudioFormat {
        try #require(AVAudioFormat(settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1]))
    }

    private func video(at seconds: Double, size: Int32) throws -> CMSampleBuffer {
        var format: CMFormatDescription?
        CMVideoFormatDescriptionCreate(allocator: nil, codecType: kCMVideoCodecType_H264, width: size, height: size, extensions: nil, formatDescriptionOut: &format)
        var block: CMBlockBuffer?
        let nal = Data([0, 0, 0, 2, 0x65, 0x88])
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: nal.count, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: nal.count, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
        nal.withUnsafeBytes { _ = CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block!, offsetIntoDestination: 0, dataLength: nal.count) }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMTime(seconds: seconds, preferredTimescale: 90000), decodeTimeStamp: .invalid)
        var length = nal.count
        var sample: CMSampleBuffer?
        CMSampleBufferCreateReady(allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 1, sampleSizeArray: &length, sampleBufferOut: &sample)
        return try #require(sample)
    }
}
