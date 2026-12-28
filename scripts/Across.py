"""16s editorial cut. Use the same local media as Editorial.py plus the platform QA captures."""
import sys
from math import sin,cos
import cv2 as cv
import numpy as np
from Editorial import (W,H,D,load,rect,center,over,blank,cam,scene,player,screen,icon,
 label,letter,cream,tilt,paper,finish,card,size,ease,clock,mix,blend,collage,episodes,detail,phone)
ink=(19,17,15)
red=(36,58,231)
blue=(204,164,121)
roku=cv.resize(load('build/retro/roku-detail.jpg')[:,:,:3],(1600,900))
android=cv.resize(load('build/qc/android-archer2.png')[:,:,:3],(1600,900))
wall=cv.resize(load(D/'wallpaper.png')[:,:,:3],(1600,1600))[380:1280].copy()
dock=[load(D/(i+'.png')) for i in ('Mail','Calendar','Photos','Notes','Music')]+[icon]
def tag(a,name,x,y,angle=3,c=cream,sz=43):
 text=letter(name,'Georgia Italic.ttf',sz,ink)
 h,w=text.shape[:2]
 q=np.full((h+21,w+40,4),(*c,255),np.uint8)
 q[10:h+10,20:w+20,:3]=np.where(text[:,:,3:]>95,text[:,:,:3],q[10:h+10,20:w+20,:3])
 center(a,tilt(q,angle),x,y)
def desktop():
 a=wall.copy()
 over(a,label('BlackBox     File     Edit     View     Window     Help',18),52,4)
 over(a,label('9:41 AM',18),1490,4)
 panel=np.full((84,490,4),196,np.uint8)
 panel[:,:,3]=rect(490,84,23)//2
 center(a,panel,800,849)
 for j,img in enumerate(dock):center(a,size(img,65),608+j*77,848)
 return a
desk=desktop()
def search(u):
 pic=screen.copy()
 pic[320:1000,:200]=pic[384:1064,:200]
 pic[973:1050,:200]=pic[951:952,:200]
 pic[12:89,125:190]=pic[12:89,121:122]
 for j,col in enumerate([(86,88,246),(47,189,248),(71,191,57)]):
  cv.circle(pic,(34+26*j,43),12,col,-1,cv.LINE_AA)
 n=[630,644,652,661,672,684,694][int(ease(u,0,.55)*6)]
 if u<.6:
  pic[153:204,n:716]=pic[153:204,720:721]
  pic[160:198,n:n+3]=(255,147,55)
 pic[224:,206:]=blend(np.full_like(pic[224:,206:],(19,16,15)),pic[224:,206:],ease(u,.41,.87))
 a=desk.copy()
 card(a,pic,800,413,1200,16)
 p=clock(u,.56,1.62)
 a=cam(a,mix(800,800,p),mix(182,450,p),mix(3.23,1,p))
 if 1.24<u<2.14:
  v=ease(u,1.24,1.9)
  x,y=int(888-320*v),int(161+232*v)
  pts=np.int32([[0,0],[0,31],[9,23],[14,35],[20,32],[15,21],[26,21]])+np.int32([x,y])
  cv.polylines(a,[pts],True,(250,250,250),5,cv.LINE_AA);cv.fillPoly(a,[pts],(9,8,7))
 if u<2:return a
 z=clock(u,2,2.95)
 x=mix(444,589,z);y=mix(313,430,z);w=mix(125.3,499,z)
 a=cam(a,444,313,w/125.3,x,y)
 b=cam(phone,149,501,w/216,x,y)
 if u>2.42:
  k=int(1600*ease(u,2.42,2.83))
  a[:,:k]=b[:,:k]
 return a
def titlepass(t):
 # Match on the show's wordmark instead of the outer edge of a device.
 if t<.72:
  a=android;x,y,w=227,156,300;name='Android TV'
 else:
  a=roku;x,y,w=242,176,316;name='Roku'
 z=ease(t,0,1.47)
 # Match title and show the available episodes, excluding the test connection prompt.
 a=np.vstack((a[:326],np.zeros((17,1600,3),np.uint8),a[505:])) if t<.72 else a
 frame=cam(a,x,y,mix(1.48,1.27,z)*300/w,mix(328,285,z),mix(181,157,z))
 tag(frame,name,1380,119,-4 if t<.72 else 3)
 return frame
