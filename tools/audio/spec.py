import sys, numpy as np, subprocess
from scipy.signal import stft
from PIL import Image, ImageDraw
def load(p, sr=22050):
    raw=subprocess.run(['ffmpeg','-v','error','-i',p,'-ac','1','-ar',str(sr),'-f','f32le','-'],capture_output=True).stdout
    return np.frombuffer(raw,np.float32).astype(np.float64), sr
if __name__=='__main__':
    p=sys.argv[1]; fmax=float(sys.argv[2]) if len(sys.argv)>2 else 1200; out=sys.argv[3]
    x,sr=load(p)
    f,t,Z=stft(x,sr,nperseg=4096,noverlap=4096-512)
    k=f<=fmax; S=20*np.log10(np.abs(Z[k])+1e-9); S=np.clip((S-S.max()+70)/70,0,1)
    im=Image.fromarray((255*S[::-1]).astype(np.uint8)).resize((min(1800,S.shape[1]*2),500)).convert('RGB'); d=ImageDraw.Draw(im)
    for s in range(0,int(t[-1])+1,5): X=s/t[-1]*im.width; d.line([(X,0),(X,500)],fill=(255,0,0)); d.text((X+2,2),str(s),fill=(255,255,0))
    for fq in range(0,int(fmax)+1,100): Y=500-fq/fmax*500; d.text((2,Y-10),str(fq),fill=(0,255,0))
    im.save(out); print(len(x)/sr,'s')
