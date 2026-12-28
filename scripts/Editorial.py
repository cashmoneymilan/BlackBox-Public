"""Two silent editorial studies. Run from repo root with a local folder of V2 frames and mode match or archive. Pipe BGR24 1600x900 at 30 fps to ffmpeg."""
import cv2 as cv, numpy as np, json, sys
from pathlib import Path
from PIL import Image,ImageDraw,ImageFont
from functools import lru_cache
cv.setNumThreads(4)
D=Path('build/qc/film')
W,H=1600,900
def load(p):
 a=cv.imread(str(p),-1)
 assert a is not None,p
 return a
def ease(t,a,b):
 x=np.clip((t-a)/(b-a),0,1)
 return x*x*(3-2*x)
def rect(w,h,r):
 m=np.zeros((h,w),np.uint8)
 cv.rectangle(m,(r,0),(w-r,h),255,-1)
 cv.rectangle(m,(0,r),(w,h-r),255,-1)
 for x in (r,w-r):
  for y in (r,h-r):cv.circle(m,(x,y),r,255,-1,cv.LINE_AA)
 return m
def over(dst,src,x,y,opacity=1):
 x,y=int(x),int(y)
 u,v=max(0,-x),max(0,-y)
 part=src[v:v+max(0,dst.shape[0]-max(0,y)),u:u+max(0,dst.shape[1]-max(0,x))]
 if not part.size:return
 x,y=max(x,0),max(y,0)
 a=dst[y:y+part.shape[0],x:x+part.shape[1]]
 if part.shape[2]==3:
  cv.addWeighted(a,1-opacity,part,opacity,0,dst=a)
 else:
  mask=cv.cvtColor(part[:,:,3],cv.COLOR_GRAY2BGR)
  if opacity<1:mask=cv.convertScaleAbs(mask,alpha=opacity)
  a[:]=cv.add(cv.multiply(a,255-mask,scale=1/255),cv.multiply(part[:,:,:3],mask,scale=1/255))
@lru_cache(None)
def label(txt,size):
 font=ImageFont.truetype('/System/Library/Fonts/SFNS.ttf',size)
 try:font.set_variation_by_name('Semibold')
 except (ValueError,OSError):pass
 l,t,r,b=font.getbbox(txt)
 im=Image.new('RGBA',(r-l+6,b-t+6))
 ImageDraw.Draw(im).text((3-l,3-t),txt,font=font,fill='white')
 return np.array(im)
def center(dst,im,x,y,a=1):
 over(dst,im,x-im.shape[1]/2,y-im.shape[0]/2,a)
def size(im,w):
 return cv.resize(im,(int(w),int(w*im.shape[0]/im.shape[1])),interpolation=cv.INTER_LINEAR)
def rgba(a):
 return a if a.shape[2]==4 else cv.cvtColor(a,cv.COLOR_BGR2BGRA)
icon=rgba(load('Streamline/Resources/Assets.xcassets/AppIcon.appiconset/ios-marketing-1024-1.png'))
icon[:,:,3]=rect(1024,1024,201)
word=load('Roku/images/Word.png')
native=cv.resize(load(D/'native.png')[:,:,:3],(1200,824))
screen=load('build/qc/mac-search-results-21131.png')[:,:,:3]
screen=cv.resize(screen,(1800,1125))
detail=cv.resize(load('build/qc/tv-ArcherDetail.png')[:,:,:3],(1660,934))
@lru_cache(42)
def scene(i):
 raw=cv.resize(load(Path(sys.argv[1])/('%03d.jpg'%i)),(1200,824))
 # Restrict repair to legacy player icons. Crop away the old timeline and title.
 mask=np.zeros(raw.shape[:2],np.uint8)
 for cx in [384,600,816]:
  cv.ellipse(mask,(cx,412),(32 if cx!=600 else 22,35),0,0,360,255,-1)
 mask=cv.bitwise_and(mask,np.uint8(raw.min(2)>159)*255)
 mask=cv.dilate(mask,np.ones((5,5),np.uint8))
 clean=cv.inpaint(raw,mask,5,cv.INPAINT_TELEA)
 return cv.convertScaleAbs(clean[127:640,144:1056],alpha=1.14)
def player(frame,p):
 im=np.zeros((824,1200,3),np.uint8)
 im[75:750]=cv.resize(frame,(1200,675))
 controls=native.copy()
 controls[0:109,241:729]=0
 controls[712:]=0
 controls[644:712]=0
 over(controls,label('Archer',31),248,25)
 over(controls,label('S10 · E3   The Leftovers',21),248,68)
 over(controls,label('3:23',22),149,719)
 over(controls,label('−19:32',22),1075,719)
 cv.line(controls,(153,689),(1140,689),(55,55,55),9,cv.LINE_AA)
 cv.line(controls,(153,689),(299,689),(255,255,255),10,cv.LINE_AA)
 cv.rectangle(controls,(288,668),(310,710),(255,255,255),-1)
 for xx in (288,310):cv.circle(controls,(xx,689),21,(255,255,255),-1,cv.LINE_AA)
 result=cv.add(im,controls)
 return cv.addWeighted(result,p,im,1-p,0)

