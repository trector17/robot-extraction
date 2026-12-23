"""M-08 pump house, a walk-through shell for the Old Foundry review."""
import argparse
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).parent))
from service_kit import V, X, Y, Z, cos, sin, pi, rx, ry, rz, save
from pipe_skid import flange, wheel

# Cross frames repeat along Y. The outer side walls are three replaceable bays.
SIDE = 4.68
END = 3.69
FRAMES = (-END, -1.23, 1.23, END)
EAVES = 4.86
PEAK = 6.43
SLOPE = (PEAK-EAVES)/SIDE


def folded(k, color, origin, u, v, ribs, broken=0):
    """Corrugated sheet with closed rear skin and an optional sheared far edge."""
    start = V(origin)
    n = u.cross(v).normalized()
    count = ribs if k.lod == 0 else (max(1,ribs//2) if k.lod == 1 else 1)
    profile = [(0,0),(.28,0),(.37,.043),(.64,.043),(.73,0)]
    if k.lod == 1:
        profile = [(0,0),(.48,.041)]
    elif k.lod == 2:
        profile = [(0,0)]
    xs = [((j+a)/count,h) for j in range(count) for a,h in profile] + [(1,0)]
    vertices = []
    for j,(t,h) in enumerate(xs):
        lost = 0
        if broken:
            lost = broken*(.39+.25*sin(t*6+.14)+.16*sin(t*18)+.1*cos(j*3.5))
        for top,back in [(0,0),(1,0),(1,1),(0,1)]:
            curl = top*lost*(.389+.24*sin(t*9))
            vertices.append(start+u*t+v*(top*(1-lost))+n*(h-back*.018+curl))
    last = len(vertices)-4
    faces = [(0,3,2,1),(last,last+1,last+2,last+3)]
    for j in range(0,last,4):
        for a in range(4):
            b = (a+1)%4
            faces.append((j+a,j+b,j+b+4,j+a+4))
    k.mesh(color,vertices,faces)


def foundation(k):
    k.section = "Plinth"
    # The raised sill keeps the visual floor clear of terrain and leaves a
    # flat approach at each end. Cross seams and rail channels follow bays.
    k.box("iron",(0,0,.085),(9.79,7.82,.17),.024)
    for x in (-3.16,0,3.16):
        for y in (-2.47,0,2.47):
            k.box("steel",(x,y,.176),(3.145,2.452,.047),.007)
    for s in (-1,1):
        k.sheet("iron",[(s*3.711,.012),(s*4.216,.012),(s*3.939,.175),(s*3.711,.205)],
                -2.22,2.22,b=.006)
        k.box("amber",(s*1.516,0,.204),(.097,7.286,.009))
        k.box("iron",(s*4.718,0,.354),(.31,7.521,.354),.019)
        if k.lod < 2:
            for y in (-3.053,-1.036,1.036,3.053):
                k.box("iron",(s*1.274,y,.211),(.253,1.897,.024),.003)
                if not k.lod:
                    for i in range(18):
                        k.box("black",(s*1.274,y-.866+i*.102,.226),(.17,.043,.007))
            for z in (.069,.129):
                k.box("rust",(s*4.834,0,z),(.125,7.499,.049))
    if not k.lod:
        for i in range(8):
            k.box("rust",(0,-3.841-i*.037,.191-i*.017), (4.18,.017,.024))


def skeleton(k):
    k.section = "Portal frames"
    for s in (-1,1):
        x = SIDE*s
        for y in FRAMES:
            k.box("iron",(x,y,2.516),(.228,.261,4.71),.012)
            if k.lod < 2:
                for t in (-1,1):
                    k.box("rust",(x+t*.119,y,2.545),(.044,.339,4.681),.006)
                    k.bolt((x+s*.149,y+t*.117,4.553),X*s,.023)
                k.box("iron",(x,y,.567),(.41,.473,.162),.016)
                k.box("red",(x,y,.964),(.354,.378,.661),.017)
                k.box("amber",(x,y,1.272),(.36,.391,.103),.006)
            k.beam("rust",(s*3.62,y,4.591),(x,y,3.53),.142,.113)
        k.box("rust",(x,0,4.79),(.334,7.792,.168),.016)
    for j,y in enumerate(FRAMES):
        k.section = "Truss %d" % (j+1)
        k.box("iron",(0,y,4.629),(9.534,.217,.154),.012)
        k.box("rust",(0,y,4.729),(9.572,.258,.047))
        k.box("rust",(0,y,5.47),(.15,.181,1.639),.007)
        k.box("iron",(0,y,6.282),(.416,.224,.267),.019)
        for s in (-1,1):
            k.beam("rust",(0,y,6.345),(s*5.037,y,4.64),.171,.163,.011)
            for i in range(3):
                x = (.759+i*1.22)*s
                high = PEAK-SLOPE*abs(x)-.139
                k.beam("iron",(x-s*.609,y,4.673),(x,y,high),.085,.084)
                k.beam("iron",(x+s*.609,y,4.673),(x,y,high),.085,.084)
                if k.lod < 2:
                    k.box("rust",(x,y,high),(.243,.193,.171),.008)
                    k.bolt((x,y-.097,high),-Y,.026)
    k.section = "Purlins"
    for s in (-1,1):
        for i,x in enumerate((.126,1.21,2.51,3.641,4.817)):
            p = V((x*s,0,PEAK-SLOPE*x+.011))
            if s == 1 and i == 3:
                k.beam("iron",p-Y*3.951,p-Y*1.131,.101,.097)
                k.beam("rust",p-Y*1.131,p+V((-.18,-.67,-.661)),.101,.097)
                k.beam("iron",p+Y*.689,p+Y*3.951,.101,.097)
            else:
                k.box("iron",p,(.093,7.957,.103))


def panes(k, origin, direction, width, height, bay):
    """Angle-iron muntins and individually missing or cracked windowpanes."""
    start = V(origin)
    normal = direction.cross(Z)
    nx = 3 if width < 2.8 else 4
    ny = 2
    dx, dz = width/nx,height/ny
    for j in range(nx+1):
        p = start+direction*(dx*j)
        k.beam("rust",p,p+Z*height,.053 if j and j != nx else .082)
    for j in range(ny+1):
        p = start+Z*(dz*j)
        k.beam("iron",p,p+direction*width,.062 if j==1 else .091)
    for ix in range(nx):
        for iz in range(ny):
            seed = (bay*47+ix*29+iz*35)%12
            if seed in (1,3,5,11):
                continue
            p = start+direction*(dx*ix+.017)+Z*(dz*iz+.017)
            w,h = dx-.034,dz-.034
            outline = [(0,0),(1,0),(1,1),(0,1)]
            if seed in (0,2,6,9):
                if k.lod == 2:
                    continue
                outline = [(0,0),(1,0),(1,.89),(.913,.774),(.924,.536),(.785,.649),
                           (.739,.317),(.569,.44),(.337,.128),(.22,.431),(.142,.374),(0,.817)]
                if seed in (2,9):
                    outline = [(1-a,1-b) for a,b in outline]
            vertices = [p+direction*(a*w)+Z*(b*h)+normal*t for t in (-.011,.008) for a,b in outline]
            n = len(outline)
            k.mesh("glass",vertices,[list(reversed(range(n))),list(range(n,n*2))]+
                   [(i,(i+1)%n,(i+1)%n+n,i+n) for i in range(n)])
            if not k.lod and len(outline)>4:
                for i in range(2,n-1):
                    k.beam("chrome",vertices[n+i],vertices[n+i+1],.009)
            if seed == 4 and not k.lod:
                q = p+direction*(.68*w)+Z*(.56*h)+normal*.008
                for a,b in ((0,1),(.35,0),(1,.28)):
                    k.beam("steel",q,p+direction*(a*w)+Z*(b*h)+normal*.008,.011)


def sides(k):
    for s in (-1,1):
        for i in range(3):
            k.section = ("East" if s == 1 else "West") + " bay %d" % (i+1)
            y = (i-1)*2.46
            x = s*4.752
            bottom = V((x,y-s*1.122,.497))
            if not (s == 1 and i == 1):
                folded(k,"cyan",bottom,Y*(s*2.244),Z*2.037,10,.24 if i==2 and s==-1 else 0)
                k.box("amber",(x+s*.049,y,2.271),(.077,2.259,.139),.006)
                panes(k,bottom+Z*2.048,Y*s,2.244,1.875,i+3*s)
            else:
                # The central service bay has lost both its window and most
                # of the infill, leaving a second way to see the pump.
                folded(k,"cyan",bottom,Y*1.647,Z*1.724,8,.917)
                k.beam("rust",(x,y-.998,.734),(x+.263,y+.742,1.746),.064)
                k.beam("steel",(x,y+.931,4.524),(x+.276,y+.752,3.391),.071)
            k.box("rust",(x,y,4.534),(.202,2.291,.168),.009)
            if k.lod < 2:
                k.box("rust",(x+s*.057,y,.561),(.133,2.356,.108),.008)
                k.box("iron",(x+s*.014,y,2.511),(.165,2.312,.076))
                for q in (-1,1):
                    for z in (.578,2.281):
                        if not (s == 1 and i == 1 and z > 2):
                            k.bolt((x+s*.111,y+q*.99,z),s*X,.025)
        k.section = "Rear wall"
        x = s*3.194
        k.box("rust",(s*1.691,END,2.4),(.178,.267,4.447),.009)
        folded(k,"cyan",(x+1.419,END,.223),-X*2.838,Z*2.274,12)
        panes(k,(x+1.419,END,2.521),-X,2.838,1.939,9+s)
        k.box("amber",(x,END+.051,2.313),(2.838,.084,.112))
        k.box("iron",(x,END,.417),(2.883,.288,.449),.016)
    k.box("rust",(0,END,3.827),(3.548,.234,.198),.009)
    folded(k,"iron",(1.689,END,3.912),-X*3.378,Z*.651,11)
    k.stamp("stripe",(0,END-.12,3.826),1.802,.17,-Y)


def frontage(k):
    k.section = "Entry track"
    k.box("rust",(0,-3.842,4.301),(9.32,.215,.512),.016)
    k.box("iron",(0,-3.959,4.166),(9.701,.127,.135),.009)
    k.box("iron",(0,-3.966,4.521),(9.704,.139,.128),.009)
    k.box("iron",(0,-4.018,4.657),(3.162,.212,.944),.038)
    k.stamp("id",(0,-4.129,4.661),2.964,.868,-Y)
    for s in (-1,1):
        x = 2.19*s
        k.box("iron",(x,-3.732,2.219),(.211,.269,4.139),.012)
        k.box("amber",(x,-3.776,1.016),(.257,.294,1.56),.015)
        k.box("rust",(x,-3.776,.32),(.342,.361,.223),.011)
        if k.lod < 2:
            for i in range(3):
                k.box("black",(x,-3.932,.596+i*.459),(.244,.02,.149),0,ry(.292*s))
                k.bolt((s*1.511,-4.126,4.356+i*.297),-Y,.023)
        # Low masonry sill and steel weather cladding behind each slider.
        k.box("iron",(3.43*s,-END,.56),(2.285,.208,.721),.012)
        folded(k,"iron",(3.426*s-1.171,-END,.758),X*2.342,Z*3.336,9)
        k.section = "East slider" if s == 1 else "West slider"
        # The right hand leaf is jammed a little short of its open stop.
        x = (3.061 if s == 1 else -3.428)
        face = -4.049
        folded(k,"cyan",(x-1.101,face,.279),X*2.202,Z*3.659,10,.32 if s==1 else 0)
        for d in (-1,1):
            k.box("rust",(x+1.092*d,face-.026,2.109),(.106,.159,3.743),.007)
            k.box("iron",(x+.721*d,face,3.978),(.158,.116,.304),.007)
            k.rod("rust",(x+.721*d,face-.099,4.133),(x+.721*d,face+.053,4.133),.092,14)
            k.bolt((x+.721*d,face-.102,4.133),-Y,.034)
        for z in (.361,1.843,3.916):
            k.box("iron",(x,face-.041,z),(2.215,.121,.119),.009)
        k.beam("rust",(x-s*1.046,face-.051,.398),(x+s*1.046,face-.051,1.812),.095)
        k.box("amber",(x,face-.073,.566),(2.138,.109,.217),.007)
        k.stamp("stripe",(x,face-.13,.564),2.036,.19,-Y)
        q = V((x,face-.102,2.671))
        if s == -1:
            k.box("iron",q,(1.938,.094,.474),.017)
            k.stamp("company",q-Y*.05,1.841,.365,-Y)
        else:
            k.box("iron",q,(1.233,.094,.373),.013)
            k.stamp("warn",q-Y*.05,1.14,.28,-Y)
        if k.lod < 2:
            p = V((x-.924*s,face-.068,1.406))
            k.hose("steel",[p-Z*.212,p-Y*.123-Z*.177,p-Y*.123+Z*.177,p+Z*.212],.028,8,2)
            for t in (-1,1):
                k.box("iron",p+Z*(t*.212),(.118,.14,.141),.007)
                k.bolt(p+Z*(t*.212)-Y*.074,-Y,.024)
        k.section = "Gable"
        for end in (-1,1):
            y = end*3.707
            if s==1 and end==-1:
                # Torn sheet near the ridge exposes the truss.
                k.sheet("cyan",[(.13,4.824),(.79,4.821),(.637,4.997),(.821,5.181),
                                (.412,5.387),(.933,5.713),(.66,6.05),(.13,6.187)],y-.132,y-.046,1)
                continue
            k.sheet("cyan",[(.095*s,4.83),(4.123*s,4.83),(.095*s,6.211)],y+.067*end,y+.123*end,1)
            for i in range(1,9 if k.lod==0 else 4):
                xx = i*(.47 if not k.lod else 1.026)
                h = 1.379-.331*xx
                k.box("iron",(s*xx,y+.126*end,4.827+h/2),(.058,.058,h))
    k.box("rust",(0,-3.876,5.662),(1.026,.203,.748),.021)
    k.box("black",(0,-3.985,5.665),(.893,.036,.631))
    for i in range(5 if not k.lod else 3):
        k.box("steel",(0,-4.026,5.449+i*(.109 if not k.lod else .183)),(.843,.159,.054),.004,rx(-.23))


def roof(k):
    for s in (-1,1):
        k.section = ("East" if s == 1 else "West") + " roof"
        # Missing rippled steel and exposed intermediate purlins.
        for i in range(7):
            if s == 1 and i in (1,2,3) or s==-1 and i==4:
                continue
            y = -3.963+1.131*i+(.0 if s<0 else 1.126)
            damaged = (.71 if s == 1 and i in (0,4) else .395 if s==-1 and i==3 else 0)
            folded(k,"iron",(.082*s,y,PEAK+.024),-s*Y*1.126,V((4.996*s,0,-1.676)),6,damaged)
        for y in (-3.851,3.851):
            k.beam("rust",(0,y,6.397),(5.074*s,y,4.704),.184,.163,.008)
        k.box("rust",(s*4.986,0,4.664),(.184,7.981,.153),.008)
        k.box("iron",(s*5.055,0,4.726),(.048,7.98,.183))
        k.box("iron",(s*.122,0,6.481),(.307,7.981,.091),.007,ry(.317*s))
        if k.lod < 2:
            k.hose("rust",[(s*5.022,3.361,4.664),(s*5.026,3.361,4.389),(s*4.951,3.412,4.078),
                           (s*4.96,3.412,.692),(s*5.037,3.42,.341),(s*5.147,3.42,.27)],.078,12,3)
            for z in (1.71,3.683):
                k.rod("steel",(s*4.96,3.412,z),(s*4.96,3.412,z+.06),.094)
    k.section = "Stack"
    p = V((-3.651,1.568,0))
    k.box("iron",p+Z*.631,(1.286,1.33,.86),.044)
    k.turn("rust",p,Z,[(.936,.559),(1.291,.559),(1.523,.354),
                        (6.576,.344),(7.503,.311),(7.678,.321)],24)
    k.turn("iron",p,Z,[(7.638,.344),(7.705,.392),(7.916,.392),(7.929,.324),
                        (7.913,.277),(7.638,.277)],24,True)
    k.rod("black",p+Z*7.678,p+Z*7.698,.303,24)
    for z in (1.461,3.657,5.616,7.391):
        k.turn("iron",p,Z,[(z-.078,.347),(z-.057,.393),(z+.057,.393),(z+.078,.349)],24)
    k.rod("cream",p+Z*6.846,p+Z*7.166,.348,24)
    k.rod("red",p+Z*6.521,p+Z*6.845,.357,24)
    k.box("rust",p+Z*5.274,(1.039,1.049,.222),.026,ry(-.324))
    if k.lod < 2:
        for x,y in [(-4.79,-.398),(-2.52,3.456)]:
            # Clamp both stays above the sheet on the supporting purlins.
            foot = V((x,y,PEAK-SLOPE*abs(x)+.092))
            k.box("rust",foot,(.279,.277,.175),.012,ry(-.324))
            k.ring("steel",foot+Z*.093,Y,.065,.023,14)
            k.rod("steel",p+Z*7.386,foot+Z*.131,.019,8)
    # A crooked rooftop turbine ventilator on the remaining sheeting.
    p = V((3.135,2.695,5.452))
    k.box("rust",p,(1.336,1.284,.201),.026,ry(.317))
    k.turn("iron",p,Z,[(-.081,.53),(.575,.53),(.724,.524),(.784,.393)],24)
    k.turn("rust",p,Z,[(.699,.601),(.752,.601),(.908,.144)],24)
    if k.lod < 2:
        for i in range(16):
            spin = rz(2*pi*i/16)
            k.box("steel",p+spin @ V((.531,0,.461)),(.042,.106,.373),0,spin @ rx(.255))


def pumping_set(k):
    k.section = "Drive unit"
    o = V((-2.309,-.526,1.177))
    k.box("iron",(-2.398,.197,.362),(2.472,3.575,.316),.057)
    for x in (-3.1,-1.592):
        k.box("amber",(x,.194,.533),(.268,3.373,.114),.012)
        for y in (-1.033,.062,1.475):
            k.bolt((x,y,.594),Z,.047)
    k.box("rust",(-2.309,.147,.663),(1.612,2.52,.241),.037)
    k.turn("cyan",o,Y,[(-.511,.424),(-.459,.563),(-.331,.616),(.612,.616),
                          (.809,.547),(.912,.368),(.959,.122)],28)
    if k.lod < 2:
        for i in range(20):
            spin = ry(i*pi/10)
            k.box("iron",o+spin @ V((0,.132,.628)),(.046,.911,.087),0,spin)
    k.rod("rust",o-Y*.196,o-Y*.996,.13,20)
    k.box("cyan",o+V((.43,.162,.493)),(.496,.68,.492),.026)
    k.stamp("capacity",o+V((.431,-.184,.509)),.461,.089,-Y)
    k.section = "Flywheel"
    hub = o-Y*.861
    k.turn("iron",hub,Y,[(-.189,.718),(-.176,.821),(.161,.821),(.182,.718)],36,True)
    k.turn("red",hub,Y,[(-.201,.671),(-.201,.763),(-.153,.775),(-.131,.671)],36,True)
    k.turn("brass",hub,Y,[(-.236,.213),(-.154,.249),(.184,.244),(.215,.173)],22)
    k.rod("iron",hub-Y*.306,hub+Y*.064,.126,18)
    for i in range(7):
        a = 2*pi*i/7
        inner = V((sin(a-.087),0,cos(a-.087)))
        outer = V((sin(a+.087),0,cos(a+.087)))
        k.beam("red",hub+inner*.185,hub+outer*.732,.113,.18,.012)
        k.bolt(hub+inner*.177-Y*.238,-Y,.026)
    k.section = "Water lines"
    # Filter drum on the main line and a pressure take-off near the door.
    p = V((-2.369,1.114,1.193))
    k.turn("cyan",p,Z,[(-.471,.314),(-.376,.572),(.227,.565),(.488,.421),(.557,.254)],28)
    k.ring("rust",p+Z*.145,Z,.563,.041,26)
    k.rod("steel",o+Y*.812,p,.173,20)
    k.hose("cyan",[p+Z*.429,p+Z*1.41,p+Z*1.64+X*.17,
                  (-1.807,1.115,2.881),(-1.542,1.129,2.694),
                  (-1.535,1.131,2.31),(-1.535,1.133,.414)],.176,18,3)
    flange(k,(-1.537,1.131,1.058),Z,.174)
    flange(k,p+Z*.916,Z,.173)
    k.rod("amber",(-1.535,1.131,1.64),(-1.535,1.131,1.781),.183,20)
    k.rod("iron",(-1.535,1.145,1.353),(-1.535,.733,1.353),.081,12)
    wheel(k,(-1.535,.711,1.353),-Y,.269,"amber")
    k.hose("rust",[(-3.65,1.568,1.572),(-3.644,.133,1.666),(-3.651,-.377,1.666),
                   (-3.436,-.626,1.671),(-2.781,-.624,1.671)],.115,14,3)
    if k.lod == 2:
        return
    flange(k,(-3.646,.319,1.666),Y,.11)
    k.hose("brass",[(-2.396,1.115,2.398),(-2.267,.998,2.388),(-1.407,.659,2.366),
                    (-1.374,-.554,2.358),(-1.448,-.869,2.141),(-1.467,-.911,1.691)],.046,10,3)
    q = V((-1.445,-.911,2.147))
    k.rod("steel",q+Y*.025,q-Y*.093,.176,24)
    k.stamp("dial",q-Y*.095,.286,.286,-Y,Z,24)
    k.ring("rust",q-Y*.089,Y,.155,.019,24)
    k.beam("red",q-Y*.104,q-Y*.104+V((-.097,0,.068)),.015)
    k.rod("iron",q-Y*.106,q-Y*.127,.02)
    k.rod("brass",q-Z*.281,q-Z*.134,.069,8)
    for x in (-3.851,-3.531):
        k.rod("amber",(x,-1.867,.282),(x,-1.867,1.451),.036,8)
    for z in (.821,1.38):
        k.rod("amber",(-4.627,-1.867,z),(-3.512,-1.867,z),.034)


def crane(k):
    k.section = "Crane rails"
    for s in (-1,1):
        k.box("iron",(s*3.441,0,4.252),(.215,7.387,.292),.012)
        k.box("rust",(s*3.441,0,4.088),(.32,7.398,.069),.007)
        for y in FRAMES:
            k.box("iron",(s*3.441,y,4.447),(.211,.138,.307))
    k.box("amber",(0,-1.212,3.926),(7.084,.182,.306),.016)
    k.box("iron",(0,-1.212,3.758),(7.111,.356,.064),.008)
    k.stamp("stripe",(1.414,-1.306,3.925),1.717,.194,-Y)
    k.section = "Hoist"
    o = V((-1.817,-1.208,3.634))
    k.box("rust",o,(.822,.581,.337),.031)
    k.box("amber",o-Y*.278,(.698,.118,.306),.011)
    k.rod("iron",o-X*.281,o+X*.281,.211,20)
    for t in (-1,1):
        k.rod("steel",o+X*t*.208+Z*.191-Y*.237,o+X*t*.208+Z*.191+Y*.234,.108)
        k.bolt(o+X*t*.208-Y*.349,-Y,.038)
        k.rod("black",o+X*t*.153,o+X*t*.081-Z*.819,.02,7)
    q = o-Z*.843
    k.box("amber",q,(.281,.214,.242),.024)
    k.rod("rust",q-Y*.13,q+Y*.128,.079)
    k.hose("steel",[q-Z*.073,q-Z*.189,q-Z*.318-X*.032,q-Z*.381+X*.059,
                    q-Z*.351+X*.148,q-Z*.244+X*.173],.038,8,3)
    if k.lod == 0:
        for i in range(13):
            k.ring("rust",o-X*.332-Z*(.16+i*.065), Y if i%2 else X,.039,.009,10,4)
        k.hose("black",[(-3.436,-1.214,4.122),(-3.179,-1.313,3.601),
                        (-2.726,-1.299,3.403),(-2.263,-1.31,3.654)],.032)


def switchgear(k):
    k.section = "Controls"
    k.box("iron",(3.314,1.332,.447),(1.866,.921,.487),.028)
    for i in range(2):
        x = 2.885+.854*i
        k.box("cyan",(x,1.325,1.651),(.841,.719,2.291),.023)
        k.box("iron",(x,.959,1.647),(.796,.074,2.201),.015)
        k.box("cream",(x,.919,1.649),(.734,.041,2.132),.008)
        k.box("black",(x,.882,2.252),(.546,.063,.481),.009)
        k.stamp("warn" if i else "tag",(x,.891,1.684),.566,.172,-Y)
        if k.lod < 2:
            k.stamp("dial",(x,.847,2.296),.335,.335,-Y,Z,18)
            k.beam("red",(x,.838,2.296),(x+.063,.838,2.419),.012)
            for j,color in enumerate(("red","amber","black")):
                x1 = x-.163+.163*j
                k.rod("iron",(x1,.91,1.324),(x1,.843,1.324),.068,12)
                k.rod(color,(x1,.844,1.324),(x1,.802,1.324),.047,12)
            for j in range(4):
                k.box("iron",(x,.894,.785+j*.083),(.552,.037,.039))
            k.hose("black",[(x,1.362,2.754),(x,1.359,3.466),(x+.126,1.358,3.747),
                           (4.554,1.348,3.782)],.044)
    k.section = "Service ladder"
    for s in (-1,1):
        y = 2.747+s*.316
        k.rod("rust",(4.249,y,.214),(4.249,y,4.677),.047,8)
        for z in (.882,3.791):
            k.rod("iron",(4.244,y,z),(4.763,y,z),.041,8)
    for i in range(13 if k.lod<2 else 7):
        z = .477+i*(.321 if k.lod<2 else .642)
        k.rod("amber",(4.252,2.425,z),(4.252,3.069,z),.026,8)
    k.section = "Return main"
    k.hose("cyan",[(4.433,3.159,.267),(4.433,3.163,3.506),(4.319,3.165,3.968),
                   (3.864,3.161,4.123),(-3.258,3.158,4.125),(-3.613,3.171,4.034),
                   (-3.712,3.021,3.698),(-3.651,1.562,2.657)],.138,16,3)
    if k.lod < 2:
        for x in (-2.767,2.632):
            flange(k,(x,3.16,4.12),X,.137)
        for x in (-.948,.943):
            k.box("rust",(x,3.168,4.421),(.086,.131,.451))
            k.ring("steel",(x,3.164,4.114),X,.158,.025,18)
        k.box("iron",(.036,3.006,4.118),(1.042,.069,.214))
        k.stamp("mark",(.036,2.968,4.118),.978,.188,-Y)


def dress(k):
    if k.lod == 2:
        return
    k.section = "Entry lights"
    for s in (-1,1):
        x = 3.667*s
        k.rod("rust",(x,-3.754,4.714),(x,-4.204,4.842),.037)
        k.box("iron",(x,-4.219,4.81),(.592,.192,.294),.023,rx(.383))
        k.box("cream",(x,-4.324,4.767),(.506,.047,.196),.011,rx(.383))
        if k.lod == 0:
            for i in range(4):
                k.box("black",(x-.167+i*.112,-4.362,4.757),(.021,.027,.225),0,rx(.383))
        k.hose("black",[(x,-3.857,4.652),(x-s*.377,-3.887,4.679),
                        (s*2.481,-3.928,4.427),(s*1.431,-3.997,4.536)],.022)
    k.section = "Wall services"
    k.box("iron",(4.89,-2.421,1.463),(.214,1.129,1.244),.023)
    k.box("cream",(5.003,-2.421,1.463),(.047,1.032,1.146),.009)
    k.stamp("tag",(5.031,-2.421,1.764),.846,.2,X)
    for j in range(4):
        k.box("black",(5.034,-2.421,1.134+j*.09),(.032,.796,.042))
    for q in range(2):
        y = -2.657+q*.192
        k.hose("rust",[(4.936,y,1.103),(4.986,y,.723),(5.084,y+.239,.539),
                       (5.088,.842+.404*q,.537),(4.864,1.203+.419*q,.937)],.046)
    if not k.lod:
        k.section = "Service debris"
        # Dismounted blades and a fallen section of corrugated siding stay
        # against the walls, outside the 2.2 m through route.
        folded(k,"rust",(2.583,-2.327,.23),X*1.074,V((.362,1.751,.067)),5,.489)
        k.box("rust",(3.441,-2.171,.407),(.101,1.311,.131),.009,rz(.398))
        for i in range(4):
            k.rod("iron",(3.251+i*.231,-3.107,.271),(3.372+i*.231,-2.497,.365),.062,10)
        k.hose("black",[(2.873,1.189,.836),(2.612,.486,.318),(2.227,.123,.249),
                        (2.411,-.238,.281),(2.946,-.178,.245),(3.372,-.914,.433)],.022)
        for i in range(3):
            k.ring("black",(2.95,-.02,.269+.033*i),Z,.502+i*.046,.019,28,6)


def build(k):
    foundation(k)
    skeleton(k)
    sides(k)
    frontage(k)
    roof(k)
    pumping_set(k)
    crane(k)
    switchgear(k)
    dress(k)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--output",type=Path,required=True)
    args = parser.parse_args(sys.argv[sys.argv.index("--")+1:])
    save(args.output, build, False)
