#!/usr/bin/env python3
"""Generates eight WebBlocker app-icon concepts as 1024x1024 SVG files (macOS icon grid)."""
import math
import os
import random
import sys

OUT = sys.argv[1] if len(sys.argv) > 1 else "."
os.makedirs(OUT, exist_ok=True)


# ----------------------------------------------------------------------------- primitives

def n(v):
    if isinstance(v, str):
        return v
    s = f"{v:.2f}"
    if "." in s:
        s = s.rstrip("0").rstrip(".")
    return "0" if s in ("-0", "") else s


def A(**kw):
    out = []
    for k, v in kw.items():
        if v is None:
            continue
        k = k.rstrip("_").replace("_", "-")
        out.append(f' {k}="{n(v)}"')
    return "".join(out)


def el(tag, **kw):
    return f"<{tag}{A(**kw)}/>"


def circle(cx, cy, r, **kw):
    return el("circle", cx=cx, cy=cy, r=r, **kw)


def ellipse(cx, cy, rx, ry, **kw):
    return el("ellipse", cx=cx, cy=cy, rx=rx, ry=ry, **kw)


def rect(x, y, w, h, **kw):
    return el("rect", x=x, y=y, width=w, height=h, **kw)


def path(d, **kw):
    return el("path", d=d, **kw)


def line(x1, y1, x2, y2, **kw):
    return el("line", x1=x1, y1=y1, x2=x2, y2=y2, **kw)


def poly(pts, **kw):
    return el("polygon", points=" ".join(f"{n(x)},{n(y)}" for x, y in pts), **kw)


def use(href, **kw):
    return f'<use xlink:href="{href}"{A(**kw)}/>'


def g(content, **kw):
    if isinstance(content, (list, tuple)):
        content = "".join(content)
    return f"<g{A(**kw)}>{content}</g>"


def text(x, y, s, **kw):
    return f"<text{A(x=x, y=y, **kw)}>{s}</text>"


def stops(st):
    out = []
    for s in st:
        o, c = s[0], s[1]
        op = s[2] if len(s) > 2 else 1
        out.append(f'<stop offset="{n(o)}" stop-color="{c}"' + (f' stop-opacity="{n(op)}"' if op != 1 else "") + "/>")
    return "".join(out)


def lin(id, st, x1=0, y1=0, x2=0, y2=1, user=False, tr=None):
    u = ' gradientUnits="userSpaceOnUse"' if user else ""
    t = f' gradientTransform="{tr}"' if tr else ""
    return f'<linearGradient id="{id}" x1="{n(x1)}" y1="{n(y1)}" x2="{n(x2)}" y2="{n(y2)}"{u}{t}>{stops(st)}</linearGradient>'


def rad(id, st, cx=.5, cy=.5, r=.5, fx=None, fy=None, user=False, tr=None):
    u = ' gradientUnits="userSpaceOnUse"' if user else ""
    t = f' gradientTransform="{tr}"' if tr else ""
    f_ = (f' fx="{n(fx)}"' if fx is not None else "") + (f' fy="{n(fy)}"' if fy is not None else "")
    return f'<radialGradient id="{id}" cx="{n(cx)}" cy="{n(cy)}" r="{n(r)}"{f_}{u}{t}>{stops(st)}</radialGradient>'


FR = 'filterUnits="userSpaceOnUse" x="-64" y="-64" width="1152" height="1152" color-interpolation-filters="sRGB"'


def blur(id, sd):
    return f'<filter id="{id}" {FR}><feGaussianBlur stdDeviation="{n(sd)}"/></filter>'


def dshadow(id, dx, dy, sd, op, color="#000"):
    return (f'<filter id="{id}" {FR}><feDropShadow dx="{n(dx)}" dy="{n(dy)}" stdDeviation="{n(sd)}" '
            f'flood-color="{color}" flood-opacity="{n(op)}"/></filter>')


def noise(id, freq, seed, color, a, b, octaves=2, kind="fractalNoise", soften=0):
    """Noise texture: alpha = a*R + b of the turbulence, tinted `color`, masked by the shape it is applied to."""
    s = f'<feGaussianBlur in="n" stdDeviation="{soften}" result="n"/>' if soften else ""
    return (f'<filter id="{id}" {FR}><feTurbulence type="{kind}" baseFrequency="{freq}" numOctaves="{octaves}" seed="{seed}" result="t"/>'
            f'<feColorMatrix in="t" type="matrix" values="0 0 0 0 0  0 0 0 0 0  0 0 0 0 0  {n(a)} 0 0 0 {n(b)}" result="m"/>'
            f'<feFlood flood-color="{color}" result="c"/><feComposite in="c" in2="m" operator="in" result="n"/>{s}'
            f'<feComposite in="n" in2="SourceGraphic" operator="in"/></filter>')


def clip(id, content):
    return f'<clipPath id="{id}">{content}</clipPath>'


# ----------------------------------------------------------------------------- shared shapes

def squircle_d(cx=512, cy=512, r=412, e=5.0, steps=720):
    pts = []
    for i in range(steps):
        t = 2 * math.pi * i / steps
        c, s = math.cos(t), math.sin(t)
        pts.append((cx + r * math.copysign(abs(c) ** (2 / e), c), cy + r * math.copysign(abs(s) ** (2 / e), s)))
    return "M" + " L".join(f"{x:.1f},{y:.1f}" for x, y in pts) + "Z"


SQ = squircle_d()


def svg(title, defs, body):
    return f'''<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="0 0 1024 1024" width="1024" height="1024">
<title>{title}</title>
<defs>
<path id="sq" d="{SQ}"/>
{clip("sqClip", use("#sq"))}
{dshadow("sqShadow", 0, 12, 14, .34)}
{lin("sqEdge", [(0, "#fff", .45), (.45, "#fff", .08), (1, "#000", .28)])}
{"".join(defs)}
</defs>
{use("#sq", fill="#000", filter="url(#sqShadow)")}
<g clip-path="url(#sqClip)">
{"".join(body)}
{use("#sq", fill="none", stroke="url(#sqEdge)", stroke_width=5)}
</g>
</svg>
'''


def globe_grid(cx, cy, R, lons=(0, 38, 68), lats=(-56, -28, 0, 28, 56), elev=14,
               stroke="#fff", width=4, opacity=.5, tilt=0):
    """Wireframe meridians and parallels, seen slightly from above. Clip it to the sphere."""
    out = []
    ce = math.cos(math.radians(elev))
    se = math.sin(math.radians(elev))
    for lon in lons:
        rx = R * math.sin(math.radians(lon))
        if rx < .5:
            out.append(line(cx, cy - R * ce, cx, cy + R * ce))
        else:
            out.append(ellipse(cx, cy, rx, R * ce))
    for lat in lats:
        phi = math.radians(lat)
        yc = cy - R * math.sin(phi) * ce
        rx = R * math.cos(phi)
        ry = rx * se
        out.append(path(f"M{n(cx - rx)},{n(yc)} A{n(rx)},{n(ry)} 0 0 0 {n(cx + rx)},{n(yc)}"))
    tr = f"rotate({n(tilt)} {n(cx)} {n(cy)})" if tilt else None
    return g(out, fill="none", stroke=stroke, stroke_width=width, stroke_opacity=opacity,
             stroke_linecap="round", transform=tr)


def twinkle(x, y, s, op, color="#fff"):
    d = (f"M{n(x)},{n(y - s)} Q{n(x)},{n(y)} {n(x + s)},{n(y)} Q{n(x)},{n(y)} {n(x)},{n(y + s)} "
         f"Q{n(x)},{n(y)} {n(x - s)},{n(y)} Q{n(x)},{n(y)} {n(x)},{n(y - s)} Z")
    return circle(x, y, s * .55, fill=color, fill_opacity=op * .25) + path(d, fill=color, fill_opacity=op)


def rivet(cx, cy, r, grad="url(#rivet)", sh=.4):
    return (circle(cx + r * .18, cy + r * .32, r * 1.1, fill="#000", fill_opacity=sh)
            + circle(cx, cy, r, fill=grad))


RIVET = rad("rivet", [(0, "#ffffff"), (.3, "#e3e7ee"), (.72, "#858c9c"), (1, "#3f4452")], cx=.36, cy=.3, r=.78)


def polar(cx, cy, r, deg):
    a = math.radians(deg)
    return cx + r * math.cos(a), cy + r * math.sin(a)


# ----------------------------------------------------------------------------- 1. Escudo Esmaltado

def shield_d(x, y, w, h):
    def P(px, py):
        return f"{n(x + px * w)},{n(y + (1 - py) * h)}"
    return (f"M{P(.5, 1)} C{P(.68, .93)} {P(.86, .87)} {P(1, .84)} L{P(1, .52)} "
            f"C{P(1, .24)} {P(.78, .07)} {P(.5, 0)} C{P(.22, .07)} {P(0, .24)} {P(0, .52)} "
            f"L{P(0, .84)} C{P(.14, .87)} {P(.32, .93)} {P(.5, 1)} Z")


def bez(p0, p1, p2, p3, t):
    m = 1 - t
    pt = tuple(m ** 3 * p0[i] + 3 * m * m * t * p1[i] + 3 * m * t * t * p2[i] + t ** 3 * p3[i] for i in range(2))
    d = tuple(3 * m * m * (p1[i] - p0[i]) + 6 * m * t * (p2[i] - p1[i]) + 3 * t * t * (p3[i] - p2[i]) for i in range(2))
    return pt, d


def guilloche(cx, cy, r0, r1, step, amp, k, op, color="#fff", width=1.6, pts=240):
    out = []
    r, i = r0, 0
    while r < r1:
        p = []
        for j in range(pts):
            th = 2 * math.pi * j / pts
            rr = r + amp * math.sin(k * th + i * .62)
            p.append(f"{cx + rr * math.cos(th):.1f},{cy + rr * math.sin(th):.1f}")
        out.append("M" + " L".join(p) + "Z")
        r += step
        i += 1
    return path(" ".join(out), fill="none", stroke=color, stroke_opacity=op, stroke_width=width)


