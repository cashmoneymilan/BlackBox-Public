// Render from the repo root. Pass search PNG, TV detail PNG and a folder of 40 landscape JPEG frames numbered from 001.
// Pipe stdout to ffmpeg -f rawvideo -pix_fmt bgra -s 1920x1080 -r 30 -i - -c:v libx264 -pix_fmt yuv420p preview.mp4
import AppKit
import Foundation
let W=1920,H=1080
let cs=CGColorSpaceCreateDeviceRGB()
let c=CGContext(data:nil,width:W,height:H,bitsPerComponent:8,bytesPerRow:W*4,space:cs,bitmapInfo:CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
let logo=NSImage(contentsOfFile:"Roku/images/Word.png")!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
typealias D=Double
typealias P=CGPoint
func col(_ v:Int,_ a:D=1)->CGColor { CGColor(red:D(v>>16)/255,green:D((v>>8)&255)/255,blue:D(v&255)/255,alpha:a) }
func rect(_ x:D,_ y:D,_ w:D,_ h:D,_ r:D=0)->CGPath {CGPath(roundedRect:CGRect(x:x,y:y,width:w,height:h),cornerWidth:r,cornerHeight:r,transform:nil)}
func fill(_ path:CGPath,_ v:Int,_ a:D=1){c.addPath(path);c.setFillColor(col(v,a));c.fillPath()}
func disk(_ x:D,_ y:D,_ r:D,_ v:Int,_ a:D=1){c.setFillColor(col(v,a));c.fillEllipse(in:CGRect(x:x-r,y:y-r,width:r*2,height:r*2))}
func poly(_ pts:[P],_ color:Int,_ a:D=1){c.beginPath();c.addLines(between:pts);c.closePath();c.setFillColor(col(color,a));c.fillPath()}
func line(_ pts:[P],_ w:D,_ color:Int,_ a:D=1){c.beginPath();c.addLines(between:pts);c.setLineWidth(w);c.setStrokeColor(col(color,a));c.strokePath()}
func scope(_ draw:()->Void){c.saveGState();draw();c.restoreGState()}
func grad(_ path:CGPath,_ colors:[Int],_ p:P,_ q:P){scope{c.addPath(path);c.clip();let g=CGGradient(colorsSpace:cs,colors:colors.map{col($0)} as CFArray,locations:nil)!;c.drawLinearGradient(g,start:p,end:q,options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])}}
func rand(_ i:Int)->D{let a=sin(D(i)*345.79+12.345)*38452.7;return a-floor(a)}
func mix(_ a:D,_ b:D,_ u:D)->D{a+(b-a)*u}
func ease(_ t:D,_ a:D,_ b:D)->D{let u=min(1,max(0,(t-a)/(b-a)));return u*u*(3-2*u)}
func pt(_ x:D,_ y:D)->P{P(x:x,y:y)}

