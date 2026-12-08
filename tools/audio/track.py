import numpy as np, sys, json
sys.path.insert(0,'/tmp/snd'); from spec import load
from scipy.signal import stft
from PIL import Image, ImageDraw
def spectrum(x, sr, nper=8192, hop=256):
    f,t,Z=stft(x,sr,nperseg=nper,noverlap=nper-hop,padded=False,boundary=None)
    return f,t,np.abs(Z)
def hsum(M, freqs, df, cands, K=8):
    # harmonic salience with linear interpolation in the magnitude spectrum (log-compressed)
    L=np.log1p(M/ (np.median(M)+1e-12))
    s=np.zeros(len(cands))
    for k in range(1,K+1):
        idx=cands*k/df
        i0=np.floor(idx).astype(int); fr=idx-i0; ok=i0+1<len(L)
        v=np.zeros(len(cands)); v[ok]=L[i0[ok]]*(1-fr[ok])+L[i0[ok]+1]*fr[ok]
        s+=v*(1.0/k**0.3)
    return s
def track(x, sr, seed_t, seed_f, lo=20, hi=900, tol=0.035, K=8):
    f,t,A=spectrum(x,sr); df=f[1]-f[0]
    i0=int(np.argmin(np.abs(t-seed_t)))
    F=np.zeros(len(t)); C=np.zeros(len(t))
    def best(i, fc, tl):
        c=np.linspace(fc*(1-tl), fc*(1+tl), 161); s=hsum(A[:,i],f,df,c,K); j=int(np.argmax(s)); return c[j], s[j]/(np.mean(s)+1e-9)
    F[i0],C[i0]=best(i0, seed_f, 0.12)
    for i in range(i0+1,len(t)): F[i],C[i]=best(i,F[i-1],tol)
    for i in range(i0-1,-1,-1): F[i],C[i]=best(i,F[i+1],tol)
    # light smoothing
    Fs=np.convolve(np.pad(F,3,mode='edge'),np.ones(7)/7,'valid')
    return t,Fs,C,(f,A)
def plot(t,F,spec,out,fmax=800):
    f,A=spec; k=f<=fmax; S=20*np.log10(A[k]+1e-9); S=np.clip((S-S.max()+70)/70,0,1)
    W=1800; im=Image.fromarray((255*S[::-1]).astype(np.uint8)).resize((W,500)).convert('RGB'); d=ImageDraw.Draw(im)
    pts=[(i/len(t)*W, 500-F[i]/fmax*500) for i in range(len(t))]; d.line(pts,fill=(255,0,0),width=2)
    for s in range(0,int(t[-1])+1,5): X=s/t[-1]*W; d.line([(X,0),(X,500)],fill=(0,90,255)); d.text((X+2,2),str(s),fill=(255,255,0))
    im.save(out)
if __name__=='__main__':
    p=sys.argv[1]; st=float(sys.argv[2]); sf=float(sys.argv[3]); out=sys.argv[4]
    x,sr=load(p,22050); t,F,C,spec=track(x,sr,st,sf)
    np.save(out.replace('.png','.npy'),np.vstack([t,F,C])); plot(t,F,spec,out)
