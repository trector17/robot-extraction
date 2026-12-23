"""Discarded centrifugal fan, rim and roof metal. Shares the M-08 pipe skid atlas."""
import argparse
import math
from pathlib import Path
import random
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from service_kit import V, X, Y, Z, cos, sin, pi, rx, ry, rz, save


def blower(k):
    k.section = "Failed blower"
    # A crushed sheet-metal shroud leans back against the old rim.
    r = rz(-.24) @ rx(-.29) @ ry(.16)
    o = V((.32, .035, .475))
    ax = r @ -Y
    def pt(x, y, z):
        return o + r @ V((x, y, z))

    k.turn("cyan", o, ax, [(-.20, .375), (-.18, .4), (.175, .4), (.193, .393),
                           (.193, .364), (-.20, .357)], 40, True)
    k.turn("rust", o, ax, [(-.21, .354), (-.177, .383)], 40)
    k.turn("iron", o, ax, [(-.17, .142), (.07, .13), (.089, .098)], 28)
    k.turn("amber", o, ax, [(.085, .088), (.104, .086), (.118, .064)], 20)
    k.bolt(o + ax * .118, ax, .033)
    for offset in (-.21, .184):
        k.turn("steel" if offset > 0 else "rust", o, ax, [(offset, .36), (offset, .43),
               (offset+.022, .43), (offset+.022, .36)], 40, True)
    for i in range(16):
        a = i * pi / 8
        k.bolt(pt(.4*cos(a), -.206, .4*sin(a)), ax, .014, "iron" if i % 3 else "rust")
    # Several blades have lost their tips. Leave a real opening around the motor.
    for i in range(7):
        a = i * 2 * pi / 7
        span = [.346, .343, .173, .251, .348, .333, .34][i]
        blade = r @ ry(a) @ rx(.56)
        outline = [(.08, -.037), (span-.031, -.087), (span, -.066),
                   (span-.019, .056), (.16, .064), (.08, .028)]
        verts = [o + blade @ V((x, y, z)) for y in (-.041, -.031) for x, z in outline]
        faces = [tuple(range(6)), tuple(reversed(range(6,12)))]
        faces += [(n,(n+1)%6,6+(n+1)%6,6+n) for n in range(6)]
        k.mesh("rust" if i in (1, 2, 3) else "steel", verts, faces)
    if k.lod < 2:
        # Bowed guard remnants still bolted to the lip, with one cut spar.
        for i in range(3 if not k.lod else 1):
            radius = .207 + i * .059
            points = [pt(radius*cos(a), -.232-.027*sin(2*a), radius*sin(a))
                      for a in [pi*(.1 + j*.088) for j in range(16 + i)]]
            k.hose("iron", points, .0065, 5, 2)
        for i in (0, 1, 2, 3):
            a = (i+.5)*pi*.5
            k.hose("iron", [pt(t*cos(a), -.237 - (.036 if j == 2 else .0), t*sin(a))
                   for j,t in enumerate([.4, .37, .275, .23 if i == 3 else .104])], .012, 6, 2)
    k.section = "Shorted junction box"
    k.box("amber", pt(.362,.001,.14), (.17,.307,.255), .017, r)
    k.box("black", pt(.36,-.15,.146), (.15,.012,.178), .004, r)
    k.stamp("stripe", pt(.36,-.159,.093), .144,.032, ax, r @ Z)
    if k.lod != 2:
        for j in range(3):
            k.rod("brass", pt(.314+.043*j,-.155,.178), pt(.314+.043*j,-.176,.178), .012, 8)
        for j in (-1,1):
            k.hose("black" if j > 0 else "red",
                   [pt(.439,.09*j,.109), pt(.508,.09*j,.09), pt(.594,.048*j,.01),
                    V((1.03,.039*j,.114)),V((1.083,-.146,.038)),V((1.113,-.236+j*.021,.036))],.016)
    if not k.lod:
        for i in range(9):
            k.box("iron", pt(.451, -.077 + .019*i,.19),(.008,.009,.068),.002,r)


def wheel(k):
    k.section = "Split tyre and rim"
    r = rz(.21) @ rx(.28) @ ry(-.21)
    ax = r @ Z
    o = V((-.562, .195,.244))
    profile = [(-.14,.219),(-.145,.29),(-.118,.377),(-.098,.39),(.098,.39),
               (.125,.363),(.141,.291),(.142,.219)]
    if k.lod:
        profile = [(-.14,.22),(-.114,.39),(.114,.39),(.14,.22)]
    k.turn("rubber",o,ax,profile,36,True)
    if not k.lod:
        for j in range(31):
            for s in [-1,1]:
                theta = (j + .125*s)*2*pi/31
                q = r @ rz(theta)
                k.box("rubber", o+q@V((.388,0,.048*s)), (.028,.047,.105),.003,q @ rx(.45*s))
        for j in range(2):
            k.ring("rubber",o+ax*.139,ax,.284-.018*j,.006,38,5)
    k.turn("cream",o,ax,[(-.15,.223),(.15,.23),(.15,.198),(.09,.19),
                         (.054,.122),(.041,.067),(-.01,.067),(-.033,.181),(-.15,.18)],28,True)
    for j in range(6):
        q = r @ rz(j*pi/3)
        k.bolt(o+q@V((.11,0,.061)),ax,.018,"rust")
        if not k.lod:
            p = o + q @ V((.156,0,.072))
            k.rod("black", p - ax*.02, p + ax*.006,.024)
    k.section = "Coiled steel"
    k.turn("rust",(-.854,-.248,0),Z,[(0,.201),(.105,.212),(.11,.146),(0,.156)],24,True)
    if k.lod != 2:
        for j in range(4 if k.lod == 0 else 2):
            k.ring("brass",(-.854,-.248,.121+j*.023),Z,.19+j*.004,.014,24,6)
        k.hose("brass",[(-.666,-.286,.188),(-.682,-.436,.161),(-.8,-.555,.047),
                        (-.989,-.548,.022),(-1.11,-.369,.016)],.013,6)