def icon1():
    D, B = [], []
    X, Y, W, H = 242, 186, 540, 664
    rim = 38
    G, R = (512, 500), 136

    D += [lin("bg", [(0, "#5A50E6"), (.5, "#2C2496"), (1, "#100B45")]),
          rad("glow", [(0, "#B39BFF", .85), (.42, "#7458FF", .3), (1, "#7458FF", 0)], cx=512, cy=470, r=460, user=True),
          f'<path id="shield" d="{shield_d(X, Y, W, H)}"/>',
          clip("shieldClip", use("#shield")),
          dshadow("shieldShadow", 0, 24, 26, .55, "#06031c"),
          lin("chrome", [(0, "#FFFFFF"), (.06, "#EEF0F7"), (.19, "#A9AFC3"), (.34, "#F7F8FC"), (.5, "#8B92AA"),
                         (.66, "#DCE0EA"), (.83, "#767D95"), (1, "#C6CBD9")], 0, Y, 0, Y + H, user=True),
          lin("bevel", [(0, "#fff", .9), (.45, "#fff", .25), (1, "#fff", .55)], 0, Y, 0, Y + H, user=True),
          lin("enamel", [(0, "#8E7FFF"), (.38, "#5842EA"), (1, "#24157F")], 0, Y, 0, Y + H, user=True),
          lin("gloss", [(0, "#fff", .42), (1, "#fff", 0)]),
          blur("b12", 12), blur("b4", 4), blur("b1", 1.2),
          RIVET,
          rad("ocean", [(0, "#B2ECFF"), (.32, "#41AAF6"), (.74, "#1660C9"), (1, "#0A2B6E")], cx=.38, cy=.32, r=.76),
          lin("red", [(0, "#FF8B78"), (.42, "#EF302B"), (1, "#9F0D17")]),
          lin("redSlash", [(0, "#FF7565"), (.45, "#E8292A"), (1, "#A90F19")]),
          lin("silver", [(0, "#FFFFFF"), (.45, "#C5CAD8"), (1, "#666D84")]),
          lin("silverIn", [(0, "#555C72"), (1, "#EEF1F6")]),
          rad("sphereShade", [(0, "#000", 0), (.6, "#000", 0), (1, "#021038", .6)], cx=.44, cy=.4, r=.62),
          rad("spec", [(0, "#fff", .9), (1, "#fff", 0)]),
          dshadow("emb", 0, 12, 12, .5, "#0b0630"),
          clip("globeClip", circle(*G, R)),
          clip("signClip", circle(*G, R + 37))]

    B += [rect(0, 0, 1024, 1024, fill="url(#bg)"), rect(0, 0, 1024, 1024, fill="url(#glow)")]
    for i, r in enumerate(range(330, 720, 48)):
        B.append(circle(512, 500, r, fill="none", stroke="#CFC4FF", stroke_opacity=max(.012, .09 - i * .011), stroke_width=2))
    for (x, y, s, o) in [(818, 236, 20, .85), (214, 292, 12, .55), (796, 772, 10, .45), (236, 742, 14, .5), (862, 482, 7, .5), (170, 520, 6, .4)]:
        B.append(twinkle(x, y, s, o))

    # shield body
    B.append(use("#shield", fill="#000", filter="url(#shieldShadow)"))
    inner = [rect(X - 10, Y - 10, W + 20, H + 20, fill="url(#enamel)"),
             guilloche(G[0], G[1], 26, 470, 9.5, 4.2, 16, .075),
             ellipse(512, 300, 300, 190, fill="url(#gloss)"),
             use("#shield", fill="none", stroke="#07031f", stroke_opacity=.6, stroke_width=2 * rim + 46, filter="url(#b12)"),
             use("#shield", fill="none", stroke="#120B45", stroke_opacity=.9, stroke_width=2 * rim + 9),
             use("#shield", fill="none", stroke="url(#chrome)", stroke_width=2 * rim),
             use("#shield", fill="none", stroke="url(#bevel)", stroke_width=rim * .9, stroke_opacity=.55)]
    B.append(g(inner, clip_path="url(#shieldClip)"))
    B.append(use("#shield", fill="none", stroke="#0A0730", stroke_opacity=.65, stroke_width=3))

    # rivets on the rim, placed on the rim's centre line
    def toPx(p):
        return (X + p[0] * W, Y + (1 - p[1]) * H)
    segs = [((.5, 1), (.68, .93), (.86, .87), (1, .84)),
            ((1, .52), (1, .24), (.78, .07), (.5, 0)),
            ((.5, 0), (.22, .07), (0, .24), (0, .52)),
            ((0, .84), (.14, .87), (.32, .93), (.5, 1))]
    centroid = (512, 540)
    spots = [(0, .55), (1, .42), (2, .58), (3, .45)]
    pts = []
    for si, t in spots:
        p, d = bez(*[toPx(q) for q in segs[si]], t)
        L = math.hypot(*d)
        nx, ny = -d[1] / L, d[0] / L
        if (centroid[0] - p[0]) * nx + (centroid[1] - p[1]) * ny < 0:
            nx, ny = -nx, -ny
        pts.append((p[0] + nx * rim / 2, p[1] + ny * rim / 2))
    pts += [(X + W - rim / 2, Y + H * .32), (X + rim / 2, Y + H * .32)]
    for (x, y) in pts:
        B.append(rivet(x, y, 9.5))

    # emblem: globe inside a prohibition sign
    E = [circle(*G, R + 52, fill="url(#silver)", filter="url(#emb)"),
         circle(*G, R + 52, fill="none", stroke="#10093a", stroke_opacity=.5, stroke_width=2),
         circle(*G, R + 43, fill="url(#silverIn)"),
         circle(*G, R + 39, fill="url(#red)")]
    globe = [circle(*G, R, fill="url(#ocean)"),
             globe_grid(*G, R, stroke="#E4F6FF", width=5, opacity=.62),
             circle(*G, R, fill="url(#sphereShade)"),
             ellipse(G[0] - 46, G[1] - 64, 64, 34, fill="url(#spec)", transform=f"rotate(-32 {G[0] - 46} {G[1] - 64})"),
             circle(*G, R, fill="none", stroke="#3a0306", stroke_opacity=.55, stroke_width=12, filter="url(#b4)")]
    E.append(g(globe, clip_path="url(#globeClip)"))
    sw, sh = 2 * (R + 39), 42
    sl = [rect(G[0] - sw / 2 + 7, G[1] - sh / 2 + 7, sw, sh, fill="#000", fill_opacity=.38, filter="url(#b4)"),
          rect(G[0] - sw / 2, G[1] - sh / 2, sw, sh, fill="url(#redSlash)"),
          rect(G[0] - sw / 2, G[1] - sh / 2 + 4, sw, 5, fill="#fff", fill_opacity=.4)]
    E.append(g(g(sl, transform=f"rotate(45 {G[0]} {G[1]})"), clip_path="url(#signClip)"))
    a0, a1 = polar(*G, R + 21, -158), polar(*G, R + 21, -28)
    E.append(path(f"M{n(a0[0])},{n(a0[1])} A{R + 21},{R + 21} 0 0 1 {n(a1[0])},{n(a1[1])}",
                  fill="none", stroke="#fff", stroke_opacity=.55, stroke_width=7, stroke_linecap="round", filter="url(#b1)"))
    B += E
    return svg("WebBlocker — Escudo Esmaltado", D, B)


# ----------------------------------------------------------------------------- 2. Bóveda

