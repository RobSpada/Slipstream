import sys, numpy as np, wave; sys.path.insert(0,'/tmp/snd'); from spec import load
from scipy.signal import butter, sosfilt
SR=44100; OUT='/tmp/snd/out/'
def lp(x,f,o=2): return sosfilt(butter(o,f/(SR/2),'low',output='sos'),x)
def hp(x,f,o=2): return sosfilt(butter(o,f/(SR/2),'high',output='sos'),x)
def bandf(x,a,b,o=2): return sosfilt(butter(o,[a/(SR/2),b/(SR/2)],'band',output='sos'),x)
def write(name,x,peak=0.89):
    x=np.asarray(x); x=x/(np.max(np.abs(x)) or 1)*peak
    with wave.open(OUT+name+'.wav','wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes((np.clip(x,-1,1)*32767).astype('<i2').tobytes())
def seg(x,a,b): return x[int(a*SR):int(b*SR)].copy()
def loopify(y,fade_s=0.25):
    f=int(fade_s*SR); n=len(y)-f; o=y[:n].copy(); r=np.sqrt(np.linspace(0,1,f)); o[:f]=y[:f]*r+y[n:]*np.sqrt(1-r**2); return o
def even(y, win=0.25):
    # flatten slow level changes so a loop doesn't pump
    w=int(win*SR); e=np.sqrt(np.convolve(y**2,np.ones(w)/w,'same'))+1e-6; return y/e*np.median(e)
def fadeio(y,a=0.003,b=0.05):
    na,nb=int(a*SR),int(b*SR); y=y.copy(); y[:na]*=np.linspace(0,1,na); y[-nb:]*=np.linspace(1,0,nb); return y
def onsets(x, thr=4.0, gap=0.12):
    e=np.abs(hp(x,60)); w=int(0.004*SR); env=np.convolve(e,np.ones(w)/w,'same'); base=np.convolve(env,np.ones(int(0.3*SR))/int(0.3*SR),'same')+1e-6
    idx=[]; i=0
    while i<len(env):
        if env[i]>thr*base[i] and env[i]>0.08*env.max():
            idx.append(i); i+=int(gap*SR)
        else: i+=1
    return idx, env
x,_=load('/tmp/snd/fs/71739.mp3',SR)
sq=seg(x,4.0,11.0); sq=hp(sq,250); sq=even(sq); write('squeal',loopify(sq),0.8)
# a lighter scrub layer: the squeal's upper band, quieter, for small slip angles
write('scrub',loopify(even(bandf(seg(x,2.0,6.5),1600,7000))),0.6)
g,_=load('/tmp/snd/fs/251662.mp3',SR)
write('gravel',loopify(even(hp(seg(g,3.0,10.0),40))),0.85)
# road: the tyres-on-tarmac roar (gravel recording, low band, smoothed) blended under the synthetic one
write('road_real',loopify(even(lp(hp(seg(g,10.0,16.0),35),900,3))),0.8)
c1,_=load('/tmp/snd/fs/237375.mp3',SR); c2,_=load('/tmp/snd/fs/592388.mp3',SR); c3,_=load('/tmp/snd/fs/151624.mp3',SR)
def trim(y,start_db=-14):
    e=np.abs(y); i=np.argmax(e>e.max()*10**(start_db/20)); return y[max(0,i-int(0.005*SR)):]
write('crash_real_0',fadeio(trim(c3)),0.9)
write('crash_real_1',fadeio(trim(c1)[:int(2.6*SR)],0.002,0.4),0.9)
write('crash_real_2',fadeio(trim(c2),0.002,0.3),0.9)
# exhaust pops: transients cut from an anti-lag recording
a,_=load('/tmp/snd/fs/797835.mp3',SR); idx,env=onsets(a,3.0,0.09)
pops=[]
for i in idx:
    y=a[max(0,i-int(0.003*SR)):i+int(0.085*SR)]
    if len(y)<int(0.07*SR): continue
    pops.append((np.max(np.abs(y)),y))
pops.sort(key=lambda p:-p[0])
for k,(m,y) in enumerate(pops[:6]): write(f'pop_{k}',fadeio(hp(y,50),0.001,0.04),0.9)
print('pops',len(pops))
s,_=load('/tmp/snd/fs/116598.mp3',SR); idx,_=onsets(s,5.0,0.3)
cl=[]
for i in idx:
    y=s[max(0,i-int(0.005*SR)):i+int(0.18*SR)]
    if len(y)>int(0.1*SR): cl.append((np.max(np.abs(y)),y))
cl.sort(key=lambda p:-p[0])
for k,(m,y) in enumerate(cl[:3]): write(f'shift_{k}',fadeio(hp(y,80),0.002,0.06),0.8)
print('shifts',len(cl))
rng=np.random.default_rng(3)
# kerb: one thump per painted stripe (16 a second at the base pitch), tyre carcass bump + a little hiss
n=SR; y=np.zeros(n); t=np.arange(int(0.06*SR))/SR
for k in range(16):
    i=int(k*n/16); a=rng.uniform(0.8,1.0)
    th=np.sin(2*np.pi*(70+rng.uniform(-6,6))*t)*np.exp(-t*55)*a
    y[i:i+len(th)]+=th[:n-i]
y+=lp(hp(rng.standard_normal(n),300),2500)*0.05
write('rumble',y,0.85)
# blow-off valve for the turbo car: a filtered hiss with a fast flutter at the start
n=int(0.6*SR); t=np.arange(n)/SR
hiss=bandf(rng.standard_normal(n),1400,6500)*np.minimum(1,t/0.01)*np.exp(-t/0.16)
flut=1-0.6*(0.5+0.5*np.sign(np.sin(2*np.pi*22*t)))*np.exp(-t/0.12)
write('bov',hiss*flut+bandf(rng.standard_normal(n),300,900)*np.exp(-t/0.05)*0.3,0.7)
