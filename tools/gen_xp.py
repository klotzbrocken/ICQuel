#!/usr/bin/env python3
"""Draw ICQuel's XP icons and display pictures. Run python3 tools/gen_xp.py.
All curves and paint are generated here. No downloads or platform fonts.
"""
from pathlib import Path
import math
import numpy as np
from PIL import Image, ImageColor, ImageDraw, ImageFilter

OUT = Path(__file__).resolve().parents[1] / 'assets-own' / 'img'
S = 20  # supersample a 32-point coordinate grid
SIZE = (32 * S,) * 2
Y, X = np.indices(SIZE, dtype=np.float32) / S
WHITE = '#ffffff'
INK = '#203b64'


def ramp(t, palette):
    colors = np.array([ImageColor.getrgb(c) for c in palette.split()])
    return np.stack([np.interp(t, np.linspace(0, 1, len(channel)), channel)
                     for channel in colors.T], axis=-1)


def radial(x, y, rx, ry, palette):
    return ramp(np.hypot((X - x) / rx, (Y - y) / ry), palette)


def rgb(data):
    return Image.fromarray(np.uint8(np.clip(data, 0, 255)))


def path(start, *segments):
    """Straight (x,y) or cubic (x1,y1,x2,y2,x,y) segments."""
    pts = [start]
    for seg in segments:
        if len(seg) == 2:
            pts.append(seg)
            continue
        a, b = pts[-1]
        c, d, e, f, x, y = seg
        for t in np.linspace(0, 1, 25)[1:]:
            u = 1 - t
            pts.append((a*u**3 + 3*c*u*u*t + 3*e*u*t*t + x*t**3,
                        b*u**3 + 3*d*u*u*t + 3*f*u*t*t + y*t**3))
    return pts


def pixels(pts):
    return [(round(x*S), round(y*S)) for x, y in pts]


class Canvas:
    def __init__(self, background=None):
        self.im = Image.new('RGBA', SIZE)
        if background is not None:
            self.im.paste(rgb(background))
        self.draw = ImageDraw.Draw(self.im)

    def line(self, pts, color, w=1):
        p = pixels(pts)
        self.draw.line(p, color, width=round(w*S), joint='curve')
        for x, y in (p[0], p[-1]):
            r = w*S/2
            self.draw.ellipse((x-r, y-r, x+r, y+r), color)

    def poly(self, pts, color, outline=None, w=1):
        p = pixels(pts)
        if isinstance(color, str):
            self.draw.polygon(p, color)
        else:
            mask = Image.new('L', SIZE)
            ImageDraw.Draw(mask).polygon(p, 255)
            self.im.paste(rgb(color), mask=mask)
        if outline:
            self.line(pts + [pts[0]], outline, w)

    def oval(self, x, y, rx, ry, *args):
        self.poly([(x+rx*math.cos(a), y+ry*math.sin(a))
                   for a in np.linspace(0, math.tau, 120)], *args)

    def save(self, name, size=96, shadow=True):
        im = self.im
        if shadow:
            mask = im.getchannel('A').filter(ImageFilter.GaussianBlur(0.65*S))
            shade = Image.new('RGBA', SIZE, '#10234a')
            shade.putalpha(mask.point(lambda a: a*0.35))
            im = Image.new('RGBA', SIZE)
            im.alpha_composite(shade, (int(0.45*S), int(0.75*S)))
            im.alpha_composite(self.im)
        im.resize((size, size), Image.Resampling.LANCZOS).save(OUT / ('xp_' + name + '.png'))


# Bright speculars, diffuse light, core shadow, cool reflected edge.
GREEN = '#fbffea #afffc1 #6bed94 #0dc668 #009261 #57e491', '#095e43'
BLUE = '#ffffff #c7efff #8ed4ff #5eacf8 #2871cf #549cf7', '#123e8b'
OFFLINE = '#fff8d9 #ffd1a3 #efa769 #c96a36 #9e3b1a #da996b', '#8d3e1b'


