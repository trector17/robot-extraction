"""M-08 isolation manifold with tank, pressure gauges, wheel valves and bleed lines."""
import argparse
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).parent))
from service_kit import V, X, Y, Z, cos, sin, pi, rx, ry, rz, save

HEADER_Y = -.268
HEADER_Z = .671
RISER_Y = .226
RISER_X = 1.346
SHELL_X = -.187
SHELL_Y = .213


def flange(k, at, axis, radius=.159, style="iron", bore=False):
    """Bolt circle lies clear of the pipe. Exposed ports have a turned open bore."""
    p = V(at)
    u = axis.cross(Z if abs(axis.z) < .9 else X).normalized()
    v = axis.cross(u)
    if k.lod >= 1 and not bore:
        k.rod(style,p-axis*.064,p+axis*.064,radius*1.51,26)
        return
    for s in ([1] if bore else [-1,1]):
        profile = [(0,radius*1.38),(.011,radius*1.54),(.053,radius*1.54),
                   (.068,radius*1.435),(.068,radius*1.05)]
        if bore:
            profile = [(-.075,radius*1.15),(-.069,radius*1.53),(-.011,radius*1.53),
                       (0,radius*1.435),(0,radius*.88),(-.075,radius*.88)]
        k.turn(style, p, axis*s, profile, 28, bore)
    if bore:
        k.turn("rust", p,axis,[(-.219,radius*.89),(-.002,radius*.89),
                               (.004,radius*.835),(-.219,radius*.835)],24,True)
        k.rod("black",p-axis*.23,p-axis*.213,radius*.86,22)
    elif k.lod == 0:
        k.ring("black",p,axis,radius*1.479,.009,28,4)
    if not k.lod:
        for i in range(8):
            a = (i+.5)*pi/4
            q = p+(u*cos(a)+v*sin(a))*radius*1.267
            if bore:
                k.rod("black",q-axis*.009,q+axis*.0017,.018,8)
                if i in (0,3,4):
                    k.rod("rust",q-axis*.082,q+axis*.055,.014,8)
                    k.bolt(q+axis*.015,axis,.025)
            else:
                k.bolt(q-axis*.069,-axis,.022,"rust")
                k.bolt(q+axis*.069,axis,.022,"steel")
                k.rod("iron",q+axis*.083,q+axis*.102,.012,6)


def wheel(k, center, axis, radius, color="red"):
    o = V(center)
    u = X
    v = axis.cross(u).normalized()
    k.ring(color,o,axis,radius,.104*radius,36,8)
    k.turn(color,o,axis,[(-.064,radius*.197),(-.027,radius*.266),(.026,radius*.266),
                           (.046,radius*.187)],16)
    k.rod("brass",o+axis*.037,o+axis*.068,radius*.152,6)
    for i in range(5):
        a = i*2*pi/5 + .161
        inner = o-axis*.009+(u*cos(a-.18)+v*sin(a-.18))*radius*.17
        outer = o+(u*cos(a)+v*sin(a))*radius
        k.beam(color,inner,outer,radius*.136,radius*.091,.007)
        if k.lod == 0:
            k.rod(color,outer-axis*.022,outer+axis*.022,radius*.13,10)
    if not k.lod:
        knob = o+(u*cos(.161)+v*sin(.161))*radius
        k.rod("steel",knob,knob+axis*.127,.014)
        k.turn("black",knob,axis,[(.034,.017),(.045,.029),(.119,.031),(.133,.018)],12)


def valve(k, center, axis, stem, size):
    """Flared cast valve body, bolted bonnet, stem guide and rising screw."""
    p = V(center)
    k.turn("cyan",p,axis,[(-.212,.16),(-.136,.169),(-.099,.207),(-.069,.221),
                          (.069,.221),(.099,.207),(.136,.169),(.212,.16)],24)
    k.turn("iron",p,stem,[(.112,.151),(.225,.15),(.258,.171),(.305,.171),
                          (.324,.094),(.352,.084)],24)
    k.rod("brass",p+stem*.334,p+stem*.39,.074,8)
    k.rod("chrome",p+stem*.37,p+stem*.571,.032,12)
    for s in (-1,1):
        q = p+axis*s*.107
        k.beam("rust",q+stem*.295,q+stem*.456,.042,.058,.007)
        k.beam("iron",q+stem*.456,p+stem*.48,.042,.048,.005)
        if not k.lod:
            k.bolt(q+stem*.318+stem.cross(axis)*.069,stem,.018)
    if k.lod == 0:
        for j in range(6):
            k.ring("steel",p+stem*(.39+j*.016),stem,.032,.005,14,4)
        k.ring("rust",p+stem*.274,stem,.168,.009)
    k.rod("brass",p+stem*.453,p+stem*.506,.052,8)
    wheel(k,p+stem*.555,stem,size)


