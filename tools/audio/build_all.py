import sys, json, numpy as np; sys.path.insert(0,'/tmp/snd'); import build_eng as B
from scipy.signal import iirpeak, lfilter, butter, sosfilt
SR=44100
def peak(f,q,g):
    def fn(x):
        b,a=iirpeak(f/(SR/2),q); return x+g*lfilter(b,a,x)
    return fn
def chain(*fs):
    def fn(x):
        for f in fs: x=f(x)
        return x
    return fn
def shelf_lo(f,g):
    def fn(x): return x+g*sosfilt(butter(2,f/(SR/2),'low',output='sos'),x)
    return fn
def shelf_hi(f,g):
    def fn(x): return x+g*sosfilt(butter(2,f/(SR/2),'high',output='sos'),x)
    return fn
R=[1000,1500,2100,2800,3500,4200,5000,5800,6600,7500]
CARS=[
 # car, source, seed t/f, cylinders (loop length), load range, idle range, overrun range, redline, character EQ
 ('kestrel','fs/183654.mp3',15,165,4,(3.5,22.9),(0,3),(23.0,31),7600, chain(peak(380,2,0.6),shelf_hi(2500,0.35))),
 ('vale',   'fs/183654.mp3',15,165,6,(3.5,22.9),(0,3),(23.0,31),7200, chain(shelf_lo(220,0.9),peak(160,2,0.8),lambda x: B.lp(x,3800))),
 ('strata', 'fs/213665.mp3',7,230,6,(0.3,13.2),(22,34),(13.3,22),7800, chain(shelf_hi(1800,0.6),peak(620,3,0.7),lambda x: B.hp(x,70))),
 ('halcyon','fs/496171.mp3',15,168,6,(11,24.9),(0,3),(25,31),7000, chain(peak(240,2,0.4))),
 ('apex',   'fs/213665.mp3',7,230,8,(0.3,13.2),(22,34),(13.3,22),7400, chain(shelf_lo(180,1.2),peak(110,2,0.6))),
]
if __name__=='__main__':
    only=sys.argv[1:]
    for car,src,st,sf,cyl,on,idle,off,red,eq in CARS:
        if only and car not in only: continue
        r=B.build(car,src,st,sf,cyl,on,idle,red,R,'/tmp/snd/out',off_rng=off,eq=eq)
        print(car,'shifts',[r[k]['shift'] for k in R],'real overrun at',r.get('off_real'))