def buddy(c, x, y, k, paint):
    palette, edge = paint
    # Tapered shoulders, curved hem and a soft shadow from the head.
    def place(pts):
        return [(x+px*k, y+py*k) for px, py in pts]
    u, v = (X-x)/k, (Y-y)/k
    torso = path((-4, 12), (-9, 14, -11.2, 20.7, -11.4, 24.9),
                 (-11.6, 30.3, 10.1, 30.4, 10.2, 25.6),
                 (10.4, 20.8, 8.3, 14.7, 3.2, 12))
    paint = radial(x-5.8*k, y+18.7*k, 17.4*k, 13.9*k, palette)
    shadow = np.exp(-((u-2)/6)**2 - ((v-13.6)/3.7)**2)
    c.poly(place(torso), paint * (1 - 0.39*shadow[..., None]), edge, 1.15*k)
    c.line(place(path((-9.4, 23), (-9.1, 20, -7, 16, -5.8, 15.4))), WHITE, .72*k)
    c.line(place(path((-8.8, 26.1), (-5.6, 28, 4, 28, 7.6, 26.8))), palette.split()[2], .56*k)
    c.oval(x, y+7.3*k, 7.35*k, 7.2*k,
           radial(x-3*k, y+3.8*k, 11*k, 11*k, palette), edge, 1.2*k)
    c.poly(place(path((-5.7, 6), (-5.4, 3, -1.6, 1, 1.6, 1.8),
                      (-1.9, 2.2, -3.4, 6.1, -5.7, 6))), WHITE)


def plus(c, x=23, y=22):
    a, d = 2.45, 7.5
    pts = [(x+u, y+v) for u, v in [(-a,-d), (a,-d), (a,-a), (d,-a), (d,a), (a,a),
                                  (a,d), (-a,d), (-a,a), (-d,a), (-d,-a), (-a,-a)]]
    c.poly(pts, ramp((Y-y+7)/14, '#fffac7 #ffdc59 #ff9a19 #f47000'), '#a74f03', 1.15)
    c.line([(x-1.4,y-6.3),(x+1.4,y-6.3)], WHITE)
    c.line([(x-6.3,y-1.3),(x+1.3,y-1.3)], WHITE, .7)


def people():
    for name in ['online', 'offline', 'away', 'busy', 'add']:
        c = Canvas()
        buddy(c, 12.5 if name == 'add' else 16, 1.4, 1, OFFLINE if name == 'offline' else GREEN)
        if name == 'busy':
            c.oval(22.7, 22.5, 7.8, 7.8, radial(20, 17, 13, 13, '#ffb58b #ff2715 #c10a01'), '#7d0000', 1.2)
            c.line([(18,22.5),(27.4,22.5)], WHITE, 3)
        if name == 'away':
            c.oval(22.7, 22.5, 7.8, 7.8, radial(20, 17, 13, 13, '#ffffff #fff576 #ffac11'), '#7b4915', 1.25)
            c.line([(22.7,17.2),(22.7,22.5),(26.2,24.5)], '#4b2707', 1.85)
        if name == 'add':
            plus(c)
        c.save(name)
    c = Canvas()
    buddy(c, 22.1, 1.6, .79, GREEN)
    buddy(c, 12.3, 4.1, .9, BLUE)
    c.save('messenger')
    plus(c)
    c.save('invite')
    c = Canvas(radial(10, 7, 34, 34, '#ffffff #edf6ff #b9d6f7'))
    c.oval(16.3, 28, 10.2, 1.65, radial(16, 28, 10, 1.65, '#6293c6 #bad6f5'))
    buddy(c, 15.8, 3.1, .88, ('#ffffff #b5fff0 #70ded3 #29b6bc #087d9a #45dfcf', '#125484'))
    c.im.alpha_composite(butterfly().resize((11*S,11*S), Image.Resampling.LANCZOS), (20*S,14*S))
    c.save('avatar', 256, False)


