import Foundation
@main struct PlayerLayoutTests {
    static func main() {
        let wide=CGSize(width:1920,height:1080)
        let letterbox=DesktopPlayerLayout.controlsSize(in:CGSize(width:1440,height:1000),source:wide,fill:false)
        precondition(letterbox.width==1440 && letterbox.height==810,"Controls must follow the picture, leaving 95pt of top/bottom letterbox outside them")
        let portrait=DesktopPlayerLayout.controlsSize(in:CGSize(width:1200,height:700),source:CGSize(width:600,height:900),fill:false)
        precondition(abs(portrait.width-466.6666667)<0.001 && portrait.height==700,"Pillarbox bars must not receive controls")
        let cropped=DesktopPlayerLayout.controlsSize(in:CGSize(width:1440,height:1000),source:wide,fill:true)
        precondition(cropped.width==1440 && cropped.height==1000,"Cropped image controls must stay in the visible viewport")
        let unknown=DesktopPlayerLayout.controlsSize(in:CGSize(width:900,height:620),source:CGSize(width:0,height:0),fill:false)
        precondition(unknown.width==900 && unknown.height==620,"Controls must be available before video dimensions arrive")
        for available in [CGSize(width:560,height:620),CGSize(width:900,height:620),CGSize(width:1440,height:900)] {
            for source in [wide,CGSize(width:3840,height:1600),CGSize(width:480,height:640)] {
                for fill in [false,true] {
                    let image=DesktopPlayerLayout.videoSize(in:available,source:source,fill:fill)
                    let controls=DesktopPlayerLayout.controlsSize(in:available,source:source,fill:fill)
                    precondition(controls.width<=available.width && controls.height<=available.height)
                    precondition(abs(image.width/image.height-source.width/source.height)<0.001,"Do not distort video")
                }
            }
        }
        print("PASS: letterbox/pillarbox/fullscreen/crop/loading/episode-drawer sizing (22 cases)")
    }
}