def icon2():
    D, B = [], []
    C = 512
    rnd = random.Random(7)
    D += [lin("bg", [(0, "#8C939E"), (.45, "#565C66"), (1, "#272B32")]),
          noise("brushW", "0.0016 0.4", 3, "#fff", 2.2, -1.05),
          noise("brushK", "0.0016 0.4", 9, "#000", 2.2, -1.05),
          blur("b18", 18), blur("b8", 8), blur("b3", 3), blur("b1", 1),
          lin("frame", [(0, "#D2D6DD"), (.5, "#7B828D"), (1, "#353A42")], 0, 150, 0, 874, user=True),
          lin("frameRim", [(0, "#fff", .7), (.5, "#fff", .05), (1, "#000", .4)], 0, 150, 0, 874, user=True),
          rad("gap", [(0, "#30353c"), (.92, "#15181c"), (1, "#08090b")], cx=512, cy=512, r=306, user=True),
          lin("door", [(0, "#E8EBF0"), (.5, "#A4ABB5"), (1, "#5F6671")], 0, 220, 0, 804, user=True),
          rad("knob", [(0, "#FFFFFF"), (.28, "#E6E9EE"), (.7, "#8A919C"), (1, "#40454D")], cx=.36, cy=.3, r=.78),
          lin("hub", [(0, "#E2E6EB"), (.55, "#8E959F"), (1, "#4A5058")]),
          lin("knurlShade", [(0, "#fff", .45), (.5, "#fff", 0), (1, "#000", .5)], 0, 380, 0, 644, user=True),
          lin("dial", [(0, "#FBFCFD"), (1, "#B8BEC7")]),
          lin("hex", [(0, "#F0F2F5"), (.5, "#A4ABB5"), (1, "#4D535C")]),
          rad("ocean", [(0, "#B8EEFF"), (.35, "#3FA3F2"), (.78, "#1559BE"), (1, "#0A2B6E")], cx=.38, cy=.32, r=.76),
          rad("sphereShade", [(0, "#000", 0), (.6, "#000", 0), (1, "#021038", .65)], cx=.44, cy=.4, r=.62),
          rad("spec", [(0, "#fff", .95), (1, "#fff", 0)]),
          lin("redTri", [(0, "#FF6B5B"), (1, "#B3121A")]),
          lin("plateEdge", [(0, "#fff", .4), (.5, "#fff", 0), (1, "#000", .45)]),
          RIVET,
          clip("doorClip", circle(C, C, 292)),
          clip("dialGlobe", circle(C, C, 54))]

    B += [rect(0, 0, 1024, 1024, fill="url(#bg)"),
          rect(0, 0, 1024, 1024, fill="#fff", filter="url(#brushW)", opacity=.32),
          rect(0, 0, 1024, 1024, fill="#000", filter="url(#brushK)", opacity=.35)]
    # slotted corner screws
    for (x, y) in [(206, 206), (818, 206), (206, 818), (818, 818)]:
        a = rnd.uniform(0, 180)
        B += [circle(x + 2, y + 4, 19, fill="#000", fill_opacity=.45, filter="url(#b3)"),
              circle(x, y, 18, fill="url(#knob)"),
              g([rect(x - 13, y - 2.5, 26, 5, rx=2, fill="#2b2f35"), rect(x - 13, y + 1.5, 26, 1.6, fill="#fff", fill_opacity=.5)],
                transform=f"rotate({n(a)} {x} {y})")]

    # frame
    B += [circle(C, C + 24, 362, fill="#000", fill_opacity=.65, filter="url(#b18)"),
          circle(C, C, 360, fill="url(#frame)"),
          circle(C, C, 357, fill="none", stroke="url(#frameRim)", stroke_width=6),
          circle(C, C, 346, fill="none", stroke="#000", stroke_opacity=.18, stroke_width=2),
          circle(C, C, 312, fill="none", stroke="#fff", stroke_opacity=.35, stroke_width=3)]
    for i in range(16):
        x, y = polar(C, C, 331, 360 * i / 16 + 11.25)
        rot = rnd.uniform(0, 60)
        hexpts = [polar(x, y, 13, rot + 60 * k) for k in range(6)]
        B += [circle(x + 2, y + 4, 14, fill="#000", fill_opacity=.45, filter="url(#b3)"),
              poly(hexpts, fill="url(#hex)", stroke="#2c3036", stroke_width=1.2),
              circle(x, y, 6.5, fill="url(#knob)")]
    B += [circle(C, C, 306, fill="url(#gap)"),
          circle(C, C + 9, 292, fill="#000", fill_opacity=.7, filter="url(#b8)"),
          circle(C, C, 292, fill="url(#door)")]

    rings, r = [], 4.0
    while r < 292:
        col = "#fff" if rnd.random() < .5 else "#000"
        rings.append(circle(C, C, r, fill="none", stroke=col, stroke_opacity=rnd.uniform(.02, .075), stroke_width=1.3))
        r += rnd.uniform(1.4, 2.8)
    B.append(g(rings))

    def wedge(ang, spread, rr):
        p1, p2 = polar(C, C, rr, ang - spread), polar(C, C, rr, ang + spread)
        return f"M{C},{C} L{n(p1[0])},{n(p1[1])} A{rr},{rr} 0 0 1 {n(p2[0])},{n(p2[1])} Z"
    B.append(g([path(wedge(-128, 13, 300) + " " + wedge(52, 13, 300), fill="#fff", fill_opacity=.5, filter="url(#b18)"),
                path(wedge(-38, 11, 300) + " " + wedge(142, 11, 300), fill="#000", fill_opacity=.2, filter="url(#b18)")],
               clip_path="url(#doorClip)"))
    B += [circle(C, C, 290, fill="none", stroke="#fff", stroke_opacity=.55, stroke_width=3),
          circle(C, C, 228, fill="none", stroke="#30353b", stroke_opacity=.75, stroke_width=5),
          circle(C, C + 2.5, 231, fill="none", stroke="#fff", stroke_opacity=.45, stroke_width=2)]
    for i in range(28):
        x, y = polar(C, C, 264, 360 * i / 28)
        B.append(rivet(x, y, 7.5))

    # handle wheel: four spokes with ball knobs
    spokes = []
    for k in range(4):
        ang = 45 + 90 * k
        ux, uy = math.cos(math.radians(ang)), math.sin(math.radians(ang))
        px, py = -uy, ux
        if py > 0:
            px, py = -px, -py
        hw, r0, r1 = 17, 120, 228
        corners = [(C + ux * r0 + px * hw, C + uy * r0 + py * hw), (C + ux * r1 + px * hw, C + uy * r1 + py * hw),
                   (C + ux * r1 - px * hw, C + uy * r1 - py * hw), (C + ux * r0 - px * hw, C + uy * r0 - py * hw)]
        mx, my = C + ux * 175, C + uy * 175
        gid = f"spoke{k}"
        D.append(lin(gid, [(0, "#F7F9FB"), (.22, "#FFFFFF"), (.5, "#A9B0BB"), (.82, "#535962"), (1, "#3A3F47")],
                     mx + px * hw, my + py * hw, mx - px * hw, my - py * hw, user=True))
        kx, ky = C + ux * 246, C + uy * 246
        spokes.append(g([poly([(x + 8, y + 16) for x, y in corners], fill="#000", fill_opacity=.45, filter="url(#b8)"),
                         circle(kx + 8, ky + 16, 33, fill="#000", fill_opacity=.45, filter="url(#b8)")]))
        spokes.append(poly(corners, fill=f"url(#{gid})", stroke="#30343a", stroke_width=1.2))
        cx_, cy_ = C + ux * 214, C + uy * 214
        collar = [(cx_ + px * (hw + 4) - ux * 7, cy_ + py * (hw + 4) - uy * 7), (cx_ + px * (hw + 4) + ux * 7, cy_ + py * (hw + 4) + uy * 7),
                  (cx_ - px * (hw + 4) + ux * 7, cy_ - py * (hw + 4) + uy * 7), (cx_ - px * (hw + 4) - ux * 7, cy_ - py * (hw + 4) - uy * 7)]
        spokes.append(poly(collar, fill=f"url(#{gid})", stroke="#30343a", stroke_width=1.2))
        spokes.append(circle(kx, ky, 32, fill="url(#knob)"))
        spokes.append(circle(kx, ky, 32, fill="none", stroke="#30343a", stroke_opacity=.6, stroke_width=1.5))
    B += spokes

    # hub plate and combination dial
    B += [circle(C, C + 12, 152, fill="#000", fill_opacity=.5, filter="url(#b8)"),
          circle(C, C, 150, fill="url(#hub)"),
          circle(C, C, 148, fill="none", stroke="url(#plateEdge)", stroke_width=4),
          circle(C, C + 8, 134, fill="#000", fill_opacity=.55, filter="url(#b8)"),
          circle(C, C, 132, fill="#2E3339")]
    kn_light, kn_dark = [], []
    for i in range(168):
        a = 360 * i / 168
        p1, p2 = polar(C, C, 119, a), polar(C, C, 131, a)
        (kn_light if i % 2 == 0 else kn_dark).append(line(*p1, *p2))
    B += [g(kn_light, stroke="#C3C9D2", stroke_width=2.6), g(kn_dark, stroke="#16191d", stroke_width=2.2),
          circle(C, C, 125, fill="none", stroke="url(#knurlShade)", stroke_width=13),
          circle(C, C, 118, fill="url(#dial)"),
          circle(C, C, 118, fill="none", stroke="#23272d", stroke_width=2)]
    fine = []
    r = 60
    while r < 116:
        fine.append(circle(C, C, r, fill="none", stroke="#000" if rnd.random() < .5 else "#fff", stroke_opacity=rnd.uniform(.02, .06), stroke_width=1))
        r += rnd.uniform(1.4, 2.6)
    B.append(g(fine))
    ticks = []
    for i in range(100):
        a = -90 + 3.6 * i
        r0 = 97 if i % 10 == 0 else (102 if i % 5 == 0 else 106)
        ticks.append(line(*polar(C, C, r0, a), *polar(C, C, 114, a), stroke_width=3 if i % 10 == 0 else 1.6))
    B.append(g(ticks, stroke="#23272d", stroke_linecap="round"))
    nums = []
    for i in range(10):
        a = -90 + 36 * i
        x, y = polar(C, C, 84, a)
        nums.append(text(n(x), n(y), str(i * 10), transform=f"rotate({n(a + 90)} {n(x)} {n(y)})"))
    B.append(g(nums, font_family="Helvetica Neue, Helvetica, Arial, Liberation Sans, sans-serif", font_size=15,
               font_weight=700, fill="#23272d", text_anchor="middle", dominant_baseline="central"))
    B += [circle(C, C + 3, 64, fill="#000", fill_opacity=.45, filter="url(#b3)"),
          circle(C, C, 62, fill="#2a2e35"),
          circle(C, C, 61, fill="none", stroke="url(#plateEdge)", stroke_width=3),
          g([circle(C, C, 54, fill="url(#ocean)"),
             globe_grid(C, C, 54, stroke="#E4F6FF", width=2.6, opacity=.65),
             circle(C, C, 54, fill="url(#sphereShade)"),
             ellipse(C - 18, C - 26, 26, 13, fill="url(#spec)", transform=f"rotate(-30 {C - 18} {C - 26})")],
            clip_path="url(#dialGlobe)"),
          poly([(C - 10, 359), (C + 10, 359), (C, 376)], fill="url(#redTri)", stroke="#5a0a0e", stroke_width=1.2)]
    return svg("WebBlocker — Bóveda", D, B)


# ----------------------------------------------------------------------------- 3. Campana de Cristal

