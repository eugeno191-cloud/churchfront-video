import AVFoundation
let url = URL(fileURLWithPath: CommandLine.arguments[1]), secs = Int(CommandLine.arguments[2])!
let w = try AVAssetWriter(outputURL: url, fileType: .mp4)
let i = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 1280, AVVideoHeightKey: 720])
let a = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: i, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 1280, kCVPixelBufferHeightKey as String: 720])
w.add(i); w.startWriting(); w.startSession(atSourceTime: .zero)
for n in 0..<secs * 30 {
    while !i.isReadyForMoreMediaData { usleep(1000) }
    var b: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, a.pixelBufferPool!, &b)
    CVPixelBufferLockBaseAddress(b!, [])
    var c: UInt32 = 0xFFFF8000   // orange
    memset_pattern4(CVPixelBufferGetBaseAddress(b!)!, &c, CVPixelBufferGetDataSize(b!))
    CVPixelBufferUnlockBaseAddress(b!, [])
    a.append(b!, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: 30))
}
i.markAsFinished()
let g = DispatchSemaphore(value: 0); w.finishWriting { g.signal() }; g.wait()
