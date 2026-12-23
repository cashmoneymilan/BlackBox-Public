import SwiftUI
import AVFoundation

/// A bounded, on-demand preview. No hidden player or continuous frame decoding.
@MainActor final class ScrubPreviewLoader: ObservableObject {
    @Published private(set) var image: CGImage?
    private var task:Task<Void,Never>?
    private var generator:AVAssetImageGenerator?
    private var revision=0
    func cancel() {revision+=1;task?.cancel();task=nil;generator?.cancelAllCGImageGeneration();generator=nil;image=nil}
    func asset(_ asset:AVAsset?,seconds:Double) {
        cancel();guard let asset,seconds.isFinite else {return};let token=revision
        task=Task {
            try? await Task.sleep(for:.milliseconds(180));guard !Task.isCancelled else {return}
            let value=AVAssetImageGenerator(asset:asset);value.appliesPreferredTrackTransform=true;value.maximumSize=CGSize(width:240,height:135)
            value.requestedTimeToleranceBefore=CMTime(seconds:2,preferredTimescale:600);value.requestedTimeToleranceAfter=CMTime(seconds:2,preferredTimescale:600);generator=value
            do {let result=try await value.image(at:CMTime(seconds:max(0,seconds),preferredTimescale:600));guard !Task.isCancelled,token==revision else {return};image=result.image} catch {}
        }
    }
}
struct ScrubPreviewBubble: View {
    let image:CGImage?
    let seconds:Double
    var body:some View {
        VStack(spacing:6) {
            if let image {Image(decorative:image,scale:1).resizable().aspectRatio(contentMode:.fit).frame(width:160,height:90).clipShape(RoundedRectangle(cornerRadius:8))}
            Text(String(format:"%d:%02d",Int(max(0,seconds))/60,Int(max(0,seconds))%60)).font(.caption.monospacedDigit().bold())
        }.padding(8).background(.black.opacity(0.88),in:RoundedRectangle(cornerRadius:12)).foregroundStyle(.white)
    }
}