def icon3():
    D, B = [], []
    rnd = random.Random(3)
    fold = []
    for i in range(17):
        base = "#A3182E" if i % 2 == 0 else "#5B0716"
        fold.append((i / 16, base))
    G, R = (512, 452), 138
    D += [lin("curtain", fold, 0, 0, 1, 0),
          rad("spot", [(0, "#FFD7DE", .45), (.5, "#FF8FA0", .12), (1, "#000", 0)], cx=512, cy=260, r=560, user=True),
          rad("vignette", [(0, "#000", 0), (.62, "#000", 0), (1, "#1a0006", .7)], cx=512, cy=470, r=700, user=True),
          noise("velvet", "0.85", 5, "#000", 3, -1.5, octaves=1),
          lin("table", [(0, "#3d0b16"), (1, "#110308")], 0, 788, 0, 1024, user=True),
          blur("b30", 30), blur("b14", 14), blur("b6", 6), blur("b3", 3), blur("b1", 1.1),
          lin("woodSide", [(0, "#1E0D05"), (.12, "#55290F"), (.3, "#8F552D"), (.45, "#A1653A"), (.62, "#6D3A1B"), (.85, "#3A1C0B"), (1, "#190a03")],
              220, 0, 804, 0, user=True),
          lin("woodTop", [(0, "#A86A3E"), (.5, "#7A4321"), (1, "#552A10")], 0, 710, 0, 810, user=True),
          noise("grainH", "0.004 0.18", 4, "#1a0802", 2.6, -1.25),
          lin("brass", [(0, "#FFF3C2"), (.35, "#E3B24A"), (.7, "#9C6B12"), (1, "#5E3F06")]),
          lin("brassH", [(0, "#6b4708"), (.3, "#D6A43C"), (.5, "#FFF0B5"), (.7, "#C99630"), (1, "#5E3F06")]),
          rad("halo", [(0, "#7FE9FF", .7), (.45, "#3BB7FF", .25), (1, "#3BB7FF", 0)], cx=G[0], cy=G[1], r=300, user=True),
          rad("ocean", [(0, "#8BE4FF"), (.3, "#2B95EA"), (.72, "#0F4FB0"), (1, "#061F59")], cx=.4, cy=.34, r=.75),
          rad("sphereShade", [(0, "#000", 0), (.58, "#000", 0), (1, "#010a26", .7)], cx=.44, cy=.4, r=.62),
          rad("spec", [(0, "#fff", .95), (1, "#fff", 0)]),
          rad("knob", [(0, "#FFFFFF"), (.3, "#F0E6C0"), (.7, "#B98A2E"), (1, "#5A3C07")], cx=.36, cy=.3, r=.78),
          lin("glassFill", [(0, "#fff", .26), (.09, "#fff", .07), (.5, "#fff", .02), (.9, "#fff", .07), (1, "#fff", .22)], 242, 0, 782, 0, user=True),
          lin("hiL", [(0, "#fff", 0), (.25, "#fff", .55), (.75, "#fff", .7), (1, "#fff", .2)], 0, 740, 0, 210, user=True),
          lin("plaque", [(0, "#FFF0B8"), (.4, "#D9A846"), (1, "#8A5E10")]),
          clip("globeClip", circle(*G, R)),
          clip("domeClip", path("M242,758 L246,430 C246,268 364,196 512,196 C660,196 778,268 778,430 L782,758 A270,44 0 0 1 242,758 Z"))]

    B += [rect(0, 0, 1024, 1024, fill="url(#curtain)"),
          rect(0, 0, 1024, 1024, fill="url(#spot)"),
          rect(0, 0, 1024, 790, fill="#000", filter="url(#velvet)", opacity=.12),
          rect(0, 0, 1024, 1024, fill="url(#vignette)"),
          rect(0, 788, 1024, 236, fill="url(#table)"),
          rect(0, 788, 1024, 2, fill="#ff8a9c", fill_opacity=.25),
          ellipse(512, 872, 360, 56, fill="#000", fill_opacity=.75, filter="url(#b14)")]

    # wooden plinth
    base_side = "M220,760 L220,828 A292,50 0 0 0 804,828 L804,760 A292,50 0 0 1 220,760 Z"
    B += [path(base_side, fill="url(#woodSide)"),
          path(base_side, fill="#000", filter="url(#grainH)", opacity=.55),
          path("M220,812 A292,50 0 0 0 804,812", fill="none", stroke="#000", stroke_opacity=.35, stroke_width=3),
          path("M220,815 A292,50 0 0 0 804,815", fill="none", stroke="#ffb27a", stroke_opacity=.18, stroke_width=2),
          ellipse(512, 760, 292, 50, fill="url(#woodTop)")]
    grain = []
    for i in range(14):
        k = 1 - i / 15
        grain.append(ellipse(512 + rnd.uniform(-6, 6), 760 + rnd.uniform(-2, 2), 286 * k, 48 * k, fill="none",
                             stroke="#2a1205", stroke_opacity=rnd.uniform(.12, .25), stroke_width=rnd.uniform(1, 2.2)))
    B += [g(grain),
          path("M220,762 A292,50 0 0 0 804,762", fill="none", stroke="url(#brassH)", stroke_width=6),
          ellipse(512, 758, 276, 46, fill="none", stroke="#1a0904", stroke_opacity=.85, stroke_width=7)]
    # plaque
    B += [rect(432, 812, 160, 36, rx=5, fill="#000", fill_opacity=.4, filter="url(#b3)"),
          rect(432, 808, 160, 36, rx=5, fill="url(#plaque)", stroke="#5c3d07", stroke_width=1.5),
          rect(436, 812, 152, 28, rx=3, fill="none", stroke="#fff6d0", stroke_opacity=.45, stroke_width=1),
          circle(445, 826, 3.4, fill="#7a5410"), circle(579, 826, 3.4, fill="#7a5410"),
          text(512, 827.5, "INTERNET", font_family="Georgia, Times New Roman, DejaVu Serif, serif", font_size=15, font_weight=700,
               letter_spacing=3.2, fill="#fff3c6", fill_opacity=.6, text_anchor="middle", dominant_baseline="central", transform="translate(0 1)"),
          text(512, 827.5, "INTERNET", font_family="Georgia, Times New Roman, DejaVu Serif, serif", font_size=15, font_weight=700,
               letter_spacing=3.2, fill="#4a3004", text_anchor="middle", dominant_baseline="central")]

    # back rim of the glass, halo
    B += [path("M242,758 A270,44 0 0 1 782,758", fill="none", stroke="#fff", stroke_opacity=.22, stroke_width=3),
          circle(*G, 300, fill="url(#halo)")]

    # desk globe stand
    B += [ellipse(512, 750, 82, 18, fill="#000", fill_opacity=.5, filter="url(#b3)"),
          ellipse(512, 744, 78, 17, fill="url(#brass)"),
          path("M446,744 C460,716 492,712 512,712 C532,712 564,716 578,744 Z", fill="url(#brassH)"),
          rect(504, 608, 16, 108, fill="url(#brassH)"),
          ellipse(512, 640, 13, 5, fill="url(#brass)"), ellipse(512, 690, 15, 6, fill="url(#brass)")]

    # network globe
    nodes = []
    tilt = math.radians(23.5)
    for _ in range(34):
        lat = math.asin(rnd.uniform(-.92, .92))
        lon = rnd.uniform(-math.pi, math.pi)
        x, y, z = R * math.cos(lat) * math.sin(lon), -R * math.sin(lat), R * math.cos(lat) * math.cos(lon)
        xr, yr = x * math.cos(tilt) - y * math.sin(tilt), x * math.sin(tilt) + y * math.cos(tilt)
        nodes.append((G[0] + xr, G[1] + yr, z, (x, y, z)))
    vis = [p for p in nodes if p[2] > R * .12]
    links = set()
    for i, p in enumerate(vis):
        d = sorted(((math.dist(p[3], q[3]), j) for j, q in enumerate(vis) if j != i))[:2]
        for _, j in d:
            links.add(tuple(sorted((i, j))))
    net_lines = []
    for i, j in links:
        p, q = vis[i], vis[j]
        mx, my = (p[0] + q[0]) / 2, (p[1] + q[1]) / 2
        cx_, cy_ = G[0] + (mx - G[0]) * 1.14, G[1] + (my - G[1]) * 1.14
        net_lines.append(path(f"M{n(p[0])},{n(p[1])} Q{n(cx_)},{n(cy_)} {n(q[0])},{n(q[1])}"))
    globe = [circle(*G, R, fill="url(#ocean)"),
             globe_grid(*G, R, stroke="#9fdcff", width=2.4, opacity=.35, tilt=23.5),
             g(net_lines, fill="none", stroke="#7FF3FF", stroke_width=5, stroke_opacity=.35, filter="url(#b3)"),
             g(net_lines, fill="none", stroke="#C9FBFF", stroke_width=2.2, stroke_opacity=.85),
             g([circle(x, y, 9 * (.55 + .45 * z / R), fill="#7FF3FF", fill_opacity=.55) for x, y, z, _ in vis], filter="url(#b3)"),
             g([circle(x, y, 4.4 * (.55 + .45 * z / R), fill="#F2FFFF") for x, y, z, _ in vis]),
             circle(*G, R, fill="url(#sphereShade)"),
             ellipse(G[0] - 50, G[1] - 62, 58, 30, fill="url(#spec)", transform=f"rotate(-35 {G[0] - 50} {G[1] - 62})")]
    B.append(g(globe, clip_path="url(#globeClip)"))
    B.append(circle(*G, R, fill="none", stroke="#9ff1ff", stroke_opacity=.35, stroke_width=2))

    # meridian half-ring through the tilted poles
    rr = R + 18
    p0, p1 = polar(*G, rr, -90 + 23.5), polar(*G, rr, 90 + 23.5)
    B += [path(f"M{n(p0[0])},{n(p0[1])} A{rr},{rr} 0 0 1 {n(p1[0])},{n(p1[1])}", fill="none", stroke="#000", stroke_opacity=.35, stroke_width=14, filter="url(#b3)", transform="translate(3 5)"),
          path(f"M{n(p0[0])},{n(p0[1])} A{rr},{rr} 0 0 1 {n(p1[0])},{n(p1[1])}", fill="none", stroke="url(#brassH)", stroke_width=12, stroke_linecap="round"),
          path(f"M{n(p0[0])},{n(p0[1])} A{rr},{rr} 0 0 1 {n(p1[0])},{n(p1[1])}", fill="none", stroke="#fff6cf", stroke_opacity=.55, stroke_width=2.5, transform="translate(-1.5 -1.5)"),
          circle(*polar(*G, R + 6, -90 + 23.5), 8, fill="url(#knob)"),
          circle(*polar(*G, R + 6, 90 + 23.5), 8, fill="url(#knob)"),
          circle(512, G[1] + rr, 11, fill="url(#knob)")]

    # glass dome
    dome = "M242,758 L246,430 C246,268 364,196 512,196 C660,196 778,268 778,430 L782,758"
    B += [path(dome + " A270,44 0 0 1 242,758 Z", fill="url(#glassFill)"),
          g([circle(*G, 230, fill="#5fd6ff", fill_opacity=.08, filter="url(#b30)")], clip_path="url(#domeClip)"),
          path(dome, fill="none", stroke="#fff", stroke_opacity=.5, stroke_width=3.5),
          path("M256,752 L260,432 C260,280 372,212 512,212 C652,212 764,280 764,432 L768,752", fill="none", stroke="#fff", stroke_opacity=.14, stroke_width=2),
          path("M270,738 L273,432 C273,316 336,246 430,220", fill="none", stroke="url(#hiL)", stroke_width=18, stroke_linecap="round", filter="url(#b3)"),
          path("M283,700 L285,440 C285,350 322,292 380,256", fill="none", stroke="#fff", stroke_opacity=.75, stroke_width=4, stroke_linecap="round"),
          path("M752,700 L750,470", fill="none", stroke="#fff", stroke_opacity=.35, stroke_width=7, stroke_linecap="round", filter="url(#b1)"),
          path("M596,222 C660,236 712,272 738,326", fill="none", stroke="#fff", stroke_opacity=.45, stroke_width=12, stroke_linecap="round", filter="url(#b6)"),
          path("M610,234 C650,244 688,266 712,298", fill="none", stroke="#fff", stroke_opacity=.6, stroke_width=3, stroke_linecap="round"),
          path("M242,758 A270,44 0 0 0 782,758", fill="none", stroke="#fff", stroke_opacity=.16, stroke_width=16),
          path("M242,758 A270,44 0 0 0 782,758", fill="none", stroke="#fff", stroke_opacity=.55, stroke_width=3),
          twinkle(312, 318, 22, .95), twinkle(735, 640, 10, .6)]
    # knob on top
    B += [path("M494,200 C496,188 500,182 504,178 L520,178 C524,182 528,188 530,200 Z", fill="#fff", fill_opacity=.18, stroke="#fff", stroke_opacity=.45, stroke_width=2),
          circle(512, 154, 30, fill="#fff", fill_opacity=.12),
          circle(512, 154, 30, fill="none", stroke="#fff", stroke_opacity=.55, stroke_width=3),
          ellipse(501, 141, 13, 8, fill="#fff", fill_opacity=.75, transform="rotate(-30 501 141)"),
          path("M492,172 A30,30 0 0 0 534,170", fill="none", stroke="#fff", stroke_opacity=.35, stroke_width=4)]
    return svg("WebBlocker — Campana de Cristal", D, B)


# ----------------------------------------------------------------------------- 4. Alto

def rounded_poly(cx, cy, R, sides, rot, corner):
    pts = [polar(cx, cy, R, rot + 360 * i / sides) for i in range(sides)]

    def towards(a, b, dist):
        dx, dy = b[0] - a[0], b[1] - a[1]
        L = math.hypot(dx, dy)
        return a[0] + dx / L * dist, a[1] + dy / L * dist
    d = ""
    for i in range(sides):
        p0, p1, p2 = pts[i - 1], pts[i], pts[(i + 1) % sides]
        a, b = towards(p1, p0, corner), towards(p1, p2, corner)
        d += (f"M{n(a[0])},{n(a[1])}" if i == 0 else f" L{n(a[0])},{n(a[1])}") + f" Q{n(p1[0])},{n(p1[1])} {n(b[0])},{n(b[1])}"
    return d + " Z"


def cloud(cx, cy, s, puffs):
    return "".join(circle(cx + dx * s, cy + dy * s, r * s) for dx, dy, r in puffs)