def emoticons():
    for name in ['smile', 'wink', 'nudge']:
        c = Canvas()
        r = 11 if name == 'nudge' else 14
        face = '#4f2905'
        c.oval(16, 16, r, r, radial(12, 8.5, r+9, r+9,
               '#fffdd5 #ffff58 #ffe010 #ffc004 #f88800 #ffbf23'), '#934706', 1.2)
        c.line(path((9,9), (11,6,14,6,16,6)), '#fffede', .95)
        if name == 'nudge':
            for sign in (-1, 1):
                c.line(path((16+sign*11.4, 8), (16+sign*15, 13,16+sign*15,19,16+sign*11.4,24)), '#814012', 1.65)
                c.oval(16+sign*3.7, 13, 2.75, 3.3, WHITE, face, 1)
                c.oval(16+sign*3.25, 13.7, 1.16, 1.75, face)
            c.oval(16,20.5,3.8,3.2,face)
            c.oval(16,21.8,2.4,1.1,'#ff8366')
        else:
            c.oval(11.9, 12.2, 1.52, 3.18, '#2f1e0a')
            if name == 'wink':
                c.line(path((17.3, 13.3),(18,10,21,10,23,12.5)), face, 1.9)
                c.line(path((7.3, 18.2),(10,26,20,27,24.8,17)), face, 2.12)
            else:
                c.oval(20.1, 12.2, 1.52, 3.18, '#2f1e0a')
                c.poly(path((6,16.3),(10,20,22,20,26,16.3),(22,29,10,29,6,16.3)), WHITE, face, 1.6)
            for x in (6.6,25.4):
                c.line([(x-1.4,17.4),(x+1.4,16.2)], face, 1.2)
        c.save(name)


def envelope():
    c = Canvas()
    c.poly([(2,7),(29.7,7),(29.7,25),(2,25)],
           ramp((X+Y)/50, '#fffaca #ffd146 #ffb31a'), '#87531b', 1.3)
    c.poly([(2.3,24.6),(15,12),(29.5,24.6)],
           ramp((Y-16)/8, '#d1d9e3 #fffeef #fff4d2'), '#9a6522')
    c.poly(path((2,7), (29.7,7), (17.5,18.3), (16,19.5,15,19.5,14,18.3)),
           ramp((Y-7)/12, '#ffffff #fffdf5 #e6ecf5'), '#815f2a', 1.15)
    c.line([(3,8.5),(14.6,19),(17,19),(28.7,8.5)], '#d49118', .9)
    c.save('mail')


def folder():
    c = Canvas()
    c.poly(path((2,25), (2,7), (2,5,3,5,4,5), (10,5), (12,8), (25,8),
                (26,8,26,9,26,10), (26,25)),
           ramp((Y-4)/18, '#fff7b2 #ffc54a #ee9210'), '#965921', 1.15)
    c.poly([(4,22),(5,10),(24,10),(23,22)],WHITE,'#b3a68a')
    c.poly([(2,25.5),(6,12.3),(30,12.3),(25.5,25.5)],
           ramp((Y-12)/14, '#fff9b6 #ffe064 #ffb419'), '#af6805', 1.1)
    c.line([(3.6,24),(7,13.4),(28.6,13.4)], '#fffacd', 1.05)
    c.poly(path((12,29), (12.6,23,15,19,21,19), (21,15), (30.4,21.6), (21,29), (21,25),
                (18,25,15.2,26,12,29)), ramp((Y-15)/14,'#deff9b #56de15 #008522'), '#12662c', 1.15)
    c.line(path((14.7,23.5), (16.1,21.3,18.1,20.4,22,20.4), (22,17.4)), '#e3ffc4', .75)
    c.save('file')