def roofing(k):
    k.section = "Crushed roof"
    # One strip folded along the ribs and buckled into a jagged edge at the left.
    n = (40, 24, 12)[k.lod]
    points = []
    for i in range(n+1):
        x = 2*i/n - 1
        for j in range(3):
            u = -.27 + .88*x + .014*j
            y = .399 + .174*j + .021*sin(14*x) + .056*x
            z = .126 + (.282-.052*x)*j + .116*sin(3*x+j*.4) + .036*(i%2)
            if j == 2:
                z += .045*sin(i*2.48) - max(0, .29-abs(x+.4))*.82
            points.append(V((u,y,max(.018,z))))
    size = len(points)
    faces = []
    for i in range(n):
        for j in (0,1):
            a = i*3+j
            faces.append((a,a+1,a+4,a+3))
    faces += [tuple(j+size for j in reversed(f)) for f in faces]
    loop = list(range(0, size, 3)) + [size-2] + list(range(size-1,1,-3)) + [1]
    faces += [(a,b,b+size,a+size) for a,b in zip(loop,loop[1:]+loop[:1])]
    k.mesh("rust",points+[p+.009*Y for p in points],faces)
    k.box("iron",(-.137,.503,.066),(1.85,.235,.131),.006,rz(.083))
    k.box("rust",(-.449,.571,.218),(1.48,.087,.126),.006,rz(-.029) @ ry(-.135))
    for i in range(3):
        o = V((.751 + .215*i,.313,.131))
        axis = V((.036*i,1,-.057)).normalized()
        k.turn("rust" if i != 1 else "steel",o,axis,[(-.419,.102),(.368,.102),(.368,.083),(-.419,.083)],20,True)
        if k.lod < 2:
            k.ring("iron",o-axis*.395,axis,.103,.012)
    k.turn("cyan",(.957,.307,.308),Y,[(-.411,.108),(.313,.108),(.313,.084),(-.411,.084)],20,True)


def parts(k):
    k.section = "Broken reduction sprocket"
    a = V((-.239,-.278, .052))
    n = (22,14,9)[k.lod]
    k.turn("iron",a,Z,[(-.05,.195),(.052,.196),(.052,.156),(-.05,.156)],32,True)
    k.turn("steel",a,Z,[(-.03,.087),(.066,.087),(.066,.046),(-.03,.046)],24,True)
    for j in range(6):
        q = rz(j*pi/3)
        k.box("iron",a+q @ V((.122,0,0)),(.102,.047,.057),.006,q)
    for j in range(n-2):
        q = rz(2*pi*j/n)
        k.box("rust" if j%4 == 0 else "steel",a+q@V((.202,0,0)),(.032,.021,.087),.004,q)
    k.section = "Bent sill"
    q = rz(.11) @ ry(.086)
    p = V((.37,-.396,.14))
    k.box("amber",p,(1.25,.07,.151),.008,q)
    for s in (-1,1):
        k.box("rust",p+q@V((0,.025,s*.071)),(1.263,.129,.021),.005,q)
    k.stamp("stripe",p+q@V((.11,-.037,0)),.52,.071,q@-Y,q@Z)
    if not k.lod:
        for j in (-1,1):
            k.bolt(p+q@V((.58*j,-.037,0)),q@-Y,.02)
    k.section = "Loose castings"
    k.turn("rust",(-.614,-.674,0),Z,[(0,.061),(.036,.061),(.036,.022),(0,.022)],9,True)
    rng = random.Random(412)
    for i in range((86,29,10)[k.lod]):
        a = rng.uniform(0,math.tau)
        f = rng.uniform(.62,1.09)
        x,y = 1.147*cos(a)*f,.623*sin(a)*f
        w = rng.uniform(.022,.087)
        if i % 5 == 0:
            k.turn("rust",(x,y,.013),Z,[(-.013,w*.49),(.017,w*.49),(.017,w*.28),(-.013,w*.28)],8,True)
        else:
            q = rz(rng.uniform(0,pi))
            k.box(rng.choice(("iron","rust","cream","steel")),(x,y,w*.138),
                  (w,.57*w,.276*w),0,q)


def build(k):
    roofing(k)
    wheel(k)
    blower(k)
    parts(k)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args(sys.argv[sys.argv.index("--")+1:])
    save(args.output, build, False)