def underframe(k):
    k.section = "Service skid"
    for s in (-1,1):
        # Slotted skids, fork receivers, bolted cleats and lifting eyes.
        k.box("iron",(0,.638*s,.115),(3.6,.17,.21),.019)
        k.box("amber",(0,.638*s,.214),(3.62,.22,.041),.009)
        k.box("rust",(0,.638*s,.026),(3.62,.215,.052),.008)
        k.box("iron",(1.683*s,0,.119),(.174,1.222,.19),.012)
        k.box("rust",(1.683*s,0,.217),(.18,1.223,.047),.009)
        k.box("iron",(.594*s,0,.134),(.372,1.568,.244),.016)
        for f in (-1,1):
            k.box("black",(.594*s,.783*f,.137),(.288,.021,.137),.006)
            k.box("amber",(1.535*s,.643*f,.254),(.347,.187,.044),.006)
            k.ring("rust",(1.536*s,.647*f,.3),Y,.079,.026,20)
            k.stamp("stripe",(1.166*s,.726*f,.119),.67,.092,Y*f)
            if k.lod == 0:
                for x in (1.398,1.669):
                    k.bolt((s*x,.644*f,.279),Z,.022)
    k.box("iron",(0,0,.258),(3.184,1.071,.066),.008)
    k.stamp("company",(0,-.726,.12),.733,.13,-Y)
    k.stamp("capacity",(0,.726,.12),.732,.1,Y)
    for x in (-1.368,-.473,.471,1.315):
        k.box("rust",(x,HEADER_Y,.323),(.212,.535,.066),.009)
        k.box("iron",(x,HEADER_Y,.417),(.125,.275,.206),.009)
        if k.lod == 2:
            continue
        k.turn("iron",(x,HEADER_Y,HEADER_Z),X,[(-.065,.164),(-.065,.18),(.065,.18),
                                                (.065,.164)],20,True)
        if k.lod < 2:
            for y in (-.187,.187):
                k.bolt((x,HEADER_Y+y,.357),Z,.021)
                k.beam("rust",(x,HEADER_Y+y,.347),(x,HEADER_Y+y*.548,.563),.044,.083)
    if not k.lod:
        for i in range(26):
            x = -1.5+i*.12
            k.box("iron",(x,-.542,.27),(.05,.23,.042))
            k.box("iron",(x,.531,.27),(.05,.21,.042))
        for x in (-1.766,1.766):
            for y in (-.396,0,.396):
                k.bolt((x,y,.118), X*(1 if x>0 else -1), .021)


