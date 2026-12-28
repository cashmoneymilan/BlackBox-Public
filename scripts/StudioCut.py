"""Run Studio.py first. Supply a private folder with the same V2 clip and native.png captured on black."""
import cv2 as cv, numpy as np, json, sys
from pathlib import Path
from PIL import Image,ImageDraw,ImageFont
from functools import lru_cache
cv.setNumThreads(4)
D=Path('build/qc/film')
W,H=1920,1080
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
y,x=np.ogrid[:H,:W]
light=np.exp(-((x-960)/820)**2-((y-758)/310)**2)
bg=np.uint8(np.array([9,6,5])+light[:,:,None]*[85,44,15]+np.exp(-((y-830)/80)**2)[:,:,None]*[12,7,4])
icon=rgba(load('Streamline/Resources/Assets.xcassets/AppIcon.appiconset/ios-marketing-1024-1.png'))
icon[:,:,3]=rect(1024,1024,201)
word=load('Roku/images/Word.png')
native=cv.resize(load(D/'native.png')[:,:,:3],(1200,824))
screen=load('build/qc/mac-search-results-21131.png')[:,:,:3]
screen=cv.resize(screen,(1800,1125))
detail=cv.resize(load('build/qc/tv-ArcherDetail.png')[:,:,:3],(1660,934))
devices={}
for k in ['mac','tv','phone']:
 p=load(D/(k+'.png'))
 corners=np.float32(json.loads((D/(k+'.json')).read_text()))
 devices[k]=p,corners
def device(dst,k,content,cx,cy,w):
 p,corners=devices[k]
 scale=w/(corners[1,0]-corners[0,0])
 off=np.array([cx,cy])-corners.mean(0)*scale
 lo=np.maximum(0,np.floor(off)).astype(int)
 hi=np.minimum([W,H],np.ceil(off+np.array([2200,1500])*scale)).astype(int)
 if np.any(hi<=lo):return
 box=tuple(map(int,hi-lo))
 base=cv.warpAffine(p,np.float32([[scale,0,off[0]-lo[0]],[0,scale,off[1]-lo[1]]]),box)
 h,b=content.shape[:2]
 tr=cv.getPerspectiveTransform(np.float32([[0,0],[b,0],[b,h],[0,h]]),np.float32(corners*scale+off-lo))
 layer=rgba(content)
 layer[:,:,3]=rect(b,h,int(b*{'phone':.055,'mac':.009,'tv':.003}[k]))
 projected=cv.warpPerspective(layer,tr,box)
 area=base[:,:,:3].copy()
 over(area,projected,0,0)
 base[:,:,:3]=area
 over(dst,base,*lo)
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
def trio(dst,frame,z):
 for k,x,y,w in [('tv',987,445,840),('mac',408,692,566),('phone',1520,787,482)]:
  pic=frame
  if k!='tv':
   pic=np.zeros((750 if k=='mac' else 824,1200,3),np.uint8)
   y0=(len(pic)-675)//2
   pic[y0:y0+675]=cv.resize(frame,(1200,675))
  device(dst,k,pic,960+(x-960)*z,540+(y-540)*z,w*z)
def cut(t):
 a=bg.copy()
 if t<2.75:
  f=scene(min(40,5+int(t*15)))
  trio(a,f,1.0-.06*ease(t,0,2.6))
  center(a,label('Pause on Mac. Resume anywhere.',77),960,116,ease(t,.1,.43))
  return cv.convertScaleAbs(a,alpha=1-ease(t,2.57,2.75))
 if t<8.45:
  t-=2.75
  shift=ease(t,2.3,3.15)
  if shift<1:
   m=screen.copy()
   u=ease(t,.07,.92)
   if t<1:
    n=[630,644,652,661,672,684,694][int(u*6)]
    m[153:204,n:715]=m[153:204,720:721]
    m[160:198,n:n+3]=[255,147,55]
   if t<1.16:
    part=m[226:,206:]
    cv.addWeighted(part,ease(t,.81,1.16),np.full_like(part,(19,16,15)),1-ease(t,.81,1.16),0,dst=part)
   if t>1:
    v=ease(t,1,1.86)
    xx,yy=int(948-405*v),int(198+328*v)
    pts=np.int32([[0,0],[0,36],[9,27],[16,42],[23,38],[16,24],[29,24]])+[xx,yy]
    pts=pts.astype(np.int32)
    cv.polylines(m,[pts],True,(255,255,255),6,cv.LINE_AA)
    cv.fillPoly(m,[pts],(6,6,8))
    if 1.9<t<2.17:cv.circle(m,(xx,yy),int(120*(t-1.9)),(255,255,255),2,cv.LINE_AA)
   z=ease(t,.8,2.32)
   device(a,'mac',m,1070-100*z-2370*shift,950-552*z,2640-1590*z)
  if shift>0:
   d=detail.copy()
   xx=int(81+376*ease(t,3.26,3.59)+376*ease(t,3.86,4.21))
   boundary=rect(362,204,21)-cv.copyMakeBorder(rect(350,192,15),6,6,6,6,0)
   d[469:673,xx:xx+362][boundary>0]=255
   z=ease(t,3.4,4.9)
   device(a,'tv',d,950-237*z+2190*(1-shift),454-70*z,1380+780*z)
   p=ease(t,4.84,5.7)
   if p:device(a,'phone',player(scene(4+int(p*9)),0),958,529,430+1870*p)
  return cv.convertScaleAbs(a,alpha=ease(t,0,.17))
 if t<11.08:
  p=ease(t,8.45,9.43)
  device(a,'phone',player(scene(min(40,13+int((t-8.45)*19))),ease(t,9.06,9.4)),960,540,2300-1020*p)
  return a
 if t<13.56:
  f=scene(min(40,6+int((t-11.08)*16))).copy()
  cv.line(f,(30,476),(880,476),(63,61,62),6)
  cv.line(f,(30,476),(155,476),(255,255,255),6)
  cv.circle(f,(155,476),10,(255,255,255),-1,cv.LINE_AA)
  over(f,label('3:23',33),32,418)
  trio(a,f,1-.04*ease(t,11.08,13.56))
  center(a,label('Resume from 3:23',76),960,128)
  return a
 z=ease(t,13.56,14.17)
 glass=icon.copy()
 shot=cv.resize(scene(40),(764,600))
 face=glass[:,:,:3].copy()
 over(face,np.dstack((shot,rect(764,600,173))),130,125,1-z)
 glass[:,:,:3]=face
 center(a,size(glass,1390-1080*z),960,540-135*z)
 center(a,size(word,808),960,698,ease(t,14.09,14.36))
 center(a,label('A media player that syncs across devices.',42),960,827,ease(t,14.19,14.49))
 return a
if len(sys.argv)>2:
 frames=[cv.resize(cut(float(t)),(448,252),interpolation=cv.INTER_AREA) for t in sys.argv[2:]]
 cv.imwrite(str(D/'proof.jpg'),np.vstack([np.hstack(frames[i:i+3]) for i in range(0,len(frames),3)]))
else:
 for i in range(465):sys.stdout.buffer.write(cut(i/30).tobytes())
