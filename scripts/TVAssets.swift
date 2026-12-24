// Run from the repository root with swift scripts/TVAssets.swift on macOS.
// Layout the original launcher artwork and Android TV's Retro components at native dimensions.
import AppKit
let icon = NSImage(contentsOfFile:"Streamline/Resources/Assets.xcassets/AppIcon.appiconset/ios-marketing-1024-1.png")!
let brand = "AppleTV/Sources/Media.xcassets/Brand.brandassets/"
let roku = "Roku/images/"
let face = CGFont(CGDataProvider(url:URL(fileURLWithPath:"Roku/fonts/InterDisplay.ttf") as CFURL)!)!
func asset(_ path:String,_ width:Int,_ height:Int,_ body:(CGContext,CGRect)->Void) {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:width,pixelsHigh:height,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep:bitmap)!
    NSGraphicsContext.current = ctx
    let rect = CGRect(x:0,y:0,width:width,height:height)
    ctx.cgContext.clear(rect)
    ctx.imageInterpolation = .high
    body(ctx.cgContext,rect)
    NSGraphicsContext.restoreGraphicsState()
    try! bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:path))
}
func color(_ rgb:Int,_ alpha:CGFloat = 1)->CGColor {
    CGColor(colorSpace:CGColorSpaceCreateDeviceRGB(),components:[CGFloat(rgb >> 16)/255,CGFloat(rgb >> 8 & 255)/255,CGFloat(rgb & 255)/255,alpha])!
}
func gradient(_ colors:[CGColor],_ stops:[CGFloat])->CGGradient {
    CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:colors as CFArray,locations:stops)!
}
// Player artwork follows the Android TV Retro controls at the same 20-unit scale.
func playerAssets() {
    asset(roku+"PlayerFade.png",4,504) { c,r in
        c.drawLinearGradient(gradient([color(0,0),color(0,0.85)],[0,1]),start:CGPoint(x:0,y:r.height),end:.zero,options:[])
    }
    for (name,shade) in [("Surface",color(0x262931)),("Round",color(0xffffff,0.2))] {
        asset(roku+name+".png",80,80) { c,r in c.setFillColor(shade); c.fillEllipse(in:r) }
        if name=="Surface" { asset(roku+name+"Center.png",4,4) { c,r in c.setFillColor(shade); c.fill(r) } }
    }
    for (name,w,h,radius,shade) in [("Menu",912,684,24,color(0x1b1d22)),("MenuRow",864,90,14,color(0x262931)),("MenuFocus",864,90,14,color(0xffffff))] {
        asset(roku+name+".png",w,h) { c,r in
            c.addPath(CGPath(roundedRect:r,cornerWidth:CGFloat(radius),cornerHeight:CGFloat(radius),transform:nil))
            c.setFillColor(shade); c.fillPath()
        }
    }
    for name in ["pause","streams","subtitles","next","back10","forward30"] {
        for dark in [false,true] {
            asset(roku+name+(dark ? "-dark" : "")+".png",64,64) { c,_ in
                c.scaleBy(x:3.2,y:3.2)
                c.translateBy(x:0,y:20); c.scaleBy(x:1,y:-1)
                let ink = color(dark ? 0x101114 : 0xffffff)
                c.setStrokeColor(ink); c.setFillColor(ink)
                c.setLineWidth(1.65); c.setLineCap(.round); c.setLineJoin(.round)
                func line(_ x:CGFloat,_ y:CGFloat,_ x2:CGFloat,_ y2:CGFloat) {
                    c.move(to:CGPoint(x:x,y:y)); c.addLine(to:CGPoint(x:x2,y:y2)); c.strokePath()
                }
                switch name {
                case "pause": line(7,4.5,7,15.5); line(13,4.5,13,15.5)
                case "streams":
                    for y:CGFloat in [5,10,15] { line(7.2,y,16.4,y); line(3.6,y,3.7,y) }
                case "subtitles":
                    c.addPath(CGPath(roundedRect:CGRect(x:2.8,y:4.4,width:14.4,height:11.2),cornerWidth:2.6,cornerHeight:2.6,transform:nil))
                    c.strokePath(); line(5.8,11,9,11); line(10.8,11,14.2,11); line(5.8,8.2,12,8.2)
                case "next":
                    c.addLines(between:[CGPoint(x:4.4,y:4.6),CGPoint(x:12.4,y:10),CGPoint(x:4.4,y:15.4)])
                    c.closePath(); c.drawPath(using:.fillStroke); line(15.6,4.6,15.6,15.4)
                default:
                    if name=="forward30" { c.translateBy(x:20,y:0); c.scaleBy(x:-1,y:1) }
                    c.move(to:CGPoint(x:4.6,y:7.2))
                    c.addQuadCurve(to:CGPoint(x:10.4,y:3.6),control:CGPoint(x:6.4,y:3.6))
                    c.addQuadCurve(to:CGPoint(x:16.6,y:10),control:CGPoint(x:16.6,y:3.6))
                    c.addQuadCurve(to:CGPoint(x:10.4,y:16.4),control:CGPoint(x:16.6,y:16.4))
                    c.addQuadCurve(to:CGPoint(x:4.2,y:12.2),control:CGPoint(x:5.6,y:16.4))
                    c.strokePath(); line(4.4,3.4,4.6,7.2); line(4.6,7.2,8.3,6.8)
                }
            }
        }
    }
}
playerAssets()
if CommandLine.arguments.contains("--player-only") { exit(0) }