def camera():
    c = Canvas()
    metal = '#ffffff #dde4ee #a4afbf #677788 #c0cede'
    c.oval(15.6, 25.7, 11.1, 4, radial(10,24,16,5,metal),INK,1.1)
    c.poly([(12,20),(20,20),(20.8,26),(11.3,26)],ramp((X-11)/9,metal),INK)
    c.oval(16.4,13.3,12,11.8,radial(12.3,7,18.8,17,metal),INK,1.12)
    c.line(path((18,2.5), (28,8,27,21,16.7,24.4)), '#5f728e', .92)
    c.line(path((19,2.7), (29,8,28,21,17.7,24.2)), '#e3ebf5', .72)
    c.oval(12,14,9.3,8.7,radial(8,10,13,13,'#b9d7ff #536b8e #273e5c #586172'), '#243758')
    c.oval(11.2,14.4,7.3,7.1,radial(8,11,11,11,metal),INK)
    c.oval(11.2,14.4,5.5,5.4,radial(13,17,7,8,'#39bbfb #0c65bc #162675 #0d1638'), '#081232', 1.1)
    c.oval(9.6,12.3,1.55,1.15, WHITE)
    c.oval(12.6,14.5,.67,.67,'#abefff')
    c.oval(25.9,12.4,1.45,1.45,'#9bff24','#275629',.8)
    c.save('video')


def phone():
    c = Canvas()
    c.poly(path((4,4.7), (5,3,9,1,11,2.9), (14,9.8), (14.2,11,12.8,12.7,10.6,13.1),
                (12.4,17.3,14.9,19.8,19.2,21.3), (21.3,17.3,22,17.6,23,17.8),
                (29.1,21.1), (31,23,28.6,28,26.8,29),
                (18.7,33.3,0,15,4,4.7)),
           ramp((Y-X+3)/14,'#5876b4 #ceefff #819fdb #395eaa #102a64 #425ba7'), '#102253',1.25)
    c.line(path((5.5,6.6), (6.3,5,8,4.3,9.5,4.6)), WHITE, 1.1)
    c.line(path((5.2,9.3), (5.5,14.2,14.3,23.9,20.4,25.8)), '#c5f0ff', .8)
    c.line([(7.2,5.4),(10.6,13.1)], '#214580', 1)
    c.line([(19.2,21.3),(27.7,25.4)], '#214580', 1)
    c.line([(21.8,20.6),(27.6,23.3)], WHITE, 1.25)
    for r in (5,9.5):
        pts = path((18.8,13.6-r), (18.8+.55*r,13.6-r,18.8+r,13.6-.55*r,18.8+r,13.6))
        c.line(pts, '#b45307', 2.9)
        c.line(pts, '#ffd743', 1.6)
    c.save('voice')


def photograph():
    c = Canvas()
    c.poly([(1.5,8.2),(22,2.5),(27.7,22),(7,28)],WHITE, '#4d6177')
    c.poly([(3.5,9.4),(21,4.4),(25,21),(9,25)], ramp(Y/20,'#88efff #135dc6 #22b748'))
    c.poly([(7,5.9),(30.6,9.2),(27.8,29.3),(4.1,26)],WHITE, '#40587a',1.2)
    c.poly([(8.4,7.7),(28.7,10.6),(26.6,26),(6.3,23)],
           ramp((Y-8)/16,'#2583eb #aae6ff #ffffca'), '#4772ad',.7)
    c.oval(23.1,14.3,2.8,2.8,'#ffeb40', '#fcc12c', .55)
    c.poly(path((6.3,23),(7.2,15),(12,13,21,18,27.1,22.4),(26.6,26)),
           ramp((Y-14)/9,'#a8e446 #318521'))
    c.poly(path((6.3,23),(6.4,21.5),(14,22,21,17,27.7,17.7),(26.6,26)),
           ramp((Y-17)/9,'#b9fe33 #68cb16 #147a27'))
    c.save('photo')


