"""Hardware edit. Run from repo root with local V2 frames and mode archive, clean or polish.
BGR24, 1600x900 at 30 fps. Optional sample times make a review sheet.
"""
import sys,json
from functools import lru_cache
import numpy as np
import cv2 as cv
from Editorial import (W,H,D,load,rect,center,over,blank,cam,scene,player,screen,icon,
 label,letter,cream,tilt,paper,finish,card,size,ease,clock,mix,blend,collage,detail,phone,rgba)
from Across import roku,desk,ink,red,blue
android=load("build/qc/android-detail.png")[:,:,:3]
ivory=(220,238,246)
polish=sys.argv[2]=='polish'
clean=polish or sys.argv[2]=='clean'
if clean:
 blue=(242,231,220)
 ivory=(241,243,245)
silver=(187,192,196)
black=(14,14,15)
mobile=load('build/qc/iPhone 18 Pro-search-results.png')[:,:,:3]
mac=load(D/'mac.png')
points=np.float32(json.loads((D/'mac.json').read_text()))
def rr(a,x,y,w,h,r,c):
 b=np.full((h,w,4),(*c,255),np.uint8)
 b[:,:,3]=rect(w,h,r)
 over(a,b,x,y)
def dot(a,x,y,r,c):
 cv.circle(a,(x,y),r,c,-1,cv.LINE_AA)
def caption(txt,sz,c=ink):
 if not clean:return letter(txt,'Georgia Italic.ttf',sz,c)
 g=label(txt,44 if sz<70 else 59).copy()
 g[:,:,:3]=c
 return g
def title(a,txt,x,y,sz=48,c=ink):
 center(a,caption(txt,sz,c),x,y)
def macbook(display):
 b=mac.copy()
 h,w=display.shape[:2]
 transform=cv.getPerspectiveTransform(np.float32([[0,0],[w,0],[w,h],[0,h]]),points)
 cv.warpPerspective(rgba(display),transform,(2200,1500),dst=b,borderMode=cv.BORDER_TRANSPARENT)
 return b[176:1340,452:2010]
def macscene(t):
 pic=screen.copy()
 pic[320:1000,:200]=pic[384:1064,:200]
 pic[973:1050,:200]=pic[951:952,:200]
 pic[12:89,125:190]=pic[12:89,121:122]
 for j,col in enumerate([(86,88,246),(47,189,248),(71,191,57)]):
  dot(pic,34+26*j,43,12,col)
 n=[630,644,652,661,672,684,694][int(ease(t,.05,.67)*6)]
 if t<.71:
  pic[153:204,n:716]=pic[153:204,720:721]
  pic[160:198,n:n+3]=(255,147,55)
 pic[224:,206:]=blend(np.full_like(pic[224:,206:],(19,16,15)),pic[224:,206:],ease(t,.57,.99))
 a=blank(blue)
 p=clock(t,.52,1.16)
 # Move a detached search field to its true location in the window.
 panel=pic.copy()
 if p<1:panel[145:216,570:1435]=panel[135:136,570:1435]
 card(a,panel,800,450,1320,25)
 if p<1:
  a=blend(blank(blue),a,ease(p,.6,1))
  card(a,pic[151:207,578:1428],mix(800,876,p),mix(450,169,p),mix(1190,624,p),int(mix(20,14,p)))
 if t>1.48:
  v=ease(t,1.48,1.91)
  x,y=int(1070-524*v),int(189+205*v)
  pts=np.int32([[0,0],[0,34],[9,25],[16,39],[23,36],[16,23],[30,23]])+np.int32([x,y])
  cv.polylines(a,[pts],True,(245,245,245),5,cv.LINE_AA)
  cv.fillPoly(a,[pts],(7,7,7))
 if t<1.96:return a
 # Complete app window remains inside frame during the pullback.
 desktop=cv.resize(desk,(1600,1000))
 card(desktop,pic,800,456,1360,18)
 device=macbook(desktop)
 u=clock(t,1.96,2.63)
 end=blank(blue)
 center(end,size(device,1060),800,450)
 if u>=1:return end
 # Move the entire window into the actual projected desktop corners.
 start=np.float32([[140,37.5],[1460,37.5],[1460,862.5],[140,862.5]])
 panel=np.float32([[120,31],[1480,31],[1480,881],[120,881]])
 m=cv.getPerspectiveTransform(np.float32([[0,0],[1600,0],[1600,1000],[0,1000]]),points)
 target=(cv.perspectiveTransform(panel[None],m)[0]-[452,176])*1060/1558+[270,54]
 mat=cv.getPerspectiveTransform(start,np.float32((1-u)*start+u*target))
 layer=rgba(a)
 layer[:,:,3]=0
 layer[38:863,140:1460,3]=rect(1320,825,25)
 bare=blank(blue)
 center(bare,size(macbook(desktop if u>.99 else cv.resize(desk,(1600,1000))),1060),800,450)
 base=blend(blank(blue),bare,ease(u,.36,1))
 over(base,cv.warpPerspective(layer,mat,(W,H)),0,0)
 return base