def icon4():
    D, B = [], []
    C = (512, 446)
    outer = rounded_poly(*C, 300, 8, 22.5, 15)
    inner = rounded_poly(*C, 274, 8, 22.5, 11)
    D += [lin("sky", [(0, "#0F63DB"), (.5, "#3E9BF4"), (1, "#B4E1FF")]),
          rad("sun", [(0, "#fff", .85), (.35, "#fff", .25), (1, "#fff", 0)], cx=210, cy=180, r=380, user=True),
          blur("b20", 20), blur("b8", 8), blur("b3", 3), blur("b2", 2), blur("b1", 1),
          dshadow("signShadow", 8, 22, 22, .42, "#06306b"),
          lin("border", [(0, "#FFFFFF"), (1, "#DCE1EA")], 0, 130, 0, 782, user=True),
          lin("red", [(0, "#FF5A49"), (.5, "#E21C23"), (1, "#A00B14")], 214, 158, 810, 754, user=True),
          lin("sheen", [(0, "#fff", .32), (1, "#fff", 0)]),
          lin("pole", [(0, "#5E656F"), (.22, "#C9CFD7"), (.38, "#F4F6F8"), (.6, "#9DA4AE"), (1, "#4C525B")]),
          lin("clamp", [(0, "#4f555d"), (.3, "#d8dce2"), (.5, "#ffffff"), (.75, "#8c939d"), (1, "#3e434a")]),
          RIVET,
          rad("washer", [(0, "#f6f7f9"), (.7, "#aab1bb"), (1, "#5d636c")], cx=.4, cy=.35, r=.75),
          f'<pattern id="beads" width="12" height="20.78" patternUnits="userSpaceOnUse">{circle(3, 3, 2.1, fill="#fff")}{circle(9, 13.39, 2.1, fill="#fff")}</pattern>',
          f'<path id="oct" d="{outer}"/>', f'<path id="redOct" d="{inner}"/>',
          clip("redClip", use("#redOct")),
          clip("globeClip", circle(*C, 138))]

    B += [rect(0, 0, 1024, 1024, fill="url(#sky)"), rect(0, 0, 1024, 1024, fill="url(#sun)")]
    puffs = [(-130, 12, 58), (-66, -26, 78), (20, -44, 92), (108, -10, 70), (170, 18, 50), (-20, 26, 70), (70, 30, 64)]
    small = [(-50, 0, 34), (0, -22, 44), (52, -2, 36), (8, 12, 38)]
    for cx, cy, s, pf in [(858, 250, .9, small), (160, 560, .85, small), (700, 176, .5, small)]:
        B += [g(cloud(cx, cy + 10, s, pf), fill="#a9cdf3", fill_opacity=.8, filter="url(#b3)"),
              g(cloud(cx, cy, s, pf), fill="#fff", fill_opacity=.9, filter="url(#b2)")]
    for cx, cy, s in [(190, 930, 1.05), (836, 942, 1.15), (520, 1010, 1.35)]:
        B += [g(cloud(cx, cy + 16, s, puffs), fill="#9fc5ee", filter="url(#b3)"),
              g(cloud(cx, cy, s, puffs), fill="#fff", filter="url(#b2)")]

    # pole and clamp
    B += [rect(490, 690, 44, 340, fill="#000", fill_opacity=.25, filter="url(#b8)", transform="translate(10 0)"),
          rect(492, 690, 40, 340, fill="url(#pole)"),
          rect(492, 690, 40, 340, fill="none", stroke="#2f343b", stroke_opacity=.35, stroke_width=1.5)]
    for y in (760, 800, 840, 880):
        B += [circle(512, y, 4.5, fill="#3a3f47", fill_opacity=.7), circle(512, y + 1.2, 4.5, fill="none", stroke="#fff", stroke_opacity=.35, stroke_width=1)]
    B += [rect(482, 728, 60, 22, rx=4, fill="url(#clamp)"), rect(482, 728, 60, 22, rx=4, fill="none", stroke="#30353c", stroke_opacity=.6),
          circle(498, 739, 4, fill="#3a3f47"), circle(526, 739, 4, fill="#3a3f47")]

    # sign
    B += [use("#oct", fill="#fff", filter="url(#signShadow)"),
          use("#oct", fill="url(#border)"),
          use("#oct", fill="none", stroke="#6b7480", stroke_width=3),
          use("#oct", fill="none", stroke="#fff", stroke_opacity=.9, stroke_width=1.5, transform="translate(0 1.5)"),
          use("#redOct", fill="url(#red)")]
    redfx = [rect(180, 130, 664, 664, fill="url(#beads)", opacity=.07),
             ellipse(390, 260, 330, 170, fill="url(#sheen)", transform="rotate(-28 390 260)"),
             use("#redOct", fill="none", stroke="#4a0005", stroke_opacity=.45, stroke_width=10, filter="url(#b3)")]
    B.append(g(redfx, clip_path="url(#redClip)"))

    # globe glyph, screen printed with a slight relief
    def glyph(color, op, extra=None):
        parts = [circle(*C, 138, fill="none", stroke_width=24),
                 g([ellipse(*C, 61, 138, fill="none", stroke_width=19),
                    line(C[0] - 150, C[1], C[0] + 150, C[1], stroke_width=19),
                    path(f"M{C[0] - 150},{C[1] - 72} Q{C[0]},{C[1] - 53} {C[0] + 150},{C[1] - 72}", fill="none", stroke_width=17),
                    path(f"M{C[0] - 150},{C[1] + 72} Q{C[0]},{C[1] + 53} {C[0] + 150},{C[1] + 72}", fill="none", stroke_width=17)],
                   clip_path="url(#globeClip)")]
        return g(parts, stroke=color, stroke_opacity=op, **(extra or {}))
    B += [g(glyph("#5d0309", .5), transform="translate(3 6)", filter="url(#b2)"),
          glyph("#FFFFFF", 1),
          g(glyph("#ffffff", 1), opacity=0)]

    # bolts with washers
    for y in (210, 682):
        B += [circle(C[0] + 2, y + 4, 17, fill="#000", fill_opacity=.35, filter="url(#b2)"),
              circle(C[0], y, 16, fill="url(#washer)"),
              circle(C[0], y, 16, fill="none", stroke="#5b616b", stroke_width=1),
              rivet(C[0], y, 9.5, sh=.3)]
    return svg("WebBlocker — Alto", D, B)


# ----------------------------------------------------------------------------- 5. Cortafuegos

def icon5():
    D, B = [], []
    rnd = random.Random(21)
    D += [lin("bg", [(0, "#F4F7FC"), (.55, "#DCE3EE"), (1, "#B9C5D8")]),
          rad("bgHi", [(0, "#fff", .9), (1, "#fff", 0)], cx=512, cy=180, r=520, user=True),
          dshadow("win", 0, 18, 24, .28, "#1b2a4a"),
          lin("title", [(0, "#F8F9FB"), (1, "#E3E7EE")]),
          lin("hero", [(0, "#FFB1C8"), (.5, "#C7A7FF"), (1, "#8EC5FF")], 0, 0, 1, 1),
          lin("brickShade", [(0, "#fff", .28), (.12, "#fff", .06), (.75, "#000", 0), (1, "#000", .3)]),
          lin("topFace", [(0, "#F2A27F"), (1, "#C85F3D")]),
          lin("mortar", [(0, "#E4DCCF"), (1, "#B9AE9C")], 0, 330, 0, 930, user=True),
          dshadow("brickSh", 0, 3, 2, .45, "#3b1308"),
          dshadow("wallSh", 0, -6, 12, .35, "#3b1308"),
          noise("speck", "0.9", 7, "#2a0a02", 3.2, -1.75, octaves=2),
          noise("speckL", "0.6", 13, "#ffe0c8", 3.2, -1.85, octaves=2),
          blur("b2", 2),
          rad("noGlow", [(0, "#ff4d4d", .5), (1, "#ff4d4d", 0)])]

    B += [rect(0, 0, 1024, 1024, fill="url(#bg)"), rect(0, 0, 1024, 1024, fill="url(#bgHi)")]
    # browser window
    wx, wy, ww, wh = 150, 150, 724, 620
    B += [rect(wx, wy, ww, wh, rx=34, fill="#fff", filter="url(#win)"),
          path(f"M{wx},{wy + 34} A34,34 0 0 1 {wx + 34},{wy} L{wx + ww - 34},{wy} A34,34 0 0 1 {wx + ww},{wy + 34} L{wx + ww},{wy + 78} L{wx},{wy + 78} Z", fill="url(#title)"),
          rect(wx, wy + 78, ww, 1.5, fill="#cfd5de"),
          rect(wx, wy, ww, wh, rx=34, fill="none", stroke="#b7c0cd", stroke_width=1.5)]
    for i, (c, s) in enumerate([("#FF5F57", "#E0443E"), ("#FEBC2E", "#DEA123"), ("#28C840", "#1AAB29")]):
        B.append(circle(wx + 50 + i * 38, wy + 39, 12.5, fill=c, stroke=s, stroke_width=1.2))
    B += [rect(wx + 180, wy + 19, 460, 40, rx=20, fill="#fff", stroke="#d3d9e2", stroke_width=1.5),
          circle(wx + 208, wy + 39, 10, fill="none", stroke="#9aa3b2", stroke_width=2.4),
          ellipse(wx + 208, wy + 39, 4.5, 10, fill="none", stroke="#9aa3b2", stroke_width=2),
          line(wx + 198, wy + 39, wx + 218, wy + 39, stroke="#9aa3b2", stroke_width=2),
          rect(wx + 230, wy + 33, 170, 12, rx=6, fill="#c9d0da"),
          rect(wx + 408, wy + 33, 70, 12, rx=6, fill="#dfe4eb"),
          circle(wx + 614, wy + 39, 22, fill="url(#noGlow)"),
          circle(wx + 614, wy + 39, 12, fill="#F23D3D"),
          rect(wx + 607, wy + 37, 14, 4, rx=2, fill="#fff")]
    # page underneath: a flashy video page
    B += [rect(wx + 34, wy + 108, ww - 68, 208, rx=16, fill="url(#hero)"),
          circle(wx + 150, wy + 170, 30, fill="#fff", fill_opacity=.35), circle(wx + 250, wy + 250, 46, fill="#fff", fill_opacity=.2),
          circle(wx + ww - 170, wy + 212, 46, fill="#fff", fill_opacity=.94),
          poly([(wx + ww - 185, wy + 186), (wx + ww - 185, wy + 238), (wx + ww - 142, wy + 212)], fill="#E9417A"),
          rect(wx + 60, wy + 282, ww - 120, 8, rx=4, fill="#fff", fill_opacity=.6),
          rect(wx + 60, wy + 282, (ww - 120) * .38, 8, rx=4, fill="#E9417A")]
    for i in range(3):
        x0 = wx + 34 + i * ((ww - 68 + 20) / 3)
        B += [rect(x0, wy + 336, (ww - 68 - 40) / 3, 118, rx=12, fill=["#FFD9A8", "#BDE7D3", "#C9D7FF"][i]),
              rect(x0, wy + 466, (ww - 68 - 40) / 3 * .9, 10, rx=5, fill="#d5dbe4"),
              rect(x0, wy + 484, (ww - 68 - 40) / 3 * .6, 10, rx=5, fill="#e3e7ee")]

    # brick wall in front, stepped like it is still being built
    pitch_x, pitch_y, bw, bh = 158, 66, 150, 58
    colors = ["#C4492E", "#B5402A", "#D05A36", "#A93B26", "#C85237", "#BB452D", "#D46440", "#9F3522"]
    limits = {6: 410, 5: 700}
    tops = {}
    bricks = []
    for k in range(7):
        y = 870 - pitch_y * k
        off = -pitch_x / 2 if k % 2 else 0
        x = 96 + off - pitch_x
        while x < 940:
            x0, x1 = x, x + bw
            lim = limits.get(k)
            if lim is None or x1 <= lim + 4:
                bricks.append((x0, y, bw, bh, k))
            x += pitch_x
    for (x, y, w, h, k) in bricks:
        tops[(round(x), k)] = True
    wall_top = {}
    for (x, y, w, h, k) in bricks:
        covered = any(abs(x2 + pitch_x / 2 - x) < 1 or abs(x2 - pitch_x / 2 - x) < 1 for (x2, y2, w2, h2, k2) in bricks if k2 == k + 1)
        if not covered:
            wall_top[(x, k)] = (x, y, w)
    # mortar silhouette
    sil = []
    for (x, y, w, h, k) in bricks:
        sil.append(rect(x - 4, y - 4, w + 8, h + 8))
    brick_els, shade_els = [], []
    for (x, y, w, h, k) in bricks:
        c = rnd.choice(colors)
        brick_els.append(rect(x, y, w, h, rx=5, fill=c))
        shade_els.append(rect(x, y, w, h, rx=5, fill="url(#brickShade)"))
        if rnd.random() < .22:
            cx_, cy_ = x + rnd.uniform(15, w - 15), y + rnd.uniform(12, h - 12)
            shade_els.append(ellipse(cx_, cy_, rnd.uniform(5, 12), rnd.uniform(3, 6), fill="#5a1a0c", fill_opacity=.25))
    faces = []
    for (x, y, w) in wall_top.values():
        faces.append(poly([(x - 2, y - 4), (x + w + 2, y - 4), (x + w - 8, y - 18), (x + 8, y - 18)], fill="#CDBFAD"))
        faces.append(poly([(x + 3, y - 6), (x + w - 3, y - 6), (x + w - 10, y - 16), (x + 10, y - 16)], fill="url(#topFace)"))
    wall = g([g(sil, fill="url(#mortar)"), g(faces),
              g(brick_els, filter="url(#brickSh)"), g(shade_els),
              g(sil, fill="#000", filter="url(#speck)", opacity=.45),
              g([rect(x, y, w, h, rx=5) for (x, y, w, h, k) in bricks], fill="#fff", filter="url(#speckL)", opacity=.35)],
             filter="url(#wallSh)")
    B.append(wall)
    # the next brick, being laid
    nb_y = 870 - pitch_y * 6
    row6 = [b for b in bricks if b[4] == 6]
    nb_x = max(b[0] for b in row6) + pitch_x
    B.append(g([rect(nb_x + 6, nb_y + 10, bw, bh, rx=5, fill="#3b1308", fill_opacity=.35, filter="url(#b2)"),
                poly([(nb_x + 3, nb_y - 6), (nb_x + bw - 3, nb_y - 6), (nb_x + bw - 10, nb_y - 16), (nb_x + 10, nb_y - 16)], fill="url(#topFace)"),
                rect(nb_x, nb_y, bw, bh, rx=5, fill="#CF5634"), rect(nb_x, nb_y, bw, bh, rx=5, fill="url(#brickShade)"),
                rect(nb_x, nb_y, bw, bh, rx=5, fill="#000", filter="url(#speck)", opacity=.45)],
               transform=f"translate(8 -24) rotate(-6 {nb_x + bw / 2} {nb_y + bh / 2})"))
    for i, (dx, dy) in enumerate([(-10, -8), (-22, 6), (-6, 22)]):
        B.append(circle(nb_x + 6 + dx, nb_y + bh + 4 + dy, 3 - i * .6, fill="#D9D0C1"))
    return svg("WebBlocker — Cortafuegos", D, B)