phone=cv.resize(load('build/qc/iPhone Duo-search-results.png')[:,:,:3],(932,1380))
art=sys.argv[2]=='archive'
def mix(a,b,p):return a+(b-a)*p
def blend(a,b,p):return cv.addWeighted(a,1-p,b,p,0)
def cam(img,x,y,s,tx=800,ty=450):
 return cv.warpAffine(img,np.float32([[s,0,tx-x*s],[0,s,ty-y*s]]),(W,H),borderMode=cv.BORDER_REPLICATE)
def blank(color=(10,9,9)):
 a=np.empty((H,W,3),np.uint8);a[:]=color;return a
def clock(t,a,b):
 u=np.clip((t-a)/(b-a),0,1)
 return u**3/(u**3+(1-u)**3)
def card(dst,im,cx,cy,w,r):
 pic=rgba(size(im,max(2,int(w))))
 pic[:,:,3]=rect(pic.shape[1],len(pic),int(r))
 center(dst,pic,cx,cy)
def wipe(a,b,p):
 if p<=0:return a
 if p>=1:return b
 k=np.arange(H)
 edge=(W+254)*p-240+k*.25
 mask=(np.arange(W)[None,:]<edge[:,None])
 a[mask]=b[mask]
 return a
def browse(t):
 # A single point on the illustrated poster is the camera anchor across platforms.
 p=clock(t,.52,1.68)
 m=screen.copy()
 n=[630,644,652,661,672,684,694][int(ease(t,0,.56)*6)]
 if t<.63:
  m[153:204,n:715]=m[153:204,720:721]
  m[160:198,n:n+3]=[255,147,55]
 if t<.84:
  m[224:]=blend(np.full_like(m[224:],(19,16,15)),m[224:],ease(t,.41,.84))
 m=m[:,208:]
 sc=mix(2.36,1.075,p)
 a=cam(m,mix(615,747,p),mix(188,433,p),sc)
 if t>1.24:
  u=ease(t,1.25,1.85)
  x,y=int(973-659*u),int(248+308*u)
  pts=np.int32([[0,0],[0,38],[10,27],[17,43],[24,39],[17,24],[30,24]])+np.int32([x,y])
  cv.polylines(a,[pts],True,(240,240,240),6,cv.LINE_AA);cv.fillPoly(a,[pts],(10,10,10))
 if t<1.92:return a
 z=clock(t,1.92,2.78)
 w=mix(202,560,z)
 cx=mix(161,630,z)
 cy=mix(427,450,z)
 a=cam(m,158,412,w/188,cx,cy)
 b=cam(phone,149,501,w/216,cx,cy)
 p=clock(t,2.25,2.82)
 a=wipe(a,b,p)
 if t>2.8:
  u=clock(t,2.82,3.54)
  a=cam(phone,149,501,mix(560,235,u)/216,mix(630,188,u),mix(450,525,u))
 return a
def episodes(t):
 d=detail.copy()
 p=ease(t,.12,.41)+ease(t,.49,.8)
 x=int(77+377*p)
 ring=rect(364,210,21)-cv.copyMakeBorder(rect(352,198,15),6,6,6,6,0)
 d[468:678,x:x+364][ring>0]=255
 z=clock(t,.02,1.04)
 scale=mix(.97,1.69,z)
 cx=mix(830,1012,z)
 cy=mix(466,566,z)
 a=cam(d,cx,cy,scale)
 if t>1.03:
  p=clock(t,1.03,1.8)
  card(a,blend(d[474:670,838:1186],cv.resize(scene(5),(348,196)),ease(p,.01,.38)),800,mix(460,450,p),mix(588,1610,p),mix(16,0,p))
 return a
def media(u):
 f=scene(min(40,max(5,5+int(u*23))))
 p=clock(u,.44,1.33)
 z=mix(1600,1150,p)
 a=cam(f,456,256.5,1.76)
 if p>0:
  blurred=cv.resize(cv.GaussianBlur(cv.resize(a,(80,45)),(15,15),5),(W,H))
  a=blend(a,cv.convertScaleAbs(blurred,alpha=.56),min(1,p*3))
  pic=player(f,ease(u,.81,1.15))
  crop=int(75*(1-ease(p,0,.98)))
  card(a,pic[crop:824-crop],800,450,z,int(54*p))
 return a
def finish(u):
 a=blank()
 p=clock(u,0,.82)
 w=int(mix(1840,258,p))
 ico=icon.copy()
 surf=ico[:,:,:3].copy()
 shot=size(scene(40),1072)[:602,154:918]
 over(surf,np.dstack((shot,rect(764,602,161))),130,122,1-ease(u,.39,.78))
 ico[:,:,:3]=surf
 center(a,size(ico,w),800,450+int(w*.084)-int(116*p))
 center(a,size(word,640),800,579,ease(u,.68,.96))
 return a
