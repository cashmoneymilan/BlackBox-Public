// Run from the project root with the BlackBox wordmark available.
// swift scripts/Handoff.swift | ffmpeg -f rawvideo -pix_fmt bgra -s 1600x900 -r 30 -i - -c:v libx264 -pix_fmt yuv420p handoff.mp4
// Run from project root. Emits 1600x900 BGRA at 30 fps to stdout.
import AppKit
import Foundation
let W=1600,H=900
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
func jump(_ x:D,_ center:D)->D{let u=(x-center)/165;return max(0,1-u*u)}
func pine(_ x:D,_ y:D,_ h:D,_ v:Int){
 var t=[pt(x,y+h)]
 for k in 1...7 {let f=D(k)/8;t.append(pt(x-h*f*0.26,y+h*(1-f)));t.append(pt(x-h*f*0.13,y+h*(1-f)+h*0.03))}
 t.append(pt(x,y))
 let mirror=t.reversed().map{pt(2*x-$0.x,$0.y)}
 poly(t+mirror,v)
}
func landscape(_ t:D,_ x:D) {
 let sky=rect(-500,-500,3700,1100)
 grad(sky,[0xffc078,0xf46a46,0x9d3657,0x37254a],pt(0,30),pt(0,505))
 let sun=x*0.92+169
 disk(sun,177,126,0xffcc76,0.09);disk(sun,177,98,0xffda81,0.17);disk(sun,177,79,0xffefbd)
 for i in 0..<36 {
 let u=D(i)*102-x*0.06-480, y=150+rand(i)*204
 let w=40+rand(i+4)*180
 poly([pt(u,y),pt(u+w*0.67,y+rand(i)*6),pt(u+w,y)],0xffcd9a,0.26)
 }
 for i in 0..<7 {
 let u=sun-95+rand(i)*220-t*9,y=222+rand(i+7)*54
 let v=sin(t*6+D(i))*4
 line([pt(u-8,y+v),pt(u-4,y+v*0.6+1),pt(u,y-1),pt(u+4,y+v*0.6+1),pt(u+8,y+v)],1.45,0x592138)
 }
 for j in 0..<4 {
 let color=[0xd5614e,0xa13f48,0x652c43,0x331f38][j]
 let offset=x*[0.72,0.48,0.26,0.11][j]
 var ridge=[pt(-600,-400)]
 for i in -200...210 {
 let u=D(i)*16
 let y=120-D(j)*34+49*sin(u/129+D(j)*4)+21*sin(u/46)+rand(i+j*211)*14
 ridge.append(pt(u+offset,y))
 if j>1 && i%2==0 {pine(u+offset,y-12,15+rand(i+54)*48,color)}
 }
 ridge.append(pt(3700,-400));poly(ridge,color)
 }
 let land=0x100f20
 for (lo,hi) in [(-200.0,795.0),(935.0,1365.0),(1505.0,2900.0)]{
 var pts=[pt(lo+39,-400),pt(lo+20,-66),pt(lo-2,-39),pt(lo,0)]
 for i in Int(lo/8)...Int(hi/8){pts.append(pt(D(i)*8,rand(i)*4))}
 pts += [pt(hi,0),pt(hi+8,-26),pt(hi-32,-72),pt(hi-81,-400)]
 poly(pts,land)
 for i in Int(lo/7)...Int(hi/7) {
 let u=D(i)*7
 poly([pt(u,0),pt(u+6,rand(i+103)*11),pt(u+4,0)],land)
 }
 }
 for i in 0..<30 {
 let u=D(i)*105-250
 if u<50 || (u>350 && u<660) || u>1690 {pine(u,-36,112+rand(i)*148,0x20172e)}
 }
 for i in 0..<105 {
 let u=rand(i+91)*3000-200-20*t
 disk(u,rand(i)*178+13*sin(t*2+D(i)),rand(i+30)*1.7+0.5,0xffcd89,0.75)
 }
}
func fox(_ x:D,_ t:D) {
 let jump1=jump(x,865),jump2=jump(x,1435)
 let leap=jump1+jump2
 let angle=(865-x)*jump1*0.004+(1435-x)*jump2*0.004
 let phase=x*2*D.pi/136
 let flying=ease(leap,0,0.6)
 let white=0xfff5dd
 scope{
 c.translateBy(x:x,y:32+leap*126+4*sin(phase)*(1-flying));c.rotate(by:angle)
 let tail=CGMutablePath()
 let sway=9*sin(phase-0.8)+10*flying
 tail.move(to:pt(-20,6));tail.addCurve(to:pt(-105,10+sway),control1:pt(-51,4),control2:pt(-59,-32+sway))
 tail.addCurve(to:pt(-20,12),control1:pt(-79,-4+sway),control2:pt(-56,31+sway));tail.closeSubpath()
 fill(tail,white)
 scope {c.addPath(tail);c.clip();poly([pt(-106,46),pt(-73,25),pt(-81,6+sway),pt(-73,6+sway),pt(-84,-22),pt(-111,-18)],0xe99b71)}
 for side in [-1.0,1.0] {
 let color=side<0 ? 0xdf9674 : white
 for d in [-1.0,1.0] {
 let p=phase+(side<0 ? 0.95:0)+(d>0 ? 2.7:0)
 let root=d*24
 let toe=mix(root+23*cos(p),d*62,flying)
 let level=mix(-32+max(0,sin(p))*17,-10,flying)
 let knee=mix(root-d*8+cos(p)*9,d*42,flying)
 poly([pt(root-9,4),pt(root+8,5),pt(knee+4,-12),pt(toe+3,level+4),pt(toe+8,level+1),pt(toe+7,level-1),pt(toe-2,level-1),pt(knee-4,-15)],color)
 }
 if side<0 {
 let body=CGMutablePath();body.move(to:pt(-36,5));body.addCurve(to:pt(39,16),control1:pt(-18,29),control2:pt(9,6));body.addCurve(to:pt(-36,5),control1:pt(27,-21),control2:pt(-10,4));fill(body,white)
 }
 }
 poly([pt(12,8),pt(30,23),pt(26,42),pt(42,29),pt(48,31),pt(55,21),pt(68,17),pt(57,10),pt(40,6),pt(27,-3)],white)
 poly([pt(30,36),pt(35,23),pt(40,27)],0xd67c61)
 disk(50,21,1.9,0x26192a);disk(67,17,2.1,0x26192a)
 }
}
func render(_ t:D){
 let u=min(2.0,max(0.0,t-9))
 let x=100+220*min(t,9)+220*u-55*u*u
 let f=ease(t,4.05,5.15)
 let pull=ease(t,8.2,10.45)
 let cx=mix(x+110+190*(1-ease(t,0,1.8)),1270,pull)
 let span=mix(1050+100*ease(t,0,2.5)+55*ease(t,5.5,7.65),3050,pull)
 let cy=mix(103,234,pull)
 grad(rect(0,0,1600,900),[0x08090e,0x252632,0x0a0b11,0x030407],pt(0,-90),pt(0,790))
 scope{
 c.translateBy(x:800,y:450);c.scaleBy(x:1600/span,y:1600/span);c.translateBy(x:-cx,y:-cy)
 func frame(_ left:D,_ low:D,_ w:D,_ h:D,_ r:D,_ inset:D){
 let path=rect(left-inset,low-inset,w+2*inset,h+2*inset,r+inset)
 scope{c.setShadow(offset:.zero,blur:48,color:col(0xff8259,0.21));fill(path,0x161620)}
 grad(path,[0xd1cfd1,0x31323a,0xb0aeb5,0x343442,0xcecfd1],pt(left,low),pt(left+w,low+h))
 fill(rect(left-inset+3,low-inset+3,w+2*inset-6,h+2*inset-6,r+inset-3),0x07070a)
 scope{c.addPath(rect(left,low,w,h,r));c.clip();landscape(t,x)}
 }
 frame(0,-109,800,500,13,14)
 fill(rect(361,371,78,26,8),0x060608)
 grad(rect(-62,-142,924,21,10),[0x60616b,0xe7e7e9,0x92929e],pt(0,-142),pt(0,-121))
 fill(rect(328,-129,144,8,4),0x565661)
 frame(930,-132,215+225*f,514,31,12)
 let edge=1145+225*f
 if f>0 {fill(rect(1144,-124,6,494),0x110f1e,0.19*f);fill(rect(1150,-124,3,494),0xffffff,0.1*f)}
 disk(edge-37,346,9,0x0a0912)
 for side in [1560.0,2480.0] {line([pt(side,-113),pt(side+(side<2000 ? -32:32),-178)],9,0x797985)}
 frame(1500,-132,1040,585,2,9)
 fox(x,t)
 let end=ease(t,9.55,10.65)
 scope{c.setAlpha(end);c.draw(logo,in:CGRect(x:908,y:624,width:724,height:161))}
 }
}
let args=CommandLine.arguments.dropFirst().compactMap{Int($0)}
for i in args.isEmpty ? Array(0..<360) : args {
 autoreleasepool {
 render(D(i)/30)
 FileHandle.standardOutput.write(Data(bytesNoCopy:c.data!,count:W*H*4,deallocator:.none))
 }
}
