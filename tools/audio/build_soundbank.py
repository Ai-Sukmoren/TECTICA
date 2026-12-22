"""Build the fictional TECTICA mix. Python, SciPy, NumPy, ffmpeg. No downloads.
Run from the Godot project. --proof limits the bank to the Pinewood trial.
Existing CC0 inputs and attributions live in assets/audio/sfx/CREDITS.md.
"""
from pathlib import Path
import math, re, subprocess, sys, zlib
import numpy as np
from scipy import signal
from scipy.io import wavfile

DEST = Path('soundbank')
DEST.mkdir(exist_ok=True)
R = 24000
TAU = 2*np.pi
proof = '--proof' in sys.argv


def reseed(name):
    global rng
    rng = np.random.default_rng(zlib.crc32(name.encode()))


def time(sec):
    return np.arange(round(sec*R))/R


def norm(x):
    return x/max(1e-7, abs(x).max())


def filt(x, lo, hi):
    return signal.sosfilt(signal.butter(2, [lo,hi], fs=R, btype='band', output='sos'), x)


def band(t, lo, hi):
    n = filt(rng.standard_normal(len(t)),lo,hi)
    return n / max(n.std(),1e-7)


def save(key,x,peak=.72):
    x = norm(x)*peak
    x[-120:] *= np.linspace(1,0,120)
    wavfile.write(DEST/(key+'.wav'),R,(x*32767).astype('<i2'))


def loop(key, x, rms):
    x = x - x.mean(axis=0)
    x = np.clip(x*rms/np.sqrt((x*x).mean()),-.94,.94)
    subprocess.run(['ffmpeg','-v','error','-y','-f','f32le','-ar',str(R),'-ac','2','-i','-',
                    '-c:a','libvorbis','-q:a','5',str(DEST/(key+'.ogg'))],
                   input=x.astype('<f4').tobytes(), check=True)


def add(x, start, y, pan=0):
    start=round(start*R)%len(x)
    if x.ndim==2:
        y=y[:,None]*np.sqrt([1-pan,1+pan])
    n=min(len(y),len(x)-start)
    x[start:start+n]+=y[:n]
    x[:len(y)-n]+=y[n:]


def chime(t,hz,life):
    return (np.sin(TAU*hz*t)+.27*np.sin(TAU*hz*2.01*t)*np.exp(-5*t)
            +.12*np.sin(TAU*hz*4.07*t)*np.exp(-11*t))*np.exp(-t/life)*np.minimum(1,t*400)