def lens():
    c = Canvas()
    c.line([(17,17),(25,25)], '#182c4d', 4.6)
    c.line([(17,17),(25,25)], '#a1b5d1', 2.6)
    c.line([(21,21),(27.3,27.3)], '#16224c', 6.8)
    c.line([(21,21),(27.3,27.3)], '#28488c', 5)
    c.line([(21,20),(28,27)], '#799fe0', 1.9)
    c.oval(12.6,12.5,10.8,10.8,ramp((X+Y)/39, '#40577d #fcffff #6b7c97 #d6e0e5 #576077'), INK, 1.2)
    c.oval(12.6,12.5,8.15,8.15,radial(16,18,14,14,'#ecffff #b8eaff #71b7ef #3b7cc8'), '#385885', 1)
    c.line(path((6.9,12.5),(6.9,9,9,6.9,12.8,6.9)), WHITE, 1.95)
    c.save('search')


def gamepad():
    c = Canvas()
    c.line(path((14,9),(14,1,21,7,21,1)),INK,1.8)
    c.poly(path((2.1,25.7), (1.3,20,3.1,7,9,7), (23,7), (29,7,31,20,30,25.7),
                (29,31.8,23,26,20.1,21), (11.4,21), (8,26,3.2,32,2.1,25.7)),
           radial(12,6,20,23,'#ffffff #e6edff #b0bee1 #64789a #334872'), INK, 1.3)
    c.line(path((3.7,21.8),(4.3,12,6.5,8.5,9.4,8.5),(22.5,8.5)), WHITE, .85)
    c.line([(6,15),(13,15)], '#172e4a', 3.5)
    c.line([(9.5,11.5),(9.5,18.5)], '#172e4a', 3.5)
    for x, y, col in [(20,16,'#41c438'), (24,12.6,'#ff3e1a')]:
        c.oval(x,y,2.23,2.23,col, INK, .9)
        c.oval(x-.4,y-.8,.84,.59,WHITE)
    c.save('games')


def typography():
    c = Canvas()
    # Serif capital with a cut-out counter.
    c.poly([(3,24),(3,22.4),(5,22),(14.4,2),(17,2),(26,22),(29,22.4),(29,24),
            (17,24),(17,22.4),(20.2,22),(17.9,16.5),(10.3,16.5),(8,22),(11,22.4),(11,24)],
           '#111327')
    c.draw.polygon(pixels([(11.2,14.6),(14.2,7.8),(17.1,14.6)]),(0,0,0,0))
    c.poly([(2,26),(30,26),(30,30),(2,30)],ramp((X-2)/28, '#ed3012 #ffab00 #fce700 #02bd22 #08a0ff #2a47c7 #830bac'))
    c.save('font',shadow=False)


def butterfly():
    c = Canvas()
    wings = [
        (path((13.9,16.8),(9,18,-1,14,2,9),(4.3,5,13,11.6,13.9,16.8)),
         '#5ae2ff #139deb #0b5ac6 #113d9f', '#1665ac'),
        (path((14.6,16.6),(13.9,10,21,1,26.3,1.4),(34.5,2.3,23.8,17.2,14.6,16.6)),
         '#ffeb74 #ffb220 #ff8400 #ed4204', '#e67305'),
        (path((13.7,17.5),(13.8,23,9.2,31.5,5.2,30.4),(-1.3,28.5,6.6,18.3,13.7,17.5)),
         '#d7ff64 #91d513 #35a500 #0f700b', '#338d04'),
        (path((14.6,17.4),(20.4,15.2,30.2,18.1,29.5,22.5),(28.9,27.3,18,24.4,14.6,17.4)),
         '#ff9191 #fa3560 #e10041 #a50032', '#c50037')
    ]
    for pts, palette, edge in wings:
        x, y = np.array(pts).T
        c.poly(pts, radial(x.min()+.37*np.ptp(x),
                           y.min()+.17*np.ptp(y),np.ptp(x),np.ptp(y),palette), edge, .5)
    c.save('butterfly',shadow=False)
    return c.im


def noise(rng, frequency, rows=None):
    """Smooth value noise, stretched for horizontal features such as clouds."""
    data = rng.standard_normal((rows or frequency, frequency)).astype(np.float32)
    return np.asarray(Image.fromarray(data).resize(SIZE, Image.Resampling.BICUBIC))