# ----------------------------------------------------------------------------- 6. Candado Mundo

def icon6():
    D, B = [], []
    G, R = (512, 628), 248
    sc = (512, 318)
    D += [lin("bg", [(0, "#FFDC72"), (.5, "#FFA63B"), (1, "#EE5F27")]),
          rad("glow", [(0, "#fff", .55), (1, "#fff", 0)], cx=512, cy=560, r=420, user=True),
          blur("b14", 14), blur("b8", 8), blur("b3", 3), blur("b1", 1.2),
          rad("ocean", [(0, "#A3ECFF"), (.3, "#35A2F2"), (.7, "#1159BE"), (1, "#07276A")], cx=.38, cy=.3, r=.78),
          f'<filter id="land" {FR}><feTurbulence type="fractalNoise" baseFrequency="0.0058" numOctaves="3" seed="11" result="t"/>'
          '<feColorMatrix in="t" type="matrix" values="0 0 0 0 0  0 0 0 0 0  0 0 0 0 0  16 0 0 0 -8.7" result="m"/>'
          '<feGaussianBlur in="m" stdDeviation="0.6" result="m2"/>'
          '<feFlood flood-color="#68D58E" result="c"/><feComposite in="c" in2="m2" operator="in" result="l"/>'
          '<feComposite in="l" in2="SourceGraphic" operator="in"/></filter>',
          noise("landTex", "0.05", 4, "#1f7a45", 3, -1.5),
          rad("sphereShade", [(0, "#000", 0), (.55, "#000", 0), (.85, "#03174a", .35), (1, "#020b2a", .75)], cx=.42, cy=.38, r=.64),
          rad("rimLight", [(0, "#8ff3ff", 0), (.82, "#8ff3ff", 0), (1, "#9ff6ff", .55)], cx=.5, cy=.42, r=.6),
          lin("gloss", [(0, "#fff", .82), (.55, "#fff", .18), (1, "#fff", 0)]),
          lin("belt", [(0, "#FFF4C2"), (.28, "#F4C44A"), (.62, "#B7841B"), (1, "#6E4A0C")], 0, 588, 0, 740, user=True),
          lin("plate", [(0, "#FFF2BE"), (.4, "#E7B748"), (1, "#8A5C0E")]),
          rad("hole", [(0, "#000"), (1, "#2a1a04")]),
          rad("stud", [(0, "#FFFBE6"), (.4, "#F0C65A"), (1, "#7A520C")], cx=.36, cy=.3, r=.78),
          clip("sphereClip", circle(*G, R))]

    B += [rect(0, 0, 1024, 1024, fill="url(#bg)")]
    rays = []
    for i in range(24):
        a0, a1 = 360 * i / 24, 360 * i / 24 + 7.5
        p0, p1 = polar(512, 560, 900, a0), polar(512, 560, 900, a1)
        rays.append(f"M512,560 L{n(p0[0])},{n(p0[1])} L{n(p1[0])},{n(p1[1])} Z")
    B += [path(" ".join(rays), fill="#fff", fill_opacity=.1), rect(0, 0, 1024, 1024, fill="url(#glow)")]

    # shackle (chrome tube)
    def shack(r, dy=0, dx=0):
        return f"M{n(sc[0] - r + dx)},{n(640 + dy)} L{n(sc[0] - r + dx)},{n(sc[1] + dy)} A{n(r)},{n(r)} 0 0 1 {n(sc[0] + r + dx)},{n(sc[1] + dy)} L{n(sc[0] + r + dx)},{n(640 + dy)}"
    B += [path(shack(140, 18, 10), fill="none", stroke="#7a2a05", stroke_opacity=.35, stroke_width=64, filter="url(#b14)"),
          path(shack(140), fill="none", stroke="#4A515D", stroke_width=66),
          path(shack(140), fill="none", stroke="#8C95A3", stroke_width=60),
          path(shack(140), fill="none", stroke="#B6BEC9", stroke_width=46),
          path(shack(132), fill="none", stroke="#DDE2E8", stroke_width=26),
          path(shack(124), fill="none", stroke="#FFFFFF", stroke_opacity=.9, stroke_width=9),
          path(shack(158), fill="none", stroke="#EEF1F5", stroke_opacity=.55, stroke_width=5),
          path(shack(167), fill="none", stroke="#2F353E", stroke_opacity=.5, stroke_width=2.5)]

    # sphere body
    B += [ellipse(512, 892, 220, 26, fill="#7a2a05", fill_opacity=.5, filter="url(#b14)"),
          circle(*G, R + 4, fill="#062060", fill_opacity=.5, filter="url(#b8)")]
    body = [circle(*G, R, fill="url(#ocean)"),
            circle(*G, R, fill="#000", filter="url(#land)"),
            circle(*G, R, fill="#000", filter="url(#landTex)", opacity=.12),
            globe_grid(*G, R, stroke="#E9F8FF", width=3.2, opacity=.35),
            circle(*G, R, fill="url(#sphereShade)"),
            circle(*G, R, fill="url(#rimLight)")]
    B.append(g(body, clip_path="url(#sphereClip)"))

    # brass belt along the equator with studs
    belt = "M264,612 A248,54 0 0 0 760,612 L759,676 A247,54 0 0 1 265,676 Z"
    B += [g([path(belt, fill="#000", fill_opacity=.4, filter="url(#b8)", transform="translate(0 10)")], clip_path="url(#sphereClip)"),
          path(belt, fill="url(#belt)"),
          path("M264,612 A248,54 0 0 0 760,612", fill="none", stroke="#FFF6CE", stroke_opacity=.9, stroke_width=3),
          path("M265,676 A247,54 0 0 0 759,676", fill="none", stroke="#4a3006", stroke_opacity=.7, stroke_width=2.5),
          path("M268,628 A246,54 0 0 0 756,628", fill="none", stroke="#6e4a0c", stroke_opacity=.35, stroke_width=1.5),
          path("M268,660 A246,54 0 0 0 756,660", fill="none", stroke="#fff6ce", stroke_opacity=.35, stroke_width=1.5)]
    for t in (.1, .22, .34, .66, .78, .9):
        ang = math.pi * t
        x = 512 - 246 * math.cos(ang)
        y = 644 + 54 * math.sin(ang)
        s = .55 + .45 * math.sin(ang)
        B += [circle(x + 1.5, y + 3, 8 * s, fill="#000", fill_opacity=.35), circle(x, y, 8 * s, fill="url(#stud)")]

    # escutcheon with keyhole
    B += [ellipse(512, 716, 46, 62, fill="#000", fill_opacity=.45, filter="url(#b3)", transform="translate(2 6)"),
          ellipse(512, 712, 46, 62, fill="url(#plate)"),
          ellipse(512, 712, 46, 62, fill="none", stroke="#5e3f06", stroke_width=2),
          ellipse(512, 712, 39, 55, fill="none", stroke="#FFF4C8", stroke_opacity=.55, stroke_width=1.6),
          path("M512,676 a15,15 0 0 1 9,27 l6,31 a3,3 0 0 1 -3,3.5 l-24,0 a3,3 0 0 1 -3,-3.5 l6,-31 a15,15 0 0 1 9,-27 Z", fill="url(#hole)"),
          path("M500,736 l24,0", stroke="#FFF4C8", stroke_opacity=.6, stroke_width=2, transform="translate(0 3)"),
          circle(512, 664, 5, fill="url(#stud)"), circle(512, 762, 5, fill="url(#stud)")]

    # Aqua gloss
    B += [g([ellipse(512, 470, 182, 96, fill="url(#gloss)"),
             ellipse(424, 472, 30, 16, fill="#fff", fill_opacity=.6, transform="rotate(-25 424 472)", filter="url(#b3)")],
            clip_path="url(#sphereClip)"),
          path("M300,770 A248,248 0 0 0 724,770", fill="none", stroke="#a5f3ff", stroke_opacity=.45, stroke_width=4, filter="url(#b1)")]
    return svg("WebBlocker — Candado Mundo", D, B)


# ----------------------------------------------------------------------------- 7. Reloj de Arena

