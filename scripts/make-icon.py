# Draws the Chakana icon proposals (stepped Andean cross) on the macOS icon grid as SVG.
# App/Icon/chakana-light.svg is design A, App/Icon/chakana-dark.svg is design B.
import math
S=1024; B=824; O=(S-B)/2  # macOS icon body on a 1024 canvas
def squircle(n=5.0, steps=400):
    a=B/2; c=S/2; pts=[]
    for i in range(steps):
        t=2*math.pi*i/steps; ct,st=math.cos(t),math.sin(t)
        x=c+a*math.copysign(abs(ct)**(2/n),ct); y=c+a*math.copysign(abs(st)**(2/n),st)
        pts.append(f"{x:.2f},{y:.2f}")
    return "M"+" L".join(pts)+" Z"
SQ=squircle()
def chakana(u, cx=S/2, cy=S/2):
    # stepped cross, 3 steps per quadrant, in units u
    q=[(1,-3.5),(1,-2.5),(1.75,-2.5),(1.75,-1.75),(2.5,-1.75),(2.5,-1),(3.5,-1)]
    pts=[]
    for k in range(4):
        for (x,y) in q:
            for _ in range(k): x,y=-y,x
            pts.append((x,y))
    # each quadrant list starts at (1,-4) rotated; rotate (x,y)->(-y,x) is 90deg clockwise in screen coords
    return "M"+" L".join(f"{cx+x*u:.2f},{cy+y*u:.2f}" for x,y in pts)+" Z"
def grid(color="#ff3b30"):
    c=S/2; g=[]
    st=f'fill="none" stroke="{color}" stroke-width="2" opacity="0.7"'
    for r in (B/2, 0.375*B, 0.2*B): g.append(f'<circle cx="{c}" cy="{c}" r="{r:.1f}" {st}/>')
    g.append(f'<rect x="{O}" y="{O}" width="{B}" height="{B}" {st}/>')
    k=0.1*B; g.append(f'<rect x="{O+k}" y="{O+k}" width="{B-2*k}" height="{B-2*k}" {st}/>')
    w=0.8*B*0.75; g.append(f'<rect x="{c-w/2}" y="{O+0.1*B*0.5}" width="{w}" height="{B-0.1*B}" {st}/>')
    g.append(f'<rect x="{O+0.1*B*0.5}" y="{c-w/2}" width="{B-0.1*B}" height="{w}" {st}/>')
    g.append(f'<line x1="{O}" y1="{O}" x2="{O+B}" y2="{O+B}" {st}/><line x1="{O+B}" y1="{O}" x2="{O}" y2="{O+B}" {st}/>')
    g.append(f'<line x1="{c}" y1="{O}" x2="{c}" y2="{O+B}" {st}/><line x1="{O}" y1="{c}" x2="{O+B}" y2="{c}" {st}/>')
    return "".join(g)
def icon(bg, fg, u, stroke, hole=None, inner=False, show_grid=False, shadow=True):
    parts=[f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {S} {S}" width="{S}" height="{S}">',
      '<defs><filter id="s" x="-10%" y="-10%" width="120%" height="130%"><feDropShadow dx="0" dy="12" stdDeviation="14" flood-opacity="0.28"/></filter></defs>',
      f'<path d="{SQ}" fill="{bg}" {"filter=\"url(#s)\"" if shadow else ""} stroke="{"#d0d0d0" if bg=="#ffffff" else "none"}" stroke-width="2"/>',
      f'<path d="{chakana(u)}" fill="none" stroke="{fg}" stroke-width="{stroke}" stroke-linejoin="miter"/>']
    if inner: parts.append(f'<path d="{chakana(u*0.55)}" fill="none" stroke="{fg}" stroke-width="{stroke*0.6}"/>')
    if hole: parts.append(f'<circle cx="{S/2}" cy="{S/2}" r="{hole*u}" fill="none" stroke="{fg}" stroke-width="{stroke}"/>')
    if show_grid: parts.append(grid())
    parts.append('</svg>'); return "".join(parts)
u=0.78*B/7  # cross spans 8 units = the grid's middle circle diameter
designs={
 "A-white":icon("#ffffff","#111111",u,26,hole=0.72),
 "B-black":icon("#111111","#ffffff",u,26,hole=0.72),
 "C-thin":icon("#ffffff","#111111",u,14,hole=0.72),
 "D-double":icon("#111111","#ffffff",u,20,hole=0.55,inner=True),
 "E-nohole":icon("#ffffff","#111111",u,30),
 "A-grid":icon("#ffffff","#111111",u,26,hole=0.72,show_grid=True,shadow=False),
}
for k,v in designs.items(): open(f"{k}.svg","w").write(v)  
names=list(designs)
labels={"A-white":"A · Negro sobre blanco","B-black":"B · Blanco sobre negro","C-thin":"C · Línea fina",
 "D-double":"D · Doble contorno","E-nohole":"E · Sin círculo central","A-grid":"A sobre la retícula"}
html='<html><body style="margin:0;background:#ececec;font-family:-apple-system,Helvetica,Arial;display:grid;grid-template-columns:repeat(3,340px);gap:24px;padding:32px">'
for k in names: html+=f'<div style="text-align:center"><img src="{k}.svg" width="320" height="320"><div style="font-size:18px;color:#333;margin-top:6px">{labels[k]}</div></div>'
html+='</body></html>'; open("sheet.html","w").write(html)