def loop(k):
    k.section = "Header and return"
    h = V((0,HEADER_Y,HEADER_Z))
    # Main intake to the vessel. The inspection end is unplugged and
    # reveals the dark tube lining. The opposite end has a blanking flange.
    k.rod("cyan",h-X*1.729,h+X*1.603,.16,28)
    k.turn("cyan",h+X*1.532,X,[(.058,.16),(.244,.16),(.244,.135),(.058,.135)],28,True)
    flange(k,h+X*1.817,X,.16,"steel",True)
    flange(k,h-X*1.718,-X,.16,"rust")
    k.rod("iron",h-X*1.769,h-X*1.797,.16,24)
    for x in (-1.149,-.559,.597,1.174):
        flange(k,h+X*x,X,.154)
    k.rod("amber",h+X*.271,h+X*.365,.164,28)
    k.rod("amber",h-X*.389,h-X*.31,.164,28)
    k.box("iron", (0,HEADER_Y-.164,HEADER_Z),(.47,.026,.15),.008)
    k.stamp("mark",(0,HEADER_Y-.179,HEADER_Z),.45,.129,-Y)
    for s in (-1,1):
        axis = X*s
        x = RISER_X*s
        y = RISER_Y
        top = 1.964 if s == 1 else 1.747
        # Tangent elbows retain their bore radius through each quarter turn.
        p = V((x,HEADER_Y,HEADER_Z))
        spine = [p,p+Y*.153]
        for i in range(1,7):
            a = i*pi/12
            spine.append(V((x,y-.341+.341*sin(a),HEADER_Z+.341*(1-cos(a)))))
        spine.append(V((x,y,top-.302)))
        for i in range(1,7):
            a = i*pi/12
            spine.append(V((x-s*.302*(1-cos(a)),y,top-.302+.302*sin(a))))
        spine.append(V((SHELL_X,y,top)))
        k.hose("cyan",spine,.139,24,1)
        flange(k,(x,y,1.108),Z,.137,"iron")
        flange(k,(SHELL_X+s*.678,y,top),axis,.139,"rust")
        k.rod("amber",(x,y,1.227),(x,y,1.318),.142,24)
        k.rod("cream",(x,y,1.219),(x,y,1.24),.143,24)
        k.box("iron",(x,.412,.568),(.133,.162,.579),.012)
        k.box("rust",(x,.314,.837),(.142,.256,.104),.008)
        if k.lod < 2:
            for end, vec in ((spine[1],Y),(spine[7],Z),(spine[8],Z),(spine[14],X)):
                k.ring("rust",end,vec,.139,.008,24,4)
    k.section = "Isolation valves"
    valve(k,(-.856,HEADER_Y,HEADER_Z),X,V((0,-.227,.974)).normalized(),.259)
    valve(k,(.879,HEADER_Y,HEADER_Z),X,V((0,-.756,.654)).normalized(),.283)
    valve(k,(RISER_X,RISER_Y,1.524),Z,-Y,.223)
    if k.lod < 2:
        # Small lockout tag fixed to the right valve with stainless wire.
        k.hose("steel", [(1.37,-.349,1.338),(1.392,-.379,1.268),(1.43,-.397,1.254),
                         (1.48,-.362,1.339)],.007,6,2)
        k.box("amber",(1.435,-.396,1.203),(.243,.016,.101),.004)
        k.stamp("tag",(1.435,-.406,1.203),.223,.079,-Y)


def vessel(k):
    k.section = "Separator"
    p = V((SHELL_X,SHELL_Y,0))
    # Domed pressure vessel, welded skirt with gusseted footings.
    k.turn("cyan",p,Z,[(.346,.215),(.401,.283),(.471,.354),(.527,.391),
                        (.618,.413),(1.956,.413),(2.052,.401),(2.126,.358),
                        (2.207,.278),(2.25,.181),(2.271,.083)],36)
    k.turn("iron",p,Z,[(.279,.426),(.338,.426),(.346,.39),(.545,.341)],32)
    for i in range(8 if k.lod < 2 else 4):
        a = i*pi/(4 if k.lod < 2 else 2)
        d = X*cos(a)+Y*sin(a)
        k.beam("rust",p+d*.399+Z*.325,p+d*.34+Z*.514,.04,.079)
        k.bolt(p+d*.401+Z*.348,Z)
    for z in (() if k.lod == 2 else (.621,1.898,2.011)):
        k.turn("rust",p+Z*z,Z,[(-.026,.41),(-.018,.424),(.019,.424),(.026,.41)],32)
    k.rod("amber",p+Z*1.774,p+Z*1.861,.417,36)
    k.rod("cream",p+Z*1.847,p+Z*1.869,.42,36)
    k.rod("steel",p+Z*2.256,p+Z*2.319,.089,18)
    k.rod("rust",p+Z*2.308,p+Z*2.353,.133,20)
    k.rod("brass",p+Z*2.349,p+Z*2.452,.062,8)
    for s in (-1,1):
        q = p+V((0,s*.425,1.609))
        k.box("iron",q,(.697,.093,.273),.019)
        k.stamp("id",q+Y*s*.049,.648,.219,Y*s)
        for x in (-.329,.329):
            k.bolt(q+X*x+Y*s*.046,Y*s,.012)
    k.box("iron",p+V((0,.431,1.331)),(.574,.061,.153),.007)
    k.stamp("warn",p+V((0,.464,1.331)),.548,.132,Y)
    if not k.lod:
        # Vertical sight tube and scale, with isolation cocks at both ends.
        x = -.591
        k.rod("glass",(x,-.126,.785),(x,-.126,1.62),.027,12)
        k.rod("brass",(x,-.126,.791),(x,-.126,1.157),.028,12)
        k.box("cream",(x-.042,-.097,1.196),(.084,.023,.739))
        for i in range(21):
            k.box("black",(x-.044,-.113,.868+i*.033),(.051 if i%5 == 0 else .024,.012,.006))
        for z in (.81,1.59):
            k.rod("rust",(x,-.126,z),(x+.16,.041,z),.038)
            k.rod("brass",(x,-.126,z-.045),(x,-.126,z+.045),.043,8)
        for x in (-.799,.445):
            k.rod("rust",(x,.442,.322),(x,.442,1.864),.051,12)
            k.rod("steel",(x,.442,1.636),(x,.281,1.768),.029,12)