def fold(f,u):
 # Perspective projection of two rigid display halves around a horizontal hinge.
 a=blank(cream)
 h=743
 angle=.79*(1-ease(u,0,1))
 width=1080
 texture=player(f,ease(u,.26,.84))
 for sign in (-1,1):
  slab=texture[0:412] if sign<0 else texture[412:]
  theta=angle*(.85 if sign<0 else .32)
  v=1/(1-h*.5*sin(theta)/1180)
  dy=sign*h*.5*cos(theta)*v
  half=width/2
  a0=450
  q=np.float32([[800-half,a0],[800+half,a0],[800+half*v,a0+dy],[800-half*v,a0+dy]])
  src=np.float32([[0,0],[1200,0],[1200,412],[0,412]])
  if sign<0:src=src[[3,2,1,0]]
  m=cv.getPerspectiveTransform(src,q)
  cv.polylines(a,[np.int32(q)[[0,3,2,1]]],False,ink,17,cv.LINE_AA)
  cv.warpPerspective(slab,m,(W,H),dst=a,borderMode=cv.BORDER_TRANSPARENT)
 a[448:453,260:1340]=blend(a[444:449,260:1340].copy(),a[452:457,260:1340].copy(),.5)
 tag(a,'iPhone Duo',205,95,4,blue,47)
 return paper(a,int(u*12))
def montage(t):
 j=min(4,int(t*2.5))
 name=['Mac','iPhone','Android TV','Roku','Apple TV'][j]
 f=scene(5+int(t*17))
 # Keep the image and timecode in register while the typography changes.
 color=[cream,blue,red,cream,ink][j]
 fg=cream if j in (2,4) else ink
 a=blank(color)
 typeface=['Georgia Italic.ttf','Impact.ttf','Georgia Bold.ttf','Impact.ttf','Georgia Italic.ttf'][j]
 headline=letter(name,typeface,180,fg)
 center(a,size(headline,min(1360,headline.shape[1]*151/headline.shape[0])),800,109)
 center(a,size(f,1008),800,504)
 center(a,letter('03:23','AmericanTypewriter.ttc',48,fg),800,842)
 return paper(a,int(t*15))
def film(t):
 if t<1.34:return collage(t)
 if t<2:
  a=collage(1.33)
  b=search(0)
  for j in range(5):
   x=int(1600*ease(t,1.34+j*.058,1.76+j*.058))
   a[j*180:(j+1)*180,:x]=b[j*180:(j+1)*180,:x]
  return a
 if t<5:
  a=search(t-2)
  if 3.24<t<4.23:tag(a,'Mac',1403,737,-5)
  if t>=4.57:tag(a,'iPhone',1327,775,4)
  return a
 if t<6.47:return titlepass(t-5)
 if t<8.27:
  u=t-6.47
  a=episodes(u)
  if u<.86:tag(a,'Apple TV',1380,115,-3)
  return a
 if t<9.7:
  f=scene(min(40,5+int((t-8.27)*25)))
  return cam(f,456,256.5,1.76+.14*ease(t,8.27,9.7))
 if t<11.16:
  a=fold(scene(40),t-9.7)
  p=clock(t,9.7,10.24)
  return blend(cam(scene(40),456,256.5,1.90),cam(a,800,450,mix(1.61,1,p)),ease(t,9.7,9.94))
 if t<12:
  a=blank(red if t<11.38 else ink)
  center(a,letter('3:23','Georgia Italic.ttf',428,cream),800,450)
  return paper(a,int(t*12))
 if t<14:
  a=montage(t-12)
  z=clock(t,13.68,14)
  return blend(cam(a,800,504,1+.71*z,800,504-54*z),finish(0),ease(z,.68,1))
 a=finish(t-14)
 center(a,label('Pick up where you left off.',39),800,688,ease(t,14.88,15.2))
 return a
if __name__=='__main__':
 if len(sys.argv)>3:
  pics=[cv.resize(film(float(t)),(336,189),interpolation=cv.INTER_AREA) for t in sys.argv[3:]]
  cv.imwrite(str(D/'across.jpg'),np.vstack([np.hstack(pics[i:i+4]) for i in range(0,len(pics),4)]))
 else:
  for i in range(480):sys.stdout.buffer.write(film(i/30).tobytes())