def profile_path(cx, y0, y1, radius, steps=120):
    left, right = [], []
    for i in range(steps + 1):
        y = y0 + (y1 - y0) * i / steps
        r = radius(y)
        left.append((cx - r, y))
        right.append((cx + r, y))
    pts = left + right[::-1]
    return "M" + " L".join(f"{x:.1f},{y:.1f}" for x, y in pts) + " Z"


def icon7():
    D, B = [], []
    rnd = random.Random(5)
    top_y, bot_y = 188, 800
    glass = ("M624,232 C690,250 702,342 662,410 C622,470 532,492 527,512 C532,532 622,554 662,614 "
             "C702,682 690,774 624,792 L400,792 C334,774 322,682 362,614 C402,554 492,532 497,512 "
             "C492,492 402,470 362,410 C322,342 334,250 400,232 Z")
    D += [rad("bg", [(0, "#3B8A5C"), (.5, "#174D30"), (1, "#08241A")], cx=512, cy=360, r=720, user=True),
          blur("b20", 20), blur("b10", 10), blur("b4", 4), blur("b2", 2), blur("b1", 1),
          lin("wood", [(0, "#24110A"), (.18, "#6A3A1E"), (.38, "#A9693E"), (.52, "#8C5230"), (.78, "#4A2511"), (1, "#1E0C05")], 276, 0, 748, 0, user=True),
          lin("woodTop", [(0, "#B07446"), (1, "#5E3116")]),
          noise("grainH", "0.004 0.2", 8, "#1a0802", 2.6, -1.25),
          noise("grainV", "0.2 0.006", 12, "#1a0802", 2.6, -1.3),
          lin("brass", [(0, "#5E3F06"), (.3, "#D6A43C"), (.5, "#FFF0B5"), (.72, "#C99630"), (1, "#5E3F06")]),
          lin("brassV", [(0, "#FFF3C2"), (.4, "#E2B04A"), (1, "#7A520C")]),
          lin("sand", [(0, "#FBE3A2"), (.45, "#E9B85A"), (1, "#B67D25")]),
          rad("sandTop", [(0, "#C48B32"), (.6, "#F2CC7A"), (1, "#FCE7AE")]),
          noise("sandGrain", "0.75", 3, "#7a4a0c", 3.2, -1.7),
          noise("sandGrainL", "0.8", 9, "#fff6da", 3.2, -1.8),
          lin("glassFill", [(0, "#fff", .22), (.12, "#fff", .06), (.5, "#fff", .02), (.88, "#fff", .06), (1, "#fff", .2)], 330, 0, 694, 0, user=True),
          lin("hiStrip", [(0, "#fff", 0), (.3, "#fff", .7), (.7, "#fff", .5), (1, "#fff", 0)], 0, 250, 0, 500, user=True),
          lin("hiStrip2", [(0, "#fff", 0), (.3, "#fff", .55), (.7, "#fff", .4), (1, "#fff", 0)], 0, 530, 0, 780, user=True),
          lin("arc", [(0, "#FFE59A", .9), (1, "#FFC94D", .5)]),
          rad("knob", [(0, "#FFFBE6"), (.4, "#F0C65A"), (1, "#7A520C")], cx=.36, cy=.3, r=.78),
          clip("glassClip", path(glass)),
          clip("topBulb", rect(300, 200, 424, 312)),
          clip("botBulb", rect(300, 512, 424, 300))]

    B += [rect(0, 0, 1024, 1024, fill="url(#bg)")]
    # clock dial in the background, with the edit window (10:00-11:00) lit up
    dial = []
    for i in range(60):
        a = -90 + 6 * i
        major = i % 5 == 0
        dial.append(line(*polar(512, 500, 338 if major else 352, a), *polar(512, 500, 372, a),
                         stroke="#fff", stroke_opacity=.17 if major else .09, stroke_width=7 if major else 3, stroke_linecap="round"))
    a0, a1 = polar(512, 500, 392, -90 + 300), polar(512, 500, 392, -90 + 330)
    B += [circle(512, 500, 392, fill="none", stroke="#fff", stroke_opacity=.07, stroke_width=2),
          g(dial),
          path(f"M{n(a0[0])},{n(a0[1])} A392,392 0 0 1 {n(a1[0])},{n(a1[1])}", fill="none", stroke="#FFD66E", stroke_opacity=.55, stroke_width=12, stroke_linecap="round", filter="url(#b4)"),
          path(f"M{n(a0[0])},{n(a0[1])} A392,392 0 0 1 {n(a1[0])},{n(a1[1])}", fill="none", stroke="url(#arc)", stroke_width=7, stroke_linecap="round")]

    # floor shadow
    B.append(ellipse(512, 870, 300, 34, fill="#000", fill_opacity=.6, filter="url(#b10)"))

    # bottom plate
    def plate(yc, th, rx=240, ry=30):
        side = f"M{512 - rx},{yc} L{512 - rx},{yc + th} A{rx},{ry} 0 0 0 {512 + rx},{yc + th} L{512 + rx},{yc} A{rx},{ry} 0 0 1 {512 - rx},{yc} Z"
        parts = [path(side, fill="url(#wood)"), path(side, fill="#000", filter="url(#grainH)", opacity=.6),
                 path(f"M{512 - rx},{yc + th * .45} A{rx},{ry} 0 0 0 {512 + rx},{yc + th * .45}", fill="none", stroke="url(#brass)", stroke_width=5),
                 ellipse(512, yc, rx, ry, fill="url(#woodTop)")]
        rings = []
        for i in range(9):
            k = 1 - i / 10
            rings.append(ellipse(512 + rnd.uniform(-4, 4), yc, rx * k, ry * k, fill="none", stroke="#2a1205", stroke_opacity=rnd.uniform(.12, .24), stroke_width=1.4))
        parts += [g(rings), ellipse(512, yc, rx, ry, fill="none", stroke="#E8A877", stroke_opacity=.35, stroke_width=2)]
        return parts
    B += plate(bot_y, 46)

    # spindles
    def spindle(cx, y0, y1, scale=1.0):
        def rr(y):
            t = (y - y0) / (y1 - y0)
            r = 11 + 4 * math.sin(math.pi * t)
            for c, a, w in ((.04, 9, .018), (.96, 9, .018), (.5, 8, .03), (.11, 4, .012), (.89, 4, .012)):
                r += a * math.exp(-((t - c) / w) ** 2)
            return r * scale
        gid = f"sp{int(cx)}"
        D.append(lin(gid, [(0, "#1E0C05"), (.25, "#6A3A1E"), (.42, "#B97A4B"), (.58, "#8C5230"), (1, "#1E0C05")], cx - 22 * scale, 0, cx + 22 * scale, 0, user=True))
        d = profile_path(cx, y0, y1, rr)
        return [path(d, fill=f"url(#{gid})"), path(d, fill="#000", filter="url(#grainV)", opacity=.5),
                ellipse(cx, y1, 22 * scale, 6 * scale, fill="url(#brassV)"), ellipse(cx, y0, 22 * scale, 6 * scale, fill="url(#brassV)")]

    # glass, sand
    B.append(path(glass, fill="url(#glassFill)"))
    sand_top = [path("M300,380 Q512,430 724,380 L724,512 L300,512 Z", fill="url(#sand)"),
                path("M300,380 Q512,430 724,380 L724,512 L300,512 Z", fill="#000", filter="url(#sandGrain)", opacity=.5),
                ellipse(512, 384, 178, 20, fill="url(#sandTop)"),
                ellipse(512, 384, 178, 20, fill="#000", filter="url(#sandGrainL)", opacity=.6),
                ellipse(512, 398, 34, 8, fill="#9c6a22", fill_opacity=.6, filter="url(#b2)")]
    B.append(g(g(sand_top, clip_path="url(#topBulb)"), clip_path="url(#glassClip)"))
    mound = "M330,792 C380,770 440,712 512,700 C584,712 644,770 694,792 Z"
    sand_bot = [path(mound, fill="url(#sand)"), path(mound, fill="#000", filter="url(#sandGrain)", opacity=.5),
                path("M440,722 C470,708 496,702 512,700", fill="none", stroke="#fff3cc", stroke_opacity=.6, stroke_width=3, filter="url(#b1)")]
    B.append(g(g(sand_bot, clip_path="url(#botBulb)"), clip_path="url(#glassClip)"))
    B += [rect(509.5, 500, 5, 204, fill="url(#sand)"),
          rect(511, 500, 1.6, 204, fill="#fff3cc", fill_opacity=.7)]
    for _ in range(14):
        y = rnd.uniform(560, 700)
        B.append(circle(512 + rnd.uniform(-5, 5), y, rnd.uniform(1.2, 2.4), fill="#F5D287"))
    # glass highlights
    B += [path(glass, fill="none", stroke="#fff", stroke_opacity=.5, stroke_width=3),
          path(glass, fill="none", stroke="#fff", stroke_opacity=.1, stroke_width=16),
          path("M384,256 C352,286 346,354 378,404 C406,446 452,474 484,494", fill="none", stroke="url(#hiStrip)", stroke_width=12, stroke_linecap="round", filter="url(#b2)"),
          path("M484,530 C452,550 406,578 378,620 C346,670 352,738 384,768", fill="none", stroke="url(#hiStrip2)", stroke_width=10, stroke_linecap="round", filter="url(#b2)"),
          path("M650,300 C664,330 662,370 646,396", fill="none", stroke="#fff", stroke_opacity=.45, stroke_width=5, stroke_linecap="round"),
          path("M650,640 C664,670 664,720 650,748", fill="none", stroke="#fff", stroke_opacity=.35, stroke_width=4, stroke_linecap="round"),
          ellipse(512, 512, 18, 4, fill="#fff", fill_opacity=.35),
          twinkle(394, 300, 18, .9)]

    # front spindles and top plate
    B += spindle(286, 218, 806) + spindle(738, 218, 806)
    B += plate(top_y, 40)
    # globe medallion on the bottom plate front
    my = bot_y + 30 + 23
    B += [circle(512, my + 2, 18, fill="#000", fill_opacity=.4, filter="url(#b2)"),
          circle(512, my, 17, fill="url(#knob)"),
          g([circle(512, my, 10), ellipse(512, my, 4.5, 10), line(502, my, 522, my)], fill="none", stroke="#6b4708", stroke_width=1.8),
          circle(512, 168, 13, fill="url(#knob)")]
    return svg("WebBlocker — Reloj de Arena", D, B)


# ----------------------------------------------------------------------------- 8. Barrera

