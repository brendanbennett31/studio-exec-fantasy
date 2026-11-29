// Turn screencast frames (frames.json: [[file, timestamp]]) into an H.264 .mp4 at 30fps,
// holding each frame until the next one arrived (headless Chrome only sends changed frames).
import AVFoundation
import AppKit

let args = CommandLine.arguments
let dir = args[1], out = args[2]
let speed = args.count > 3 ? Double(args[3])! : 1.0
let bitrate = args.count > 4 ? Int(args[4])! : 2_500_000
let scale = args.count > 5 ? Double(args[5])! : 1.0
let data = try! Data(contentsOf: URL(fileURLWithPath: dir + "/frames.json"))
let list = try! JSONSerialization.jsonObject(with: data) as! [[Any]]
let frames = list.map { ($0[0] as! String, ($0[1] as! NSNumber).doubleValue) }
guard let firstImg = NSImage(contentsOfFile: dir + "/" + frames[0].0),
      let firstCG = firstImg.cgImage(forProposedRect: nil, context: nil, hints: nil) else { fatalError("no frames") }
let W = Int(Double(firstCG.width) * scale) / 2 * 2, H = Int(Double(firstCG.height) * scale) / 2 * 2
try? FileManager.default.removeItem(atPath: out)
let writer = try! AVAssetWriter(outputURL: URL(fileURLWithPath: out), fileType: .mp4)
let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
  AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H,
  AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: bitrate, AVVideoMaxKeyFrameIntervalKey: 120]])
input.expectsMediaDataInRealTime = false
let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
  kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB, kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H])
writer.add(input); writer.startWriting(); writer.startSession(atSourceTime: .zero)

func buffer(_ path: String) -> CVPixelBuffer? {
  guard let img = NSImage(contentsOfFile: path), let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
  var pb: CVPixelBuffer?
  CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &pb)
  guard let b = pb else { return nil }
  CVPixelBufferLockBaseAddress(b, [])
  let ctx = CGContext(data: CVPixelBufferGetBaseAddress(b), width: W, height: H, bitsPerComponent: 8,
                      bytesPerRow: CVPixelBufferGetBytesPerRow(b), space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)!
  ctx.setFillColor(CGColor(red: 0.05, green: 0.05, blue: 0.08, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
  ctx.interpolationQuality = .high
  ctx.draw(cg, in: CGRect(x: 0, y: 0, width: W, height: H))
  CVPixelBufferUnlockBaseAddress(b, [])
  return b
}

let fps = 60.0
let t0 = frames[0].1
let tEnd = frames.last!.1 + 1.5
// optional time-lapse plan (timeline.py): [[start, end, speed]] in recording time
var segs: [(Double, Double, Double)] = [(t0, tEnd, speed)]
if let sd = try? Data(contentsOf: URL(fileURLWithPath: dir + "/segments.json")),
   let arr = try? JSONSerialization.jsonObject(with: sd) as? [[Double]], !arr.isEmpty {
  segs = arr.map { ($0[0], $0[1], $0[2]) }
}
let outTotal = segs.reduce(0.0) { $0 + ($1.1 - $1.0) / $1.2 }
func srcTime(_ out: Double) -> Double {   // output time -> recording time
  var acc = 0.0
  for (a, b, sp) in segs { let len = (b - a) / sp; if out < acc + len { return a + (out - acc) * sp }; acc += len }
  return tEnd
}
var fi = 0
var current = buffer(dir + "/" + frames[0].0)!
var n = 0
var t = t0
while Double(n) / fps < outTotal {
  t = srcTime(Double(n) / fps)
  var changed = false
  while fi + 1 < frames.count && frames[fi + 1].1 <= t { fi += 1; changed = true }
  if changed, let b = buffer(dir + "/" + frames[fi].0) { current = b }
  while !input.isReadyForMoreMediaData { usleep(2000) }
  adaptor.append(current, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(fps)))
  n += 1
}
input.markAsFinished()
let sem = DispatchSemaphore(value: 0)
writer.finishWriting { sem.signal() }
sem.wait()
print("wrote", out, n, "frames", String(format: "%.1fs", Double(n) / fps), writer.status == .completed ? "ok" : "\(String(describing: writer.error))")
