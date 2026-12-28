"""Run with the local frame folder, polish, and the directory containing Sound takes.
Pipe the original-size BGR24 frames at 30 fps and mux with mix.wav afterwards.
"""
from pathlib import Path
import sys
import wave
import numpy as np
from DeviceEdit import product

root=Path(sys.argv[3])
rate=48000

def read(name):
    with wave.open(str(root/name)) as src:
        assert (src.getframerate(),src.getnchannels(),src.getsampwidth())==(rate,2,2)
        return np.frombuffer(src.readframes(src.getnframes()),'<i2').reshape(-1,2)/32768.

def mix():
    music=read('scoreBB.wav')
    # Repeat the first phrase before the resolving phrase, splicing at the downbeat.
    bed=np.concatenate([music[:4*rate],music[:10*rate]])
    ramp=np.linspace(0,1,480)[:,None]
    bed[4*rate-480:4*rate]*=1-ramp
    bed[4*rate:4*rate+480]*=ramp
    bed[-rate:]*=np.linspace(1,0,rate)[:,None]
    bed*=1.26
    click=read('fxBB.wav')[int(.88*rate):int(1.23*rate)]
    def cue(time,speed,gain,pan=0):
        src=click if speed>0 else click[::-1]
        pos=np.arange(0,len(src),abs(speed))
        sample=np.column_stack([np.interp(pos,np.arange(len(src)),c) for c in src.T])
        start=round(rate*time)-np.argmax(abs(sample).max(axis=1))
        bed[start:start+len(sample)]+=sample*gain*np.array([1-pan,1+pan])
    cue(.99,1.55,.72,.08)
    cue(2,.81,.58,-.1)
    cue(3.5,1,.86)
    for i,t in enumerate([4,5,6,6.36,6.64]):
        cue(t,[.68,.78,.9,1.14,1.33][i],.53,.14)
    cue(7.12,-.66,.48)
    cue(7.25,.39,.79)
    cue(8.5,1.44,.56)
    for i in range(5):
        cue(9+.5*i,.61+i*.16,.53,(i-2)*.105)
    cue(11.73,-.38,.46)
    cue(12,.32,.9)
    cue(12.11,1.63,.37)
    bed*=min(1,.88/np.max(abs(bed)))
    with wave.open(str(root/'mix.wav'),'wb') as out:
        out.setparams((2,2,rate,0,'NONE',''))
        out.writeframes(np.rint(bed*32767).astype('<i2').tobytes())

def shot(i):
    # Pin the edits to frame boundaries, compress only the dissolves and pullbacks.
    t=i/30
    if i<270:
        return product(float(np.interp(t,
            [0,.965,1.035,2,3.5,4,5,6,6.9,7.25,7.7,8.5,9],
            [0,.94,1.13,2.26,3.83,4.54,5.54,6.54,7.46,8.1,8.45,9.4,10.1])))
    if i<345:
        j,f=divmod(i-270,15)
        return product(10.10001+.65*j+f*(.65 if j<4 else .245)/15)
    return product(float(np.interp(t,[11.5,11.76,12.29,14],[12.95,13.35,14.17,15.5])))

if __name__=='__main__':
    mix()
    for i in range(420):
        sys.stdout.buffer.write(shot(i).tobytes())