def score():
    # 16 bars, D minor. The two tails wrap to beat one. No duplicated harmony
    # in the rhythm stem so the crossfade cannot sum correlated peaks.
    reseed('dusk')
    pads=np.zeros((48*R,2))
    rhythm=np.zeros_like(pads)
    for b in range(16):
        at=b*3
        root=[73.416,58.27,87.307,65.406,73.416,58.27,49,55][b//2]
        if b%2==0:
            t=time(7.5)
            env=np.sin(np.pi*t/7.5)**1.8
            for j,r in enumerate([1,2.002,3,4.005]):
                wave=np.sin(TAU*t*root*r+.22*np.sin(TAU*.31*t))
                add(pads,at+.13*j,wave*env*[.45,.5,.23,.10][j],(j-1.5)*.38)
        if b not in [3,7,11,14,15]:
            for k,hz in enumerate([(293.66,440),(349.23,329.63),(220,261.63),(196,220)][b%4]):
                t=time(3.3)
                note=chime(t,hz,.63)*.38
                for tap in range(4):
                    add(pads,at+.375+k*1.125+tap*.5625,note*.4**tap,(-1)**(k+tap)*.38)
        for beat in [0,1.5,2.75,3.5] if b%4!=3 else [0,1.5]:
            t=time(.6)
            sub=np.sin(TAU*(root*t+1.06*(1-np.exp(-t*38))))
            add(rhythm,at+beat*.75,sub*np.exp(-8*t)*.85+band(t,95,370)*np.exp(-23*t)*.13)
        for i in range(8):
            t=time(.21)
            if i%2 or b%4==2:
                add(rhythm,at+i*.375,band(t,1250,5350)*np.exp(-43*t)*.05,(-1)**b*.45)
            if i==4:
                add(rhythm,at+1.52,band(t,170,1650)*np.exp(-19*t)*.14+chime(t,183,.09)*.22)
            if b%4 in [1,2] and i in [0,1,3,4,6]:
                add(rhythm,at+i*.375,chime(t,root*[2,3,4,2,3,3,4,3][i],.061)*.23,.18)
    loop('dusk',pads,.136)
    loop('pulse',rhythm,.115)


def bed(name):
    reseed(name)
    t=time(25)
    out=np.zeros((24*R,2))
    # Two independently moving textures with an equal-power seam.
    limits={'forest':(85,460,1850,5100),'tokyo':(53,200,700,2600),
            'warehouse':(61,250,360,900),'backrooms':(95,185,580,1400),
            'training':(100,420,980,3300)}
    a,b,c,d=limits[name]
    for i in range(2):
        swell=.69+.17*np.sin(t*1.15+i)+.14*np.cos(t*2.56)
        noise=band(t,a,b)*swell+.28*band(t,c,d)*swell**2
        u=np.linspace(0,np.pi/2,R)
        noise[:R]=noise[:R]*np.sin(u)+noise[-R:]*np.cos(u)
        out[:,i]=noise[:-R]
    if name in ['forest','training']:
        for at in [1,1.28,7.9,14.2,14.51,20.6]:
            t=time(.23)
            add(out,at,.22*np.sin(TAU*(rng.uniform(1800,2600)*t-800*t*t+1.3*np.sin(24*t)))
                *np.sin(t*np.pi/.23)**2,.63*math.sin(at))
    if name=='tokyo':
        # Canal wash punctuated by small rising water resonances.
        for at in rng.uniform(0,24,72):
            t=time(.24)
            hz=rng.uniform(310,1050)
            splash=(np.sin(TAU*hz*t*(1+.85*t))+.7*band(t,315,2100))*np.exp(-24*t)*np.minimum(1,t*260)
            add(out,at,.21*splash,rng.uniform(.05,.85))
        # Wheel pairs and overhead motor whine crossing the stereo field.
        for i in range(24):
            t=time(.38)
            add(out,3+i*.324+(i%2)*.025,(chime(t,346,.08)+band(t,130,830)*np.exp(-20*t))
                *np.sin(np.pi*i/24),i/14-.82)
        for i in range(2):
            t=time(10)
            add(out,2+i*.8,np.sin(np.pi*t/10)**2*(band(t,165,550)+.34*np.sin(TAU*(481*t-3*t*t))),i*1.4-.7)
    if name in ['warehouse','backrooms']:
        t=time(24)
        for j,f in enumerate([49,98,147] if name=='warehouse' else [60,120,240]):
            add(out,0,np.sin(TAU*t*f)*(.64+.14*np.sin(TAU*t/4))/(1+j*.48))
        for at in [1,8.4,17,17.24]:
            t=time(1)
            add(out,at,chime(t,940 if name=='warehouse' else 283,.22)*.64,.55*np.sin(at))
    loop(name,out,.125)


def source(key):
    path=Path('assets/audio/sfx')/(key+'.ogg')
    raw=subprocess.check_output(['ffmpeg','-v','error','-i',str(path),'-ac','1','-ar',str(R),'-f','f32le','-'])
    return np.frombuffer(raw,'<f4')


def shots():
    text=Path('scripts/weapons/weapon_data.gd').read_text(encoding='utf8').split('const WEAPONS := {')[1]
    rows=re.findall(r'^\s"([a-z0-9_]+)": \{\s*\n.*?"sound": "([^"]+)"',text,re.M|re.S)
    cache={}
    for key,family in rows:
        if proof and key!='hk33': continue
        reseed(key)
        base=rng.uniform(81,147)
        edge=rng.uniform(490,1840)
        for take in range(3):
            t=time(.54)
            if family=='knife_swing':
                u=(t-.084)*rng.uniform(16,22)
                save(f'{key}_{take}',band(t,edge*.35,edge*2.1)*np.exp(-u*u)+.42*chime(t,base*3,.055),.42)
                continue
            for soft in [False,True]:
                group='shot_suppressed' if soft else family
                k=group+'_'+str(take)
                if k not in cache: cache[k]=source(k)
                rec=cache[k]
                rec=rec[max(0,np.argmax(abs(rec)>.055)-24):]
                transient=np.interp(t*rng.uniform(.96,1.04)*R,np.arange(len(rec)),rec,right=0)
                transient=norm(filt(transient,69,2450 if soft else 6900))*np.exp(-t*8)
                tone=base*rng.uniform(.96,1.04)
                body=np.sin(TAU*(tone*t+1.6*(1-np.exp(-61*t))))*np.exp(-t*24)
                grit=band(t,edge*.63,edge*1.45)*np.exp(-t*57)
                tail=band(t,142,660 if soft else 1200)*np.exp(-t*(16 if soft else 9))*np.minimum(1,t*17)
                x=.76*transient+.42*body+.16*grit+.16*tail
                x*=np.minimum(1,t*3000)
                save(key+('_soft_' if soft else '_')+str(take),np.tanh(x*1.5),.49 if soft else .85)


def effects():
    for name,hz,length,lo,hi in [
        ('stone',132,.22,480,2700),('dirt',88,.27,180,1400),('metal',216,.28,930,3100),
        ('wood',162,.24,210,1300),('swipe',154,.29,145,1450),('cloth',93,.26,570,2500),('land',75,.38,120,1300),
        ('equip',330,.14,600,2600),('pass',680,.22,840,4850),('hitconfirm',711,.11,1100,3300),
        ('strike_metal',1340,.39,450,4300),('strike_dirt',115,.21,280,1400),
        ('strike_wood',293,.2,600,2500),('strike_stone',596,.23,1550,3600)]:
        reseed(name)
        for i in range(3):
            t=time(length)
            x=chime(t,hz*rng.uniform(.91,1.1),length*.18)*.55+band(t,lo,hi)*np.exp(-t*8/length)*.4
            if name in ['cloth','swipe','pass']:
                x=band(t,lo,hi)*np.sin(np.pi*t/length)**3
                if name=='swipe': x+=.63*np.sin(TAU*(223*t-260*t*t))*np.sin(np.pi*t/length)**2
                if name=='pass': x+=.52*np.sin(TAU*(1830*t-2560*t*t))*np.sin(np.pi*t/length)**2
            else:
                add(x,length*rng.uniform(.18,.32),band(t,lo*.65,hi*.85)*np.exp(-t*10/length)*.29)
            save(name+'_'+str(i),x,.61)
    for key,notes in {'warning':[146.83,220,293.66],'clear':[220,293.66,349.23,440],
                      'buy':[587.33,880],'focus':[440],'accept':[440,587.33],'deny':[196,146.83]}.items():
        fast=key not in ['warning','clear']
        x=time(.24 if fast else 1.35)*0
        for i,n in enumerate(notes):
            t=time(.137 if fast else .76)
            add(x,i*(.05 if fast else .15),chime(t,n,.034 if fast else .185))
        save(key,x,.48)
    for key,hz,pace,span in [('walker',92,3,1.2),('runner',169,9,.58),('brute',59,2,1.36),
            ('dog',136,7,.48),('bat',1180,15,.38),('bloater',76,12,1.03),('armored',86,5,.84),
            ('berserker',198,6,.71),('crawler',124,16,.82),('boss',48,3,1.65)]:
        reseed(key)
        for i in range(2):
            t=time(span)
            u=t/span
            f=hz*(.94+.09*i+.28*np.sin(u*4.3)+.054*np.sin(t*pace*TAU)+band(t,4,52)*.046)
            phase=np.cumsum(f)*TAU/R
            voice=np.tanh(2.2*np.sin(phase+.65*np.sin(phase*2.02)))
            x=voice+.57*band(t,136,850)+.14*band(t,970,3600)
            x+=.6*filt(voice,400,910)
            if key=='armored':x+=.38*np.sin(phase*5)
            if key=='bat':x=np.sin(phase)+.24*np.sin(phase*2)
            env=np.sin(np.pi*u)**.83*(.68+.31*np.sin(t*pace*TAU))
            save('call_'+key+'_'+str(i),x*env,.72)


if __name__=='__main__':
    score()
    for name in (['forest'] if proof else ['forest','warehouse','backrooms','tokyo','training']):
        bed(name)
    effects()
    shots()
