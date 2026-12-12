# seamless rain bed: circular (FFT-shaped) noise + soft enveloped drop patter wrapped around the loop
import numpy as np, scipy.io.wavfile as w
sr=44100; L=8*sr; rng=np.random.default_rng(7)
f=np.fft.rfftfreq(L,1/sr)
def shaped(lo,hi,tilt):
    X=(rng.standard_normal(len(f))+1j*rng.standard_normal(len(f)))
    g=np.where(f>0,(np.maximum(f,1)/1000.0)**tilt,0)
    g*=1/(1+(lo/np.maximum(f,1))**4)*1/(1+(f/hi)**4)
    return np.fft.irfft(X*g,L)
bed=shaped(250,5500,-0.6); bed/=np.sqrt((bed**2).mean())
hiss=shaped(2500,7500,-0.3); hiss/=np.sqrt((hiss**2).mean())
# slow swell (periodic over the loop so it joins)
t=np.arange(L)/sr
sw=1+0.08*np.sin(2*np.pi*t/8*3+1.0)+0.05*np.sin(2*np.pi*t/8*7)
x=bed*0.9*sw+hiss*0.15
# patter: soft drops on the car/road, each a tiny filtered burst with an attack (no clicks)
pat=np.zeros(L); n=int(8*260)
dl=int(0.012*sr); env_t=np.arange(dl)/sr
for _ in range(n):
    p=rng.integers(0,L); a=rng.lognormal(-1.2,0.6)
    dec=rng.uniform(0.0015,0.005); fr=rng.uniform(1800,5200)
    e=(1-np.exp(-env_t/0.0006))*np.exp(-env_t/dec)
    g=np.sin(2*np.pi*fr*env_t+rng.uniform(0,6.3))*e*a
    idx=(p+np.arange(dl))%L; pat[idx]+=g
pat/=np.sqrt((pat**2).mean())
x=x+pat*0.3
# gentle low-pass smoothing of the very top
X=np.fft.rfft(x); X*=1/(1+(f/7000)**6); x=np.fft.irfft(X,L)
x*=0.13/np.sqrt((x**2).mean())
pk=np.abs(x).max(); x=np.tanh(x/0.7)*0.7 if pk>0.7 else x
print('rms %.3f pk %.3f clicks %d seam %.4f'%(np.sqrt((x**2).mean()),np.abs(x).max(),(np.abs(np.diff(x))>0.25).sum(),abs(x[-1]-x[0])))
w.write('/tmp/rain/rain.wav',sr,(x*32767).astype(np.int16))
