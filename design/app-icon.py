import random, math, sys
random.seed(11)
out=sys.argv[1]
cx,cy_top,cy_bot,sl=512,-60,860,200
def lw(u,v):
    x=-40+(cx+40)*u; bot=cy_bot-sl*(1-u); return x, cy_top+(bot-cy_top)*v
def rw(u,v):
    x=cx+(1064-cx)*u; bot=cy_bot-sl*u; return x, cy_top+(bot-cy_top)*v
P=lambda pts,f:'<polygon points="%s" fill="%s"/>'%(" ".join("%.1f,%.1f"%p for p in pts),f)
walls=[P([lw(0,0),lw(1,0),lw(1,1),lw(0,1)],"#ffdcff"),P([rw(0,0),rw(1,0),rw(1,1),rw(0,1)],"#f0a2f0"),
       P([lw(0,1),lw(1,1),rw(1,1),(1064,1064),(-40,1064)],"#FFBAFF")]
cols=["#ff2e8a","#ff2e8a","#e6007e","#ff5ca8"]
dots=[]
for i in range(1900):
    r=abs(random.gauss(0,0.16)); a=random.random()*6.283
    u=0.55+r*math.cos(a)*1.05; v=0.42+r*math.sin(a)*0.95
    if not(0<u<0.995 and 0<v<1): continue
    x,y=lw(u,v); s=max(2.2,19*math.exp(-r*6.5))*random.uniform(.6,1.25)
    dots.append('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="%s" opacity="%.2f"/>'%(x,y,s,random.choice(cols),min(1,0.3+0.95*math.exp(-r*4))))
for u,ln,w in [(0.44,0.22,15),(0.53,0.36,22),(0.63,0.18,12),(0.71,0.11,9),(0.49,0.13,10)]:
    x,y=lw(u,0.49); x2,y2=lw(u,0.49+ln)
    dots.append('<path d="M%.1f %.1f L%.1f %.1f" stroke="#ff2e8a" stroke-width="%.1f" stroke-linecap="round"/>'%(x,y,x,y2,w*0.8))
    dots.append('<ellipse cx="%.1f" cy="%.1f" rx="%.1f" ry="%.1f" fill="#ff2e8a"/>'%(x,y2+w*0.3,w*0.75,w*0.95))
# a puddle of spray on the floor, flattened by perspective
for i in range(700):
    r=abs(random.gauss(0,1)); a=random.random()*6.283
    x=640+math.cos(a)*r*70; y=930+math.sin(a)*r*22
    s=max(2,13*math.exp(-r*1.4))*random.uniform(.6,1.2)
    dots.append('<ellipse cx="%.1f" cy="%.1f" rx="%.1f" ry="%.1f" fill="%s" opacity="%.2f"/>'%(x,y,s,s*0.45,random.choice(cols),min(1,0.3+0.8*math.exp(-r*1.2))))
def rq(u0,v0,w,f): return P([rw(u0,v0),rw(u0+w,v0),rw(u0+w,v0+w*1.3),rw(u0,v0+w*1.3)],f)
qr=[rq(0.30,0.36,0.30,"#2a0a1c"),rq(0.345,0.41,0.21,"#ffffff"),rq(0.39,0.46,0.12,"#2a0a1c")]
edge='<path d="M%.1f %.1f L%.1f %.1f M%.1f %.1f L%.1f %.1f L%.1f %.1f" stroke="#2a0a1c" stroke-width="9" stroke-linecap="round" stroke-linejoin="round" fill="none" opacity=".45"/>'%(*lw(1,0),*lw(1,1),*lw(0,1),*lw(1,1),*rw(1,1))
open(out,"w").write('''<!doctype html><html><head><meta charset="utf-8"><style>html,body{margin:0;width:1024px;height:1024px;overflow:hidden}</style></head><body>
<svg width="1024" height="1024" viewBox="0 0 1024 1024" xmlns="http://www.w3.org/2000/svg"><rect width="1024" height="1024" fill="#FFBAFF"/>%s%s%s%s</svg></body></html>'''%("".join(walls),edge,"".join(qr),"".join(dots)))