func backdrop(_ c:CGContext,_ r:CGRect) {
    c.drawLinearGradient(gradient([color(0x101114),color(0x262931)],[0,1]),start:.zero,end:CGPoint(x:0,y:r.height),options:[])
}
func word(_ rect:CGRect, _ size:CGFloat) {
    let font = CTFontCreateWithGraphicsFont(face,size,nil,nil) as NSFont
    let label = NSAttributedString(string:"BLACKBOX",attributes:[.font:font,.kern:size*0.22,.foregroundColor:NSColor.white])
    label.draw(at:CGPoint(x:rect.midX-(label.size().width-size*0.22)/2,y:rect.midY-label.size().height/2))
}
func artwork(_ c:CGContext,_ r:CGRect) {
    let side = r.height*0.585
    let area = CGRect(x:r.midX-side/2,y:r.height*0.275,width:side,height:side)
    c.saveGState()
    c.addPath(CGPath(roundedRect:area,cornerWidth:side*0.2,cornerHeight:side*0.2,transform:nil))
    c.clip()
    icon.draw(in:area,from:.zero,operation:.sourceOver,fraction:1)
    c.restoreGState()
    word(CGRect(x:0,y:0,width:r.width,height:r.height*0.32),r.height*0.098)
}
func tile(_ c:CGContext,_ r:CGRect){ backdrop(c,r); artwork(c,r) }
asset(roku+"BlackBox.png",540,405,tile)
asset(roku+"BlackBoxHD.png",290,218,tile)
asset(roku+"Splash.png",1920,1080){ c,r in backdrop(c,r); word(r,76) }
for (name,w,h) in [("Icon",400,240),("Store",1280,768)] {
    for layer in ["Artwork","Background"] {
        asset(brand+name+".imagestack/"+layer+".imagestacklayer/Content.imageset/BlackBox.png",w,h,layer=="Artwork" ? artwork : backdrop)
    }
}
asset(brand+"Shelf.imageset/BlackBox.png",1920,720,tile)
asset(brand+"Wide.imageset/BlackBox.png",2320,720,tile)
asset("AppleTV/Shelf/BlackBox.png",640,360,tile)
asset(roku+"Scrim.png",640,360) { c,r in
    c.drawLinearGradient(gradient([color(0,0.6),color(0,0),color(0x101114,0),color(0x101114)],[0,0.22,0.72,1]),start:CGPoint(x:0,y:r.height),end:.zero,options:[])
    c.drawLinearGradient(gradient([color(0x101114),color(0x101114,0.55),color(0x101114,0)],[0,0.19,0.58]),start:.zero,end:CGPoint(x:r.width,y:0),options:[])
}
asset(roku+"Word.png",360,80){ _,r in word(r,48) }
let shades = ["Glass":color(0x1b1d22,0.88),"Active":color(0x30343d),"Focus":color(0xffffff),"Blue":color(0x3d8bff),"Black":color(0x101114,0.92)]
for (name,shade) in shades {
    // Compose a capsule from circular end caps and a center in SceneGraph.
    if name != "Blue" {
        asset(roku+name+"Center.png",4,4) { c,r in c.setFillColor(shade); c.fill(r) }
    }
    asset(roku+name+".png",80,80) { c,r in
        c.setFillColor(shade)
        if name=="Blue" {
            c.addPath(CGPath(roundedRect:r,cornerWidth:20,cornerHeight:20,transform:nil))
            c.fillPath()
        } else { c.fillEllipse(in:r) }
    }
}
for (name,w,h) in [("Poster",220,330),("Wide",404,227),("Tile",324,132)] {
    for outline in [false,true] {
        let pad = outline ? 10 : 0
        asset(roku+name+(outline ? "Ring" : "Mask")+".png",w+pad*2,h+pad*2) { c,r in
            let radius:CGFloat = outline ? 24 : 16
            let rect = outline ? r.insetBy(dx:2,dy:2) : r
            c.addPath(CGPath(roundedRect:rect,cornerWidth:radius,cornerHeight:radius,transform:nil))
            if outline { c.setLineWidth(4); c.setStrokeColor(color(0xffffff)); c.strokePath() }
            else { c.setFillColor(color(0xffffff)); c.fillPath() }
        }
    }
}
for name in ["magnifyingglass","gearshape","play.fill","info.circle","plus","checkmark","delete.left"] {
    for dark in [false,true] {
        asset(roku+name+(dark ? "-dark" : "")+".png",64,64) { c,r in
            c.scaleBy(x:3.2,y:3.2)
            c.setLineWidth(1.65)
            c.setLineCap(.round)
            c.setLineJoin(.round)
            let ink = color(dark ? 0x101114 : 0xffffff)
            c.setFillColor(ink)
            c.setStrokeColor(ink)
            func line(_ pts:[(CGFloat,CGFloat)]) {
                c.addLines(between:pts.map {CGPoint(x:$0.0,y:$0.1)})
                c.strokePath()
            }
            switch name {
            case "magnifyingglass":
                c.strokeEllipse(in:CGRect(x:3,y:6.5,width:10.5,height:10.5))
                line([(12,8),(17,3)])
            case "gearshape":
                c.strokeEllipse(in:CGRect(x:7,y:7,width:6,height:6))
                for i in 0...48 {
                    let angle = CGFloat(i) * .pi/24
                    let radius:CGFloat = [0,1,5].contains(i%6) ? 6.5 : 8.5
                    let pt = CGPoint(x:10+cos(angle)*radius,y:10+sin(angle)*radius)
                    if i==0 { c.move(to:pt) } else { c.addLine(to:pt) }
                }
                c.strokePath()
            case "play.fill":
                c.addLines(between:[CGPoint(x:5,y:3),CGPoint(x:16,y:10),CGPoint(x:5,y:17)])
                c.closePath(); c.drawPath(using:.fillStroke)
            case "info.circle":
                c.strokeEllipse(in:CGRect(x:2,y:2,width:16,height:16))
                line([(10,6),(10,10)])
                c.fillEllipse(in:CGRect(x:9,y:12,width:2,height:2))
            case "plus":
                line([(4,10),(16,10)]); line([(10,4),(10,16)])
            case "checkmark":
                line([(3,10),(8,5),(17,15)])
            default:
                line([(1,10),(6,16),(18,16),(18,4),(6,4),(1,10)])
                line([(10,8),(14,12)]); line([(10,12),(14,8)])
            }
        }
    }
}
let genres = [0x8e2c2c,0x8a6a1f,0x3a3f55,0x5b2e6e,0x1f6e6a,0x1e4c8f,0x4a1414,0x2f4f3a,0x5a4a2e,0x8c3a5e]
for (idx,tint) in genres.enumerated() {
    asset(roku+"Genre\(idx).png",324,132) { c,r in
        c.addPath(CGPath(roundedRect:r,cornerWidth:16,cornerHeight:16,transform:nil))
        c.clip()
        c.drawLinearGradient(gradient([color(tint),color(0x1b1d22)],[0,1]),start:.zero,end:CGPoint(x:r.width,y:0),options:[])
    }
}
