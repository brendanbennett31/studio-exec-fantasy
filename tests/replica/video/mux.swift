// Put a WAV soundtrack under a silent MP4 (AAC audio, video re-encoded at high quality).
// usage: mux <video.mp4> <audio.wav> <out.mp4>
import AVFoundation

let a = CommandLine.arguments
let video = AVURLAsset(url: URL(fileURLWithPath: a[1]))
let audio = AVURLAsset(url: URL(fileURLWithPath: a[2]))
let comp = AVMutableComposition()
let vTrack = video.tracks(withMediaType: .video)[0]
let cv = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)!
try! cv.insertTimeRange(CMTimeRange(start: .zero, duration: video.duration), of: vTrack, at: .zero)
if let aTrack = audio.tracks(withMediaType: .audio).first {
  let ca = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!
  let dur = CMTimeMinimum(audio.duration, video.duration)
  try! ca.insertTimeRange(CMTimeRange(start: .zero, duration: dur), of: aTrack, at: .zero)
}
try? FileManager.default.removeItem(atPath: a[3])
let ex = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetHighestQuality)!
ex.outputURL = URL(fileURLWithPath: a[3]); ex.outputFileType = .mp4
let sem = DispatchSemaphore(value: 0)
ex.exportAsynchronously { sem.signal() }
sem.wait()
print(ex.status == .completed ? "wrote \(a[3])" : "export failed: \(String(describing: ex.error))")