def handset(src,duo=False,land=False):
 w,h=(2034,1398) if duo else (2622,1206)
 if not land:w,h=h,w
 r=150 if duo else 152
 b=np.zeros((h+116,w+116,3),np.uint8)
 for k,col in [(7,(46,44,43)),(12,silver),(15,(92,86,82)),(24,(201,203,211)),(27,(8,7,7))]:
  rr(b,k,k,w+116-2*k,h+116-2*k,r+58-k,col)
 card(b,src,w/2+58,h/2+58,w,r)
 if duo:
  x,y=(187,190) if land else (w-71,187)
  dot(b,x,y,55,(2,2,2));dot(b,x,y,23,(19,15,12));dot(b,x-7,y-7,5,(76,55,37))
 elif land:rr(b,96,h//2-122,96,360,47,(0,0,0))
 else:rr(b,w//2-122,96,360,96,47,(0,0,0))
 return np.dstack((b,rect(w+116,h+116,r+58)))
phones=[handset(mobile),handset(phone,True)]
def pair(u):
 a=blank(ivory)
 for j,(pic,x,w,txt) in enumerate(zip(phones,[524,1042],[346,495],['iPhone','iPhone Duo'])):
  p=clock(u,j*.13,.46+j*.13)
  y=406
  if p>0:
   scale=.86+.14*p
   center(a,size(pic,w*scale),x,y,p)
   center(a,caption(txt,51),x,y+418,p)
 return a
def desktop_frame(pic):
 a=desk.copy()
 over(a,label(chr(0xf8ff),21),17,2)
 card(a,pic,800,415,1200,16)
 return a

def selection(t):
 pic=screen.copy()
 pic[320:1000,:200]=pic[384:1064,:200]
 pic[973:1050,:200]=pic[951:952,:200]
 pic[12:89,125:190]=pic[12:89,121:122]
 lights(pic)
 a=desktop_frame(pic)
 v=ease(t,.38,1.57)
 x,y=int(818-252*v),int(159+234*v)
 pts=np.int32([[0,0],[0,31],[9,23],[14,35],[20,32],[15,21],[26,21]])+np.int32([x,y])
 cv.polylines(a,[pts],True,(245,245,245),5,cv.LINE_AA)
 cv.fillPoly(a,[pts],(7,7,7))
 if 1.57<t<2.02:
  p=ease(t,1.57,2.02)
  b=a.copy()
  cv.circle(b,(x,y),int(12+35*p),ivory,3,cv.LINE_AA)
  a=blend(a,b,1-p)
 return a

def lights(pic):
 for j,col in enumerate([(86,88,246),(47,189,248),(71,191,57)]):
  dot(pic,34+26*j,43,12,col)

@lru_cache(None)
def mobile_stage(state):
 a=blank(ivory)
 for j,(name,x,w) in enumerate([('iPhone 18 Pro',524,346),('iPhone Duo',1042,495)]):
  src=load('build/qc/'+name+('-home.png' if state==0 else '-search-results.png'))[:,:,:3]
  if state and j:
   padded=np.zeros_like(src)
   center(padded,size(src,src.shape[1]*.93),src.shape[1]/2,src.shape[0]/2+12)
   src=padded
  center(a,size(handset(src,j==1),w),x,406)
  title(a,['iPhone','iPhone Duo'][j],x,824,51)
 return a

def navigate(t):
 if t<.94:
  a=mobile_stage(0).copy()
  p=ease(t,.53,.94)
  for x,y in [(631,714),(1180,693)]:
   b=a.copy()
   cv.circle(b,(x,y),int(8+24*p),ivory,3,cv.LINE_AA)
   a=blend(a,b,4*p*(1-p))
  return a
 return blend(mobile_stage(0),mobile_stage(1),ease(t,.94,1.13))

@lru_cache(None)
def hero(k):
 im=cv.resize([android,roku,detail][k],(1660,934))
 # Use the clean central area from the same show page on all TVs.
 pic=load('build/qc/iPhone Duo-recheck-detail.png')[:,:,:3]
 h=[525,525,380][k]
 art=size(pic[:,210:1120],935)
 top=177
 art=art[top:top+h]
 yy,xx=np.mgrid[:h,:1660]
 bg=np.zeros((h,1660,3),np.uint8)
 bg[:]=(17,15,14)
 bg[:,725:]=art
 alpha=ease(xx,725,948)*ease(1660-xx,0,238)*ease(h-yy,0,65)
 bg=(bg*alpha[:,:,None]+np.array([17,15,14])*(1-alpha[:,:,None])).astype(np.uint8)
 # Preserve platform captions, actions, season selections and episode rows.
 # Isolate bright lettering from the old art, preserving native button fills.
 gray=cv.cvtColor(im[:h],cv.COLOR_BGR2GRAY)
 base=cv.morphologyEx(gray,cv.MORPH_OPEN,np.ones((11,11),np.uint8))
 key=np.clip((gray.astype(float)-base)/(240.-base.clip(max=225)),0,1)
 text_end=[718,804,816][k]
 lo,hi=[(231,374),(257,381),(112,265)][k]
 body=(yy>=lo)&(yy<hi)&(xx<text_end)
 bg[body]=np.maximum(bg[body],(key[body,None]*242).astype(np.uint8))
 logo=(xx<445)&(yy<lo)
 bg[logo & (gray>96)]=im[:h][logo & (gray>96)]
 buttons=[[(45,255,119),(175,255,101),(288,255,110)],[(54,255,123),(194,255,116)],[(54,185,147),(214,185,122),(349,185,54)]]
 for x,y,w in buttons[k]:
  x,y,w=[round(v*1660/1072) for v in (x,y,w)]
  mask=rect(w,57,28)>0
  bg[y:y+57,x:x+w][mask]=im[y:y+57,x:x+w][mask]
 if k==0:
  credits=(yy>=460)&(yy<504)&(xx<525)&(gray>69)
  bg[credits]=im[:h][credits]
 im[:h]=bg
 return im

@lru_cache(None)
def controller(k):
 b=np.zeros((820,230,3),np.uint8)
 rad=[109,64,39][k]
 rr(b,0,0,230,820,rad,(38,36,36))
 rr(b,3,3,224,808,rad-3,[(236,237,236),(47,43,40),(212,215,217)][k])
 light=(245,246,247)
 dark=(28,25,24)
 def key(x,y,r,s='',col=dark,sz=31):
  dot(b,x,y+3,r+2,(11,10,10))
  dot(b,x,y-1,r,tuple(min(255,i+34) for i in col))
  dot(b,x,y+1,r-1,col)
  if s:center(b,label(s,sz),x,y)
 def line(x,y,pts):
  cv.polylines(b,[np.int32(pts)+[x,y]],False,light,5,cv.LINE_AA)
 def power(x,y):
  cv.ellipse(b,(x,y),(13,13),0,-58,238,light,4,cv.LINE_AA)
  cv.line(b,(x,y-16),(x,y-2),light,4,cv.LINE_AA)
 def home(x,y):
  line(x,y,[(-16,0),(0,-14),(16,0)])
  line(x,y,[(-11,-3),(-11,12),(11,12),(11,-3)])
 def play(x,y):
  cv.fillPoly(b,[np.int32([[-16,-13],[-16,13],[1,0]])+[x,y]],light)
  for d in [6,15]:line(x,y,[(d,-11),(d,11)])
 def pad(y,r):
  key(115,y,96)
  key(115,y,r,col=(40,36,35))
  for dx,dy in [(0,1),(0,-1),(1,0),(-1,0)]:dot(b,115+dx*80,y+dy*80,4,light)
 if k==0:
  pad(130,54)
  for i,s in enumerate(['←','','','≡','−','+','','']):
   x,y=69+i%2*92,300+i//2*85
   key(x,y,33,s,(69,67,63))
  home(69,385);power(69,555);play(161,555)
  for i,c in enumerate([(70,69,223),(90,165,55),(244,127,57),(15,191,255)]):
   dot(b,152+i%2*17,293+i//2*16,7,c)
  for x in [67,163]:rr(b,x-40,631,80,49,24,dark)
  center(b,label('TV',20),67,655);center(b,label('CC',20),163,655)
  dot(b,115,740,5,dark)
 elif k==1:
  key(115,48,24,col=(45,41,173));power(115,48)
  key(59,118,33,'←');key(171,118,33);home(171,118)
  for dx,dy,w,h in [(80,169,70,196),(17,232,196,70)]:rr(b,dx,dy,w,h,17,(159,65,115))
  key(115,267,36,'OK',(125,47,92),24)
  for i in range(4):
   p=np.array([[-10,5],[0,-5],[10,5]])
   for _ in range(i):p=np.c_[-p[:,1],p[:,0]]
   line(115+[0,70,0,-70][i],267+[-70,0,70,0][i],p)
  for i,s in enumerate(['↶','●','✳','«','','»']):
   key(46+69*(i%3),414+76*(i//3),29,s)
  play(115,490)
  for i,s in enumerate(['1','2','3','4']):
   x,y=65+100*(i%2),590+65*(i//2)
   rr(b,x-43,y-23,86,46,17,(194,195,198))
   center(b,size(letter(s,'Arial Bold.ttf',24,dark),14),x,y)
  center(b,label('Roku',34),115,754)
 else:
  key(176,54,26);power(176,54);pad(196,65)
  for x,y in [(66,362),(164,362),(66,461),(66,560)]:key(x,y,38)
  line(66,362,[(7,-15),(-8,0),(7,15)])
  cv.rectangle(b,(147,350),(181,372),light,4,cv.LINE_AA)
  line(164,362,[(-8,16),(8,16)])
  play(66,461)
  line(66,560,[(-15,-4),(-7,-4),(1,-12),(1,12),(-7,4),(-15,4),(-15,-4)])
  line(66,560,[(8,-6),(20,6)]);line(66,560,[(8,6),(20,-6)])
  rr(b,126,424,76,177,38,dark)
  for y,s in [(463,'+'),(561,'−')]:center(b,label(s,40),164,y)
  dot(b,115,728,5,dark)
 shade=np.interp(np.arange(230),[0,7,19,60,188,218,229],[.54,1.08,.95,1.04,.94,.81,.49])
 b=np.clip(b*shade[None,:,None],0,255).astype(np.uint8)
 return tilt(size(np.dstack((b,rect(230,820,rad))),134),-6)

def remote(a,x,y,k):
 if polish:
  pic=controller(k)
  shadow=pic.copy()
  shadow[:,:,:3]=0
  shadow[:,:,3]=cv.GaussianBlur(pic[:,:,3],(31,31),7)
  center(a,shadow,x+4,y+9,.2)
  center(a,pic,x,y)
  return
 # Distinct streaming remote silhouettes, drawn at 2x.
 b=blank((0,0,0))[:820,:230].copy()
 body=[(222,223,222),(32,28,26),(193,196,202)][k]
 rad=[100,64,40][k]
 rr(b,4,4,222,812,rad,black)
 rr(b,9,9,212,802,rad-5,body)
 if k==0:
  dot(b,115,140,90,(75,75,76));dot(b,115,140,53,(225,226,225))
  for j in range(4):
   for x1 in [69,161]:dot(b,x1,319+86*j,33,(94,92,86))
  for x1 in [69,161]:rr(b,x1-38,652,76,41,20,(72,72,74))
 elif k==1:
  for x1 in (65,165):dot(b,x1,85,30,(61,58,54))
  for dx,dy,w,h in [(80,150,70,196),(17,213,196,70)]:rr(b,dx,dy,w,h,17,(147,54,102))
  dot(b,115,248,34,(100,43,72))
  for i in range(3):
   for x1 in (47,115,183):dot(b,x1,406+i*64,24,(76,71,66))
  for i in range(2):
   for x1 in (66,164):rr(b,x1-40,609+i*64,80,42,13,ivory)
  center(b,label('Roku',32),115,768)
 else:
  dot(b,169,61,23,black)
  dot(b,115,198,95,black);dot(b,115,198,68,(56,56,57));dot(b,115,198,64,black)
  for x1,y1 in [(67,367),(163,367),(67,466),(67,561)]:dot(b,x1,y1,38,black)
  rr(b,127,431,72,166,36,black)
  for s,x1,y1 in [('<',67,367),('+',163,470),('−',163,558),('Ⅱ',67,466)]:center(b,label(s,31),x1,y1)
 center(a,tilt(size(np.dstack((b,rect(230,820,rad))),119),-7),x,y)
TV_CENTER=758
def tv(a,src,k,w=1072,cy=420):
 h=round(w*9/16);x=TV_CENTER-w//2;y=cy-h//2
 frame=[(36,35,35),black,(21,21,19)][k]
 bottom=y+h+10
 if k==0:
  for side in (-1,1):
   xx=TV_CENTER+side*int(w*.36)
   cv.line(a,(xx,bottom-4),(xx+side*63,bottom+49),frame,14,cv.LINE_AA)
 elif k==1:
  rr(a,671,bottom-3,174,54,5,frame)
  rr(a,509,bottom+44,498,15,6,frame)
 else:
  for side in (-1,1):
   xx=TV_CENTER+side*int(w*.41)
   rr(a,xx-6,bottom-4,12,46,2,frame)
   rr(a,xx-69,bottom+36,138,10,4,frame)
  rr(a,705,bottom+14,106,32,10,black)
  dot(a,796,bottom+30,2,ivory)
 rr(a,x-12,y-12,w+24,h+24,11,frame)
 a[y:y+h,x:x+w]=cv.resize(src,(w,h),interpolation=cv.INTER_AREA)
 remote(a,1440,455,k)
def tvshot(k,p):
 a=blank([ivory,(235,227,235) if clean else (193,174,204),blue][k])
 im=hero(k).copy() if polish else [android,roku,detail][k].copy()
 if k==2:
  x=int(77+377*(ease(p,.05,.36)+ease(p,.44,.77)))
  ring=rect(364,210,21)-cv.copyMakeBorder(rect(350,196,15),7,7,7,7,0)
  im[468:678,x:x+364][ring>0]=255
 tv(a,im,k)
 title(a,['Android TV','Roku','Apple TV'][k],TV_CENTER,845,57)
 if k==2 and p>.92:
  u=clock(p,.92,1.56)
  a=blend(a,blank(ink),ease(u,.05,.6))
  card(a,blend(im[474:670,838:1186],cv.resize(scene(5),(348,196)),ease(u,.16,.51)),mix(875,800,u),mix(488,450,u),mix(225,1612,u),int(8*(1-u)))
 return a
def fit(f,w,h):
 a=np.zeros((h,w,3),np.uint8)
 center(a,size(f,min(w,round(h*16/9))),w/2,h/2)
 return a
def playback(u):
 f=scene(min(40,5+int(u*19)))
 p=clock(u,.35,1.13)
 a=blank(ivory)
 src=handset(player(f,ease(u,.96,1.38)),True,True)
 center(a,size(src,1050),800,430)
 title(a,'iPhone Duo',800,840,51)
 return blend(cam(f,456,256.5,1.76),cam(a,800,430,mix(1.633,1,p),800,mix(450,430,p)),ease(p,.51,.95))
def reel(u):
 j=min(4,int(u/.65))
 a=blank([blue,(147,176,221),ivory,(193,174,204),blue][j])
 f=scene(min(40,5+int(u*11)))
 if clean:
  a=blank((241,243,245))
  f=f.copy()
  # Identical progress overlay on all five screens for an editorial match cut.
  fade=np.linspace(1,.24,124)[:,None,None]
  f[-124:]=(f[-124:]*fade).astype(np.uint8)
  cv.line(f,(42,473),(870,473),(104,104,104),5,cv.LINE_AA)
  cv.line(f,(42,473),(164,473),(255,255,255),5,cv.LINE_AA)
  dot(f,164,473,8,(255,255,255))
  over(f,label('3:23',32),38,421)
 if j==0:
  if polish:
   win=np.full((1094,1800,3),19,np.uint8)
   win[82:]=size(f,1800)
   lights(win)
   center(win,label('BlackBox',31),900,41)
   return desktop_frame(win)
  center(a,size(macbook(fit(f,1600,1000)),877),852,377)
 elif j==1:
  center(a,size(handset(fit(f,2622,1206),False,True),1090),769,403)
 else:tv(a,f,j-2,866,405)
 title(a,['Mac','iPhone','Android TV','Roku','Apple TV'][j],TV_CENTER if j>=2 else 769 if j==1 else 800,797,96)
 return a
def product(t):
 if polish and t<2.26:return navigate(t)
 if polish and t<4.54:return selection(t-2.26)
 if t<3.1:return macscene(t)
 if t<4.54:return pair(t-3.1)
 if t<5.54:return tvshot(0,0)
 if t<6.54:return tvshot(1,0)
 if t<8.1:return tvshot(2,t-6.54)
 if t<10.1:return playback(t-8.1)
 if t<13.35:
  a=reel(t-10.1)
  u=clock(t,12.94,13.35)
  if not u:return a
  return blend(cam(a,758,405,1+.92*u,758+42*u,405+45*u),finish(0),ease(u,.7,1))
 a=finish(t-13.35)
 center(a,label('Pick up where you left off.',39),800,683,ease(t,14.17,14.49))
 return a
def render(t):
 if clean:return product(t)
 if t<1.35:return collage(t)
 if t<1.97:
  a=collage(1.33);b=macscene(0)
  for j in range(5):
   n=int(1600*ease(t,1.35+.05*j,1.77+.05*j))
   a[j*180:(j+1)*180,:n]=b[j*180:(j+1)*180,:n]
  return a
 if t<5.06:return macscene(t-1.97)
 if t<6.51:return pair(t-5.06)
 if t<7.51:return tvshot(0,0)
 if t<8.51:return tvshot(1,0)
 if t<10.07:return tvshot(2,t-8.51)
 if t<11.98:return playback(t-10.07)
 if t<12.58:
  a=blank(red if t<12.17 else ink)
  center(a,letter('3:23','Georgia Italic.ttf',444,cream),800,418)
  return paper(a,int(t*12))
 if t<15.83:
  a=reel(t-12.58)
  u=clock(t,15.48,15.83)
  return blend(cam(a,758,405,1+.92*u,758+42*u,405+45*u),finish(0),ease(u,.7,1)) if u else a
 a=finish(t-15.83)
 center(a,label('Pick up where you left off.',39),800,683,ease(t,16.65,16.97))
 return a
if __name__=='__main__':
 if len(sys.argv)>3:
  pics=[cv.resize(render(float(t)),(354,199),interpolation=cv.INTER_AREA) for t in sys.argv[3:]]
  cv.imwrite(str(D/'device-review.jpg'),np.vstack([np.hstack(pics[i:i+4]) for i in range(0,len(pics),4)]))
 else:
  for i in range(465 if clean else 540):sys.stdout.buffer.write(render(i/30).tobytes())