def icon8():
    D, B = [], []
    rnd = random.Random(8)
    hz = 648
    S, SR = (512, 590), 214
    D += [lin("sky", [(0, "#16205F"), (.32, "#4D2A8A"), (.56, "#C9497F"), (.72, "#FF8A5C"), (.8, "#FFB070")], 0, 100, 0, hz + 40, user=True),
          rad("halo", [(0, "#FFD08A", .9), (.45, "#FF9A62", .35), (1, "#FF7A59", 0)], cx=S[0], cy=S[1], r=440, user=True),
          rad("sun", [(0, "#FFFBE0"), (.45, "#FFE08A"), (.8, "#FFAE52"), (1, "#FF7F45")], cx=.5, cy=.42, r=.6),
          lin("ground", [(0, "#2C1A4E"), (1, "#0E0820")], 0, hz, 0, 1024, user=True),
          lin("road", [(0, "#4A3E66"), (1, "#1D1830")], 0, hz, 0, 1024, user=True),
          lin("roadGlow", [(0, "#FFB070", .55), (1, "#FFB070", 0)], 0, hz, 0, 900, user=True),
          blur("b30", 30), blur("b16", 16), blur("b8", 8), blur("b4", 4), blur("b2", 2), blur("b1", 1),
          f'<pattern id="stripes" width="96" height="96" patternUnits="userSpaceOnUse" patternTransform="rotate(-40)">'
          f'{rect(0, 0, 48, 96, fill="#E8202A")}{rect(48, 0, 48, 96, fill="#FFFFFF")}</pattern>',
          lin("armShade", [(0, "#fff", .55), (.18, "#fff", .1), (.55, "#000", 0), (1, "#000", .42)]),
          lin("housing", [(0, "#FFE071"), (.5, "#F6BE2C"), (1, "#C98A12")]),
          lin("housingSide", [(0, "#B97C0E"), (1, "#7E520A")]),
          f'<pattern id="hazard" width="40" height="40" patternUnits="userSpaceOnUse" patternTransform="rotate(45)">'
          f'{rect(0, 0, 20, 40, fill="#1a1a1f")}{rect(20, 0, 20, 40, fill="#FFCC33")}</pattern>',
          lin("metal", [(0, "#F4F6F8"), (.5, "#9AA1AB"), (1, "#454B53")]),
          rad("hub", [(0, "#FFFFFF"), (.35, "#D7DBE1"), (.8, "#7B828C"), (1, "#3E434A")], cx=.38, cy=.32, r=.75),
          rad("beacon", [(0, "#FFE1DA"), (.3, "#FF5B4A"), (1, "#A3101A")], cx=.42, cy=.35, r=.7),
          rad("beaconGlow", [(0, "#FF4D3D", .85), (1, "#FF4D3D", 0)]),
          clip("sunClip", rect(0, 0, 1024, hz)),
          clip("sunDisc", circle(*S, SR))]

    B += [rect(0, 0, 1024, 1024, fill="url(#sky)")]
    for (x, y, s, o) in [(196, 214, 3, .8), (300, 160, 2, .6), (760, 190, 2.6, .75), (860, 270, 2, .55), (650, 140, 1.6, .5), (420, 236, 1.6, .45), (140, 330, 1.8, .4), (900, 160, 1.8, .6)]:
        B.append(circle(x, y, s, fill="#fff", fill_opacity=o))
    B.append(twinkle(780, 236, 14, .7))
    B += [rect(0, 0, 1024, 1024, fill="url(#halo)")]
    sun = [circle(*S, SR, fill="url(#sun)"),
           g(globe_grid(*S, SR, stroke="#E2612F", width=6, opacity=.5, lons=(0, 34, 62)), clip_path="url(#sunDisc)")]
    B.append(g(sun, clip_path="url(#sunClip)"))

    # mountains
    def ridge(base, pts, color, op=1):
        d = f"M0,{base} " + " ".join(f"L{n(x)},{n(y)}" for x, y in pts) + f" L1024,{base} Z"
        return path(d, fill=color, fill_opacity=op)
    far = [(0, 600), (70, 586), (130, 604), (190, 570), (250, 598), (330, 616), (400, 630), (450, 640), (580, 642), (630, 628), (700, 598), (760, 574), (820, 594), (880, 566), (950, 590), (1024, 580)]
    near = [(0, 628), (90, 612), (170, 632), (240, 622), (330, 640), (420, 648), (610, 648), (690, 638), (780, 620), (860, 634), (940, 610), (1024, 624)]
    B += [ridge(hz + 2, far, "#7B3F86", .85), ridge(hz + 2, near, "#4A2466")]

    # ground and road
    B += [rect(0, hz, 1024, 400, fill="url(#ground)")]
    road = f"M500,{hz} L524,{hz} L812,1024 L212,1024 Z"
    B += [path(road, fill="url(#road)"), path(road, fill="url(#roadGlow)"),
          path(f"M500,{hz} L212,1024", stroke="#FFE0C0", stroke_opacity=.7, stroke_width=3),
          path(f"M524,{hz} L812,1024", stroke="#FFE0C0", stroke_opacity=.7, stroke_width=3)]
    dashes = []
    for i in range(9):
        t0, t1 = (i + .1) / 9, (i + .55) / 9
        y0, y1 = hz + (1024 - hz) * t0 ** 1.8, hz + (1024 - hz) * t1 ** 1.8
        w0, w1 = 1 + 13 * t0 ** 1.8, 1 + 13 * t1 ** 1.8
        dashes.append(poly([(512 - w0 / 2, y0), (512 + w0 / 2, y0), (512 + w1 / 2, y1), (512 - w1 / 2, y1)]))
    B.append(g(dashes, fill="#FFD36B", fill_opacity=.9))
    posts = []
    for i in range(1, 7):
        t = (i / 6) ** 1.8
        y = hz + (1024 - hz) * t
        h = 6 + 46 * t
        w = 1.5 + 9 * t
        for side in (-1, 1):
            x = 512 + side * (14 + 322 * t)
            posts.append(rect(x - w / 2, y - h, w, h, fill="#E9E3F2", fill_opacity=.85))
            posts.append(rect(x - w / 2, y - h, w, max(1.5, h * .22), fill="#FF9A3C"))
    B.append(g(posts))

    # arm shadow on the road
    B.append(poly([(250, 836), (880, 818), (884, 842), (250, 868)], fill="#05020c", fill_opacity=.55, filter="url(#b8)"))

    # rest post at the far end
    B += [rect(836, 640, 20, 182, fill="url(#metal)"),
          rect(836, 700, 20, 30, fill="#E8202A"), rect(836, 760, 20, 30, fill="#E8202A"),
          rect(818, 816, 56, 12, rx=3, fill="#2b2338"),
          path("M826,612 L834,650 L858,650 L866,612", fill="none", stroke="#C8CDD4", stroke_width=8, stroke_linejoin="round")]

    # housing
    hx, hy, hw, hh = 132, 572, 122, 260
    B += [ellipse(hx + hw / 2 + 20, hy + hh + 4, 110, 16, fill="#000", fill_opacity=.6, filter="url(#b4)"),
          poly([(hx + hw, hy), (hx + hw + 26, hy - 14), (hx + hw + 26, hy + hh - 14), (hx + hw, hy + hh)], fill="url(#housingSide)"),
          poly([(hx, hy), (hx + 26, hy - 14), (hx + hw + 26, hy - 14), (hx + hw, hy)], fill="#FFE98F"),
          rect(hx, hy, hw, hh, fill="url(#housing)"),
          rect(hx, hy + hh - 46, hw, 46, fill="url(#hazard)"),
          rect(hx, hy + hh - 46, hw, 2, fill="#000", fill_opacity=.4),
          rect(hx + 18, hy + 92, hw - 36, 118, rx=6, fill="none", stroke="#9a6a0c", stroke_opacity=.7, stroke_width=2.5),
          rect(hx + 20, hy + 95, hw - 40, 114, rx=5, fill="none", stroke="#FFF1B5", stroke_opacity=.5, stroke_width=1.2)]
    for i in range(5):
        B.append(rect(hx + 34, hy + 118 + i * 16, hw - 68, 5, rx=2.5, fill="#7a5208", fill_opacity=.6))
    for (x, y) in [(hx + 26, hy + 100), (hx + hw - 26, hy + 100), (hx + 26, hy + 202), (hx + hw - 26, hy + 202)]:
        B.append(circle(x, y, 3.2, fill="#7a5208"))
    B += [rect(hx, hy, hw, hh, fill="none", stroke="#6b4606", stroke_opacity=.5, stroke_width=1.5)]
    # beacon light
    bx, by = hx + hw / 2 + 12, hy - 8
    B += [circle(bx, by - 26, 92, fill="url(#beaconGlow)", filter="url(#b16)"),
          rect(bx - 30, by - 12, 60, 14, rx=3, fill="#2b2f36"),
          path(f"M{bx - 24},{by - 12} L{bx - 24},{by - 36} A24,24 0 0 1 {bx + 24},{by - 36} L{bx + 24},{by - 12} Z", fill="url(#beacon)"),
          path(f"M{bx - 14},{by - 18} L{bx - 14},{by - 36} A14,14 0 0 1 {bx - 2},{by - 50}", fill="none", stroke="#fff", stroke_opacity=.75, stroke_width=4, stroke_linecap="round"),
          rect(bx - 24, by - 24, 48, 3, fill="#7a0a10", fill_opacity=.5)]

    # barrier arm
    ay, ah = 584, 52
    arm = f"M220,{ay} L866,{ay} A{ah / 2},{ah / 2} 0 0 1 866,{ay + ah} L220,{ay + ah} Z"
    B += [path(arm, fill="#000", fill_opacity=.45, filter="url(#b8)", transform="translate(0 12)"),
          path(arm, fill="url(#stripes)"),
          path(arm, fill="url(#armShade)"),
          path(arm, fill="none", stroke="#5a0b10", stroke_opacity=.55, stroke_width=2),
          path(f"M224,{ay + 7} L868,{ay + 7}", stroke="#fff", stroke_opacity=.55, stroke_width=3, stroke_linecap="round", filter="url(#b1)"),
          circle(870, ay + ah / 2, 12, fill="#FF3B30"), circle(866, ay + ah / 2 - 4, 4, fill="#fff", fill_opacity=.8)]
    # hub
    B += [circle(hx + hw - 2, ay + ah / 2 + 4, 46, fill="#000", fill_opacity=.4, filter="url(#b4)"),
          circle(hx + hw - 4, ay + ah / 2, 44, fill="url(#hub)"),
          circle(hx + hw - 4, ay + ah / 2, 44, fill="none", stroke="#2f343b", stroke_opacity=.6, stroke_width=2),
          circle(hx + hw - 4, ay + ah / 2, 30, fill="none", stroke="#fff", stroke_opacity=.45, stroke_width=2),
          circle(hx + hw - 4, ay + ah / 2, 13, fill="url(#metal)")]
    for k in range(6):
        x, y = polar(hx + hw - 4, ay + ah / 2, 22, 60 * k + 15)
        B.append(circle(x, y, 3.6, fill="#3e434a"))
    return svg("WebBlocker — Barrera", D, B)


ICONS = [
    ("01-escudo-esmaltado", icon1),
    ("02-boveda", icon2),
    ("03-campana-de-cristal", icon3),
    ("04-alto", icon4),
    ("05-cortafuegos", icon5),
    ("06-candado-mundo", icon6),
    ("07-reloj-de-arena", icon7),
    ("08-barrera", icon8),
]

if __name__ == "__main__":
    only = sys.argv[2:] if len(sys.argv) > 2 else None
    for name, fn in ICONS:
        if only and not any(name.startswith(o) for o in only):
            continue
        data = fn()
        with open(os.path.join(OUT, name + ".svg"), "w") as fh:
            fh.write(data)
        print(f"{name}.svg  {len(data) / 1024:.0f} KB")
