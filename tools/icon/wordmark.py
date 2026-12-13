from PIL import Image, ImageDraw, ImageFont, ImageFilter, ImageChops
import cairocffi as cairo, math
F='/home/claude/slipstream/native/fonts/Saira-Italic.ttf'
def font(sz, w=880, wd=108):
    f=ImageFont.truetype(F, sz); f.set_variation_by_axes([w, wd]); return f
def grad_fill(mask, c0, c1, horiz=True):
    w,h=mask.size; g=Image.new('RGBA',(w,h))
    bb=mask.getbbox() or (0,0,w,h); x0,y0,x1,y1=bb
    px=g.load()
    for x in range(w):
        t=min(1,max(0,(x-x0)/max(1,x1-x0))) if horiz else 0
        col=tuple(int(c0[i]+(c1[i]-c0[i])*t) for i in range(3))+(255,)
        for y in range(h): px[x,y]=col
    g.putalpha(mask); return g
def make(path, sub=True):
    W,H=2200,560; sz=300
    f=font(sz); trk=-6
    # lay out letters with tracking
    word='SLIPSTREAM'; x=260; pos=[]
    for ch in word:
        pos.append((ch,x)); x+=f.getlength(ch)+trk
    tw=x-260
    mS=Image.new('L',(W,H),0); mR=Image.new('L',(W,H),0)
    for i,(ch,xx) in enumerate(pos):
        ImageDraw.Draw(mS if i<4 else mR).text((xx,90),ch,font=f,fill=255)
    out=Image.new('RGBA',(W,H),(0,0,0,0))
    # soft shadow + plum outline for legibility over any background
    al=ImageChops.lighter(mS,mR)
    thick=al.filter(ImageFilter.MaxFilter(23))
    sh=Image.new('RGBA',(W,H),(18,12,36,255)); sh.putalpha(thick.filter(ImageFilter.GaussianBlur(14)).point(lambda v:int(v*0.55)))
    out.alpha_composite(sh,(0,10))
    ol=Image.new('RGBA',(W,H),(44,30,78,255)); ol.putalpha(al.filter(ImageFilter.MaxFilter(15))); out.alpha_composite(ol)
    out.alpha_composite(grad_fill(mS,(214,108,232),(240,122,140)))   # orchid -> coral, the icon's dusk
    cream=Image.new('RGBA',(W,H),(248,238,220,255)); cream.putalpha(mR); out.alpha_composite(cream)
    # airflow: three tapered streaks trailing off the S
    s=cairo.ImageSurface(cairo.FORMAT_ARGB32,W,H); c=cairo.Context(s); c.set_line_cap(cairo.LINE_CAP_ROUND)
    bb=mS.getbbox(); top,bot=bb[1],bb[3]
    for (y,x0,x1,wd,a) in [(top+70,20,250,20,0.95),(top+150,70,232,16,0.75),(top+230,120,214,12,0.55)]:
        g=cairo.LinearGradient(x0,0,x1,0); g.add_color_stop_rgba(0,0.84,0.42,0.91,0); g.add_color_stop_rgba(1,0.84,0.42,0.91,a)
        c.set_source(g); c.set_line_width(wd); c.move_to(x0,y); c.line_to(x1,y); c.stroke()
    s.flush(); st=Image.frombuffer('RGBA',(W,H),bytes(s.get_data()),'raw','BGRA',0,1)
    out.alpha_composite(st)
    if sub:
        fs=font(64,720,118); d=ImageDraw.Draw(out); txt='TOURING CAR RACING'
        # spaced small caps line under STREAM
        sp=14; xx=bb[0]+tw-sum(fs.getlength(ch)+sp for ch in txt)+sp+40; y=bot+28
        ms=Image.new('L',(W,H),0); dm=ImageDraw.Draw(ms)
        for ch in txt:
            dm.text((xx,y),ch,font=fs,fill=255); xx+=fs.getlength(ch)+sp
        o2=Image.new('RGBA',(W,H),(44,30,78,255)); o2.putalpha(ms.filter(ImageFilter.MaxFilter(9))); out.alpha_composite(o2)
        t2=Image.new('RGBA',(W,H),(246,240,228,255)); t2.putalpha(ms); out.alpha_composite(t2)
    out=out.crop(out.getbbox())
    out.save(path); return out
make('wordmark_plain.png', False); a=make('wordmark.png'); print(a.size)
p=Image.new('RGB',(a.width+80,a.height*2+120),(30,34,58)); p.paste(a,(40,40),a)
q=Image.open('/tmp/soft/mnow_title.png').convert('RGB').resize((a.width+80,int((a.width+80)*780/1688)))
q2=q.crop((0,0,q.width,a.height+80)); q2.paste(a,(40,40),a); p.paste(q2,(0,a.height+80))
p.thumbnail((1200,1200)); p.save('wm_prev.png')