let args=CommandLine.arguments
func read(_ path:String)->CGImage {NSImage(contentsOfFile:path)!.cgImage(forProposedRect:nil,context:nil,hints:nil)!}
let mac=read(args[1]), tv=read(args[2])
func place(_ im:CGImage,_ x:D,_ y:D,_ w:D,_ h:D,_ a:D=1){
 scope { c.setAlpha(a); c.draw(im,in:CGRect(x:x,y:y,width:w,height:h)) }
}
let silver=[0x393a43,0xdfe3ef,0x747885,0x41424b,0x999ca7,0xe2e3ea,0x53555d]
func rim(_ w:D,_ h:D,_ r:D,_ thickness:D,_ t:D){
 let outer=rect(-thickness,-thickness,w+2*thickness,h+2*thickness,r+thickness)
 scope { c.setShadow(offset:CGSize(width:0,height:-18),blur:40,color:col(0,0.85));fill(outer,0) }
 grad(outer,silver,pt(-w*0.25+t*w*0.25,0),pt(w*0.86+t*w*0.25,h*0.5))
 let b=thickness*0.75
 fill(rect(-b,-b,w+2*b,h+2*b,r+b),0x050506)
}
func draw(_ t:D){
 let pan=ease(t,2.94,3.86)
 let play=ease(t,6.22,6.96)
 let end=ease(t,8.65,9.56)
 grad(rect(0,0,1920,1080),[0x020306,0x121825,0x374454,0x10141b,0x030508],pt(950,1060),pt(1000,-200))
 scope {
 c.setShadow(offset:.zero,blur:120,color:col(0x578dca,0.48))
 fill(rect(420,220,1080,540,220),0x162437)
 }
 if pan<1 {scope{
 let z=ease(t,0.02,1.06),back=ease(t,1.22,2.48)
 let s=1.49+2.45*z-1.7*back
 c.translateBy(x:960-2600*pan,y:553)
 c.scaleBy(x:s,y:s)
 c.translateBy(x:-450-46*z+102*back,y:-281-175*z+114*back)
 rim(900,562.5,10,11,t/3)
 place(mac,0,0,900,562.5)
 let typing=ease(t,0.39,1.22)
 let nx=[315.0,322,326,330.5,336,342,347][Int(typing*6)]
 if t<1.31 {fill(rect(nx,462,362-nx,21),0x262930);fill(rect(nx,466,1,14),0x458cff)}
 if t<1.53 {fill(rect(104,0,796,451),0x0f1013,1-ease(t,1.14,1.53))}
 fill(rect(410,549,80,19,6),0x050506);disk(450,556,3,0x11151d)
 grad(rect(-76,-27,1052,17,8),[0x24262c,0x989ba5,0xdfe2ea],pt(0,-27),pt(0,-10))
 grad(rect(-76,-20,1052,10,3),silver,pt(-76,0),pt(976,0))
 grad(rect(374,-16,152,8,4),[0x656872,0xc8c9cc],pt(0,-16),pt(0,-9))
 if t>1.42 {
 let u=ease(t,1.42,2.47)
 let x=490-216*u,y=454-155*u+30*sin(u*D.pi)
 disk(x,y,11+14*ease(t,2.49,2.88),0xffffff,0.24*(ease(t,2.46,2.56)-ease(t,2.56,2.9)))
 let points=[pt(x,y),pt(x+12,y-12),pt(x+7,y-12),pt(x+10,y-19),pt(x+7,y-20),pt(x+4,y-13),pt(x,y-17),pt(x,y)]
 line(points,1.8,0xffffff);poly(points,0)
 }
 }}
 if pan>0 && play<1 {scope{
 let z=ease(t,4.05,5.95)
 c.translateBy(x:960+2450*(1-pan)-185*z,y:560+80*z)
 let s=1.49+0.86*z
 c.scaleBy(x:s,y:s);c.translateBy(x:-500,y:-281.25)
 for x in [107.0,893.0] {
 let p=x+(x<500 ? -45:45)
 line([pt(x,4),pt(p,-34)],8,0x13151b);line([pt(x,4),pt(p,-34)],2,0x9298a3)
 fill(rect(p-24,-38,48,6,3),0x141519)
 }
 rim(1000,562.5,1,6,t-3)
 place(tv,0,0,1000,562.5)
 let f=ease(t,3.82,4.1)
 let x=50+227*ease(t,4.25,4.67)+227*ease(t,4.98,5.4)
 let path=rect(x-3,156,218,126,14)
 c.addPath(path);c.setStrokeColor(col(0xffffff,f));c.setLineWidth(3.6);c.strokePath()
 fill(path,0xffffff,0.35*(ease(t,5.89,6)-ease(t,6,6.22)))
 }}
 if t>=6.22 {
 let frame=min(40,1+Int(max(0,t-6.39)*20))
 let vid=read(args[3]+String(format:"/%03d.jpg",frame))
 let settle=ease(t,6.94,8.2)
 scope{
 let w=500+1470*play-584*settle-350*end
 c.translateBy(x:960+83*(1-play),y:540-47*(1-play)-95*end)
 c.rotate(by:0.085*sin(settle*D.pi))
 c.scaleBy(x:w/1000,y:w/1000);c.translateBy(x:-500,y:-343.66)
 for x in [145.0,804.0,897.0] {grad(rect(x,700,66,6,3),silver,pt(x,700),pt(x+66,706))}
 rim(1000,687.32,57,17,settle)
 scope{c.addPath(rect(0,0,1000,687.32,57));c.clip();place(vid,0,0,1000,687.32)}
 disk(31,342,11,0x08080a);disk(31,342,6,0x111624);disk(29,345,2,0x424663)
 }
 place(logo,676,850,568,126,end)
 }
}
let picks=args.dropFirst(4).compactMap{Int($0)}
for i in (picks.isEmpty ? Array(0..<330):picks) {
 autoreleasepool{draw(D(i)/30);FileHandle.standardOutput.write(Data(bytesNoCopy:c.data!,count:W*H*4,deallocator:.none))}
}