def flow(t):
 if t<3.3:return browse(t)
 if t<3.66:return wipe(browse(t),episodes(t-3.54),clock(t,3.3,3.66))
 if t<5.34:return episodes(t-3.54)
 if t<7.48:return media(t-5.34)
 if t<7.83:
  u=clock(t,7.48,7.83)
  return blend(cam(media(2.14),800,450,1+.58*u),finish(0),ease(u,.46,1))
 return finish(t-7.83)
fonts='/System/Library/Fonts/Supplemental/'
cream=(183,237,253)
@lru_cache(None)
def letter(txt,font,sz,color):
 ft=ImageFont.truetype(fonts+font,sz)
 l,t,r,b=ft.getbbox(txt)
 im=Image.new('RGBA',(r-l+12,b-t+12))
 ImageDraw.Draw(im).text((6-l,6-t),txt,font=ft,fill=(*color,255))
 return np.array(im)
def tilt(pic,degrees):
 h,w=pic.shape[:2]
 m=cv.getRotationMatrix2D((w/2,h/2),degrees,1)
 m[:,2]+=[h*.2,w*.2]
 return cv.warpAffine(rgba(pic),m,(int(w+h*.4),int(h+w*.4)))
def paper(img,i):
 rng=np.random.default_rng(i//2)
 grain=rng.normal(0,8,(H//2,W//2)).astype(np.int16)
 return cv.add(img,cv.cvtColor(cv.resize(grain.astype(np.float32),(W,H)),cv.COLOR_GRAY2BGR),dtype=cv.CV_8U)
def collage(t):
 k=int(t*12)
 if t<1.98:
  f=scene(30)
  bg=cam(f,238,201,3.45+t*.22,793,640)
  gray=cv.cvtColor(bg,cv.COLOR_BGR2GRAY)
  a=cv.applyColorMap(gray,cv.COLORMAP_OCEAN)
  a=blend(a,bg,.43)
  if t>.07:
   text=size(letter('Where','Georgia Italic.ttf',233,cream),int(970+90*ease(t,.07,.4)))
   center(a,tilt(text,5),787,213)
  for j,ch in enumerate('WAS I?'):
   if ch==' ' or t<.4+j*.074:continue
   col=[(37,62,248),cream,(201,183,142)][j%3]
   glyph=letter(ch,'Impact.ttf' if j%2==0 else 'Georgia Bold.ttf',154,(15,19,23))
   tile=np.full((glyph.shape[0]+20,glyph.shape[1]+20,4),(*col,255),np.uint8)
   tile[10:-10,10:-10,:3]=np.where(glyph[:,:,3:]>90,glyph[:,:,:3],tile[10:-10,10:-10,:3])
   center(a,tilt(tile,[-8,8,-5,0,9,-7][j]+k%3),430+j*151,714+10*(j%2))
  if t>1.34:
   p=clock(t,1.34,1.98)
   for j in range(5):
    y=j*180
    x=int(W*ease(p,j*.10,j*.1+.56))
    a[y:y+180,:x]=browse(1.75)[y:y+180,:x]
  return paper(a,k)
 if t<3.22:
  a=browse(1.75+(t-1.98)*1.18)
  return a
 if t<4.59:return episodes(.43+(t-3.22))
 if t<5.45:
  a=blank([(42,58,228),(11,11,11),cream][min(2,int((t-4.59)*6))])
  text=letter('3:23','Georgia Italic.ttf',518,(14,16,21) if t>=4.59+2/6 else cream)
  center(a,size(text,int(1180+170*(t-4.59))),800,422)
  return paper(a,k)
 if t<7.64:return media(t-5.45)
 if t<8.54:
  u=clock(t,7.64,8.54)
  a=blank(cream)
  pic=media(2.19)
  for j in range(-1,2):
   w=int(mix(1600,512,u))
   center(a,tilt(size(pic,w),j*6*u),800+j*(w+18),450+j*38*u)
  return paper(a,k)
 if t<8.8:
  z=clock(t,8.54,8.8)
  a=blank(cream)
  center(a,size(media(2.19),int(512+1900*z)),800,450)
  return paper(blend(a,finish(0),z),k)
 return finish(t-8.8)
if __name__=="__main__":
 fn=collage if art else flow
 if len(sys.argv)>3:
  samples=[cv.resize(fn(float(t)),(340,191),interpolation=cv.INTER_AREA) for t in sys.argv[3:]]
  cv.imwrite(str(D/(sys.argv[2]+'-sheet.jpg')),np.vstack([np.hstack(samples[i:i+4]) for i in range(0,len(samples),4)]))
 else:
  for i in range(319 if art else 291):
   sys.stdout.buffer.write(fn(i/30).tobytes())
