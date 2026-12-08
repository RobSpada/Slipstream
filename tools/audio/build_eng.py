"""Real-recording engine loops: pitch-track a recording, then for every RPM layer take the stretch where the
engine passes that speed, flatten its pitch onto the target (time-warp by the tracked phase), cut a whole number of
engine cycles and crossfade it into a seamless loop. Off-load layers are the same loop, muffled, thinned and
roughened (overrun)."""
import numpy as np, sys, json, wave
sys.path.insert(0,'/tmp/snd'); from spec import load; import track as TR
from scipy.signal import butter, sosfilt
from scipy.interpolate import interp1d
SR=44100
def lp(x,f,o=2): return sosfilt(butter(o,f/(SR/2),'low',output='sos'),x)
def hp(x,f,o=2): return sosfilt(butter(o,f/(SR/2),'high',output='sos'),x)
def write(path,x,peak):
    x=np.asarray(x); x=x/(np.max(np.abs(x)) or 1)*peak
    with wave.open(path,'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes((np.clip(x,-1,1)*32767).astype('<i2').tobytes())
def flatten(x, tt, FF, ta, f_t, n_out, fade):
    # phase of the tracked firing frequency; map output sample k -> source time where phase advanced by f_t*k/SR cycles
    ts=np.arange(len(x))/SR
    Fi=np.interp(ts, tt, FF); ph=np.cumsum(Fi)/SR             # cycles
    p0=np.interp(ta, ts, ph)
    want=p0+f_t*np.arange(n_out+fade)/SR
    src_t=np.interp(want, ph, ts)
    return interp1d(ts, x, kind='cubic', bounds_error=False, fill_value=0.0)(src_t)
def make_loop(x, tt, FF, CC, f_t, cyl, rng_t, dur=0.9, fade_s=0.06):
    # pick a centre time inside rng_t where F is closest to f_t (prefer confident frames)
    m=(tt>=rng_t[0])&(tt<=rng_t[1])
    err=np.abs(FF-f_t)/f_t + (CC<1.05)*0.5
    err[~m]=9
    i=int(np.argmin(err)); tc=tt[i]; Fc=FF[i]
    ncyc=max(2,int(round(dur*f_t/cyl))); n_out=int(round(ncyc*cyl/f_t*SR)); fade=int(fade_s*SR)
    # start so that the window is centred on tc in source time
    span=(n_out+fade)/SR*f_t/Fc
    ta=max(rng_t[0], tc-span/2)
    y=flatten(x, tt, FF, ta, f_t, n_out, fade)
    r=np.linspace(0,1,fade); out=y[:n_out].copy(); out[:fade]=y[:fade]*r+y[n_out:n_out+fade]*(1-r)
    return out, tc, Fc
def offload(y, rpm, red):
    z=lp(y, 700+rpm*0.11, 2); z=hp(z, 45)
    # overrun: less body, a little burble roughness
    env=np.abs(sosfilt(butter(1, 40/(SR/2), 'low', output='sos'), np.abs(z)))
    rough=np.random.default_rng(int(rpm)).standard_normal(len(z))
    z=z*0.8+lp(rough,900)*env*0.5
    return z
def build(car, src, seed_t, seed_f, cyl, on_rng, idle_rng, red, rpms, outdir, gain_tilt=0.35, lp_hz=9000, off_rng=None, eq=None, dur=0.9):
    x,_=load(src, SR)
    xs,_=load(src, 22050)
    tt,FF,CC,_=TR.track(xs, 22050, seed_t, seed_f)
    f_red=np.max(FF[(tt>=on_rng[0])&(tt<=on_rng[1])])
    rep={}
    for li,rpm in enumerate(rpms):
        f_t=f_red*rpm/red
        best=None
        for rng in (on_rng, idle_rng):
            mm=(tt>=rng[0])&(tt<=rng[1]); f_lo=np.min(FF[mm]); f_hi=np.max(FF[mm])
            sf=min(max(f_t,f_lo),f_hi); cost=abs(np.log(f_t/sf))+(0.0 if rng is on_rng else 0.08)
            if best is None or cost<best[0]: best=(cost,rng,sf)
        _,rng,src_f=best
        y,tc,Fc=make_loop(x,tt,FF,CC,src_f,cyl,rng,dur)
        if src_f!=f_t:                                    # resample to the target speed (small shift)
            k=f_t/src_f; n=int(len(y)/k); y=np.interp(np.arange(n)*k, np.arange(len(y)), y)
        y=hp(y,30); y=lp(y,lp_hz)
        if eq: y=eq(y)
        rms=np.sqrt(np.mean(y**2)) or 1; y=y/rms*0.18*(1-gain_tilt+gain_tilt*rpm/red)
        write(f'{outdir}/eng_{car}_{li}_on.wav', y, min(0.95, np.max(np.abs(y))))
        z=None
        if off_rng is not None:
            mm=(tt>=off_rng[0])&(tt<=off_rng[1]); f_lo=np.min(FF[mm]); f_hi=np.max(FF[mm])
            if f_lo*0.93 <= f_t <= f_hi*1.07:
                sf=min(max(f_t,f_lo),f_hi); z,_,_=make_loop(x,tt,FF,CC,sf,cyl,off_rng,dur)
                if sf!=f_t:
                    k=f_t/sf; n=int(len(z)/k); z=np.interp(np.arange(n)*k, np.arange(len(z)), z)
                z=hp(z,30); z=lp(z,lp_hz)
                if eq: z=eq(z)
                rep.setdefault('off_real',[]).append(rpm)
        if z is None: z=offload(y,rpm,red)
        z=z/(np.sqrt(np.mean(z**2)) or 1)*0.18*0.55*(1-gain_tilt+gain_tilt*rpm/red)
        write(f'{outdir}/eng_{car}_{li}_off.wav', z, min(0.95, np.max(np.abs(z))))
        rep[rpm]=dict(src_t=round(float(tc),2), src_f=round(float(Fc),1), tgt_f=round(float(f_t),1), shift=round(float(f_t/src_f),3), dur=round(len(y)/SR,3))
    return rep