def instruments(k):
    k.section = "Meter bridge"
    # Separate pressure pickups upstream and downstream of the isolation
    # valves, with brass union nuts and a shared instrument backplate.
    k.box("iron",(.084,-.381,1.246),(.756,.081,.379),.018)
    k.box("rust",(.084,-.288,1.183),(.197,.27,.262),.012)
    for s in (-1,1):
        origin = V((.084+s*.181,-.456,1.261))
        k.turn("steel",origin,-Y,[(-.082,.129),(-.047,.153),(.044,.158),(.055,.147)],32)
        k.rod("black",origin-Y*.05,origin-Y*.058,.143,32)
        k.stamp("dial",origin-Y*.059,.256,.256,-Y,Z,32)
        if k.lod == 2:
            continue
        k.ring("chrome",origin-Y*.058,Y,.133,.008,32,6)
        tip = origin-Y*.067
        needle = X*(-.044 if s < 0 else -.094)+Z*(.086 if s < 0 else .024)
        k.beam("red",tip-needle*.26,tip+needle,.011,.007)
        k.rod("iron",tip+Y*.007,tip-Y*.009,.017,8)
        k.rod("brass",origin-Z*.148,origin-Z*.223,.043,6)
        if not k.lod:
            k.hose("brass",[origin-Z*.184,origin-Z*.247,origin+V((s*.14,.017,-.317)),
                           origin+V((s*.205,.134,-.359)),origin+V((s*.207,.15,-.477))],.019)
    k.box("amber", (.084,-.433,1.454), (.571,.044,.087),.006)
    k.stamp("capacity",(.084,-.457,1.455),.538,.063,-Y)
    if k.lod == 2:
        return
    # A looped copper bypass, check valve and drain pipe along the vessel.
    for offset in (0,.086):
        x = .435+offset
        k.hose("brass",[(x,-.231,.746),(x,-.119,.98),(x,-.108,1.449),
                        (x+.052,-.081,1.614),(.864+offset,-.081,1.697),
                        (1.014+offset,.164,1.808)],.031,10,3)
        for z in (1.057,1.433):
            k.rod("rust",(x,-.113,z-.033),(x,-.113,z+.033),.045,8)
    k.rod("brass",(.743,-.082,1.664),(.743,-.084,1.802),.041,8)
    k.box("red",(.857,-.082,1.814),(.289,.047,.036),.007)
    k.hose("brass",[(-1.332,.247,1.113),(-1.497,.326,.913),(-1.521,.443,.799),
                    (-1.42,.566,.719),(-.761,.581,.719),(-.483,.475,.916)],.038,10,3)
    # A secured blind cap chain and dried leak trails under the inlet.
    if not k.lod:
        k.box("rust",(1.69,-.439,.58),(.12,.047,.084),.006)
        k.box("rust",(1.374,-.411,.365),(.067,.069,.077),.004)
        for i in range(16):
            a = i/15
            o = V((1.683-.316*a,-.451+.043*a,.557-.23*sin(pi*a)-.17*a))
            k.ring("rust" if i%3 else "steel",o,Y if i%2 else X,.031,.006,10,4)
        for i in range(4):
            x = 1.596+i*.029
            k.box("rust",(x,-.421,.315),(.018,.223-.031*i,.012))
            k.box("rust",(x,-.529,.271),(.018,.009,.086-.013*i))


def build(k):
    underframe(k)
    loop(k)
    vessel(k)
    instruments(k)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--output",type=Path,required=True)
    args = parser.parse_args(sys.argv[sys.argv.index("--")+1:])
    save(args.output, build, False)