def flower():
    rng = np.random.default_rng(42)
    grass = 0.47 + noise(rng, 6)*.17 + noise(rng, 18)*.06 + noise(rng, 210)*.014
    image = ramp(grass, '#003526 #147129 #6dae1f #c2dc28')
    dx, dy = X - 14.6, Y - 16.9
    radius = np.hypot(dx, dy)
    for i in [*range(1, 25, 2), *range(0, 25, 2)]:
        # Project onto each petal's axis, then vary width, curl and ribbing.
        a = i * math.tau / 25 + rng.uniform(-.05, .05)
        u = dx*math.cos(a) + dy*math.sin(a)
        v = dy*math.cos(a) - dx*math.sin(a)
        t = np.clip((u-2) / rng.uniform(11,14), 0, 1)
        w = rng.uniform(1.6,2.1)*np.sqrt(np.maximum(0, 1 - (2*t-1)**2))*(.62 + .64*t)
        b = v - rng.uniform(-1.6,1.6)*t*t
        z = b / np.maximum(w, .001)
        mask = (np.abs(z)<1) & (t>0) & (t<1)
        shine = (.90 + t*.14 - .13*z**2 + .025*np.sin(21*z) + .03*np.cos(8*z)
                 - .27*np.exp(-((radius-4.9)/2.2)**2) + rng.uniform(-.075,.07))
        petal = ramp(shine[mask], '#545732 #aaa364 #d2d7ee #fffffd')
        image[mask] = petal
    c = Canvas(image)
    c.oval(14.6,16.9,4.7,4.7,radial(13.5,15,7,7,'#ffec30 #ffaf00 #a33900'))
    for i in reversed(range(630)):
        angle = i*math.pi*(3-math.sqrt(5))
        r = 4.65 * math.sqrt(i/630)
        x, y = 14.6+r*math.cos(angle), 16.9+r*math.sin(angle)
        d = rng.uniform(.14,.28)
        base = '#e28d00' if y+x < 31 else '#c05a00'
        c.oval(x,y,d,d,base)
        c.oval(x-.065,y-.09,d*.68,d*.68,rng.choice(['#fdb315','#ffd320','#ffea3b','#fff236']))
    c.save('flower', 256, False)


def landscape():
    rng = np.random.default_rng(17)
    depth = Y / 22
    image = ramp(depth, '#0061c4 #177ee4 #61b6fc #c3ecff')
    clouds = sum(noise(rng, 6*2**n, 9*2**n) * .54**n for n in range(6))
    cloud = np.clip((clouds - .55) * 1.8, 0, 1)[...,None]
    light = ramp(np.clip(.4 + .45*clouds + .25*noise(rng, 7),0,1),
                 '#6fa6d9 #c7e1fb #fffffc')
    image = image*(1-cloud) + light*cloud
    # A distant blue ridge between sky and the meadow.
    ridge = 19.3 + .8*np.sin(.18*X) + .25*noise(rng, 23, 1) + .08*noise(rng, 128, 1)
    image[Y > ridge] = ramp((Y-18)/5, '#397ca2 #488c88 #699458')[Y > ridge]
    crest = 18.5 - 2.8*np.cos((X-8)/9)
    field = Y - crest
    grain = noise(rng, 384)*.038 + noise(rng, 132, 47)*.025 + noise(rng, 28, 14)*.023
    lighting = (.92 - field*.044 - .21*np.sin(field*.39) - .18*np.cos((X+3)/6)
                - .25*(X/32)**2 + grain)
    grass = ramp(lighting, '#154e0f #267d09 #57a905 #a5d40a #e7f64d')
    image[field > 0] = grass[field > 0]
    Canvas(image).save('hill',256,False)


if __name__ == '__main__':
    OUT.mkdir(parents=True, exist_ok=True)
    people()
    emoticons()
    envelope()
    folder()
    camera()
    phone()
    photograph()
    lens()
    gamepad()
    typography()
    flower()
    landscape()
