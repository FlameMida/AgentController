"""Build a standalone remote master from one remote-references model directory.

blender -b -noaudio -P tools/blender/build_remote.py -- path/to/model-directory
"""
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from remote_geometry import (bisect_copy, bottom_hit, cap, circle, collection, cut, dished_key, frame,
                             material, outline, place, planar_layers, remove, rings, round_plan_ends, socket, solid)
from remote_legends import Printer, icon, print_dished_icon, wordmark


def detail_camera(scene,studio):
    code=scene["model_code"]
    length,width,depth=scene["nominal_LWT_mm"]
    shots={
        "RC003-MS": ((0,-length/2+2.0,-depth/2),(.26,-1,.22),(0,0,1),43.),
        "RC001-MS": ((0,length/2-11.6,-.35),(.37,.14,1),(0,1,0),44.),
        "G9N9N": ((width/2-.6,length/2-35.6,-2.65),(1,-.075,.44),(0,0,1),37.),
        "GY3LE": ((0,length/2-25.8,-12.8),(.21,.16,-1),(0,1,0),23.),
    }
    target,normal,up,scale=shots[code]
    camera=bpy.data.cameras.new("Camera_Detail")
    obj=bpy.data.objects.new(camera.name,camera)
    studio.objects.link(obj)
    camera.type="ORTHO"
    camera.ortho_scale=scale
    camera.clip_end=1200
    camera.display_size=4.
    n=Vector(normal).normalized()
    obj.location=Vector(target)+n*260
    obj.rotation_mode="QUATERNION"
    obj.rotation_quaternion=frame(n,up)
    return obj


def end_bounce(scene,studio):
    length,_,depth=scene["nominal_LWT_mm"]
    for end,label in ((-1,"Bottom"),(1,"Top")):
        data=bpy.data.lights.new(label+" cap softbox","AREA")
        data.shape="RECTANGLE"
        data.size,data.size_y=80,51
        data.energy=112000.
        data["light_watts"]=data.energy
        data.color=(1.,.977,.953)
        obj=bpy.data.objects.new(data.name,data)
        studio.objects.link(obj)
        obj.location=(-5,end*(length/2+58),11)
        target=Vector((0,end*length/2,-depth/2))
        obj.rotation_euler=(target-obj.location).to_track_quat("-Z","Y").to_euler()
        receivers=bpy.data.collections.new(label+" cap softbox receivers")
        for part in scene.objects:
            if part.name.startswith(label+" end cap") or (end==-1 and part.name.startswith(("USB-C","Charge indicator"))):
                receivers.objects.link(part)
        obj.light_linking.receiver_collection=receivers


def key_face_light(scene, studio):
    """Light the six satin-black dishes from above, as in Xiaomi's close-up."""
    keys = {"Key_"+k for k in ("back", "home", "menu", "tv", "volUp", "volDown")}
    controls = bpy.data.collections.new("Key face softbox receivers")
    housing = bpy.data.collections.new("Enclosure softbox receivers")
    for obj in scene.objects:
        if obj.type == "MESH":
            is_control = obj.name in keys or (obj.parent and obj.parent.name in keys)
            (controls if is_control else housing).objects.link(obj)
    for name in ("Key softbox", "Fill strip"):
        scene.objects[name].light_linking.receiver_collection = housing

    lamp = bpy.data.lights.new("Key face strip", "AREA")
    lamp.shape = "RECTANGLE"
    lamp.size, lamp.size_y = 174., 154.
    lamp.energy = 412000.
    lamp["light_watts"] = lamp.energy
    lamp.color = (1., .971, .946)
    obj = bpy.data.objects.new(lamp.name, lamp)
    studio.objects.link(obj)
    obj.location = (-6., 74., 133.)
    obj.rotation_euler = (Vector((0., 2., 0.))-obj.location).to_track_quat("-Z", "Y").to_euler()
    obj.light_linking.receiver_collection = controls


class Remote:
    def __init__(self, folder):
        self.folder = Path(folder)
        self.spec = json.loads((self.folder / "dimensions.json").read_text())
        self.code = self.spec["modelCode"].split()[0]
        self.pro = self.code == "RC003-MS"
        self.chromecast = self.code == "G9N9N"
        self.streamer = self.code == "GY3LE"
        self.google = self.chromecast or self.streamer
        self.w, self.l, self.t = (self.spec[k+"Mm"] for k in ("width","length","thickness"))
        self.r = self.spec["cornerRadiusMm"]
        # Front datum is z=0. The tallest crown is included in the nominal depth.
        self.relief = .804 if self.chromecast else (1.03 if self.streamer else .82)
        self.depth = self.t - self.relief
        self.housing = collection("01 · Housing")
        self.keys = collection("02 · Pressable controls")
        self.legends = collection("03 · Pad print and markings")
        self.details = collection("04 · Ports and optics")
        self.studio = collection("05 · Cameras and lighting")
        self.shell = material("Enclosure · "+self.code, self.spec["bodyFill"],
                              .78 if self.pro else (.57 if not self.google else .035),
                              .31 if not self.google else .42,
                              .017 if not self.google else .022)
        self.rear_finish = self.shell if not self.google else material(
            "Housing · moulded reverse", self.spec["bodyFill"],.02,.48,.036 if self.streamer else .022)
        self.ink = material("Legend · "+self.code,self.spec["dpadText"],.035,.49)
        self.shadow = material("Recess · graphite","#242529",.12,.44)
        self.rubber = material("Carbon · elastomer","#202024",.03,.54,.018)
        self.body = self.rear = None

    def asset_hierarchy(self):
        asset=collection(self.code+" · Remote assembly")
        scene=bpy.context.scene
        for group in (self.housing,self.keys,self.legends,self.details):
            asset.children.link(group)
            scene.collection.children.unlink(group)
        root=bpy.data.objects.new("Remote",None)
        root.empty_display_type="PLAIN_AXES"
        root.empty_display_size=5.
        asset.objects.link(root)
        for obj in list(asset.all_objects):
            if obj!=root and obj.parent is None:
                obj.parent=root
        root["model_code"]=self.code
        root["nominal_LWT_mm"]=[self.l,self.w,self.t]
        asset.asset_mark()
        asset.asset_data.description=self.spec["name"]+" · "+self.code+" · 1:1 mm"
        asset.asset_data.tags.new("Remote control")
        asset.asset_data.tags.new(self.code)

    def xy(self,x,y):
        return x-self.w/2, self.l/2-y

    def bore(self, host, name, pos, w,h,r, *, depth=.86,lip=.12,shoulder=0.,
             normal=(0,0,1),up=(0,1,0)):
        tool=socket(self.details,name,w,h,r,depth,lip,shoulder)
        place(tool,pos,normal,up)
        cut(host,tool)

    def housing_pro(self):
        def section(end, station, dx, dz):
            height = self.depth-2*dz
            contour = outline(self.w-2*dx, height, height*.445, 40)
            return [(x, end*(self.l/2-station), z-self.depth/2) for x,z in contour]

        # Each end cap owns the whole end plane and its rolled edge. The silver
        # extrusion stops behind it and has a real pocket for the locating skirt.
        socket_rows = [(4.30,.57,.49), (4.22,.53,.45), (.76,.53,.45),
                       (.76,.045,.032), (.82,.012,.008), (.97,0.,0.)]
        layers = [section(-1,*row) for row in socket_rows]
        layers.extend(section(1,*row) for row in reversed(socket_rows))
        self.body = rings("Body", layers, self.housing, self.shell)
        black = material("End caps · satin black", "#202021", .018, .49, .009)
        black.node_tree.nodes["Principled BSDF"].inputs["Specular IOR Level"].default_value = .27
        cap_rows = [(0.,.38,.25), (.035,.25,.17), (.095,.15,.105), (.18,.073,.048),
                    (.28,.030,.017), (.40,.007,.003), (.51,0.,0.), (.62,0.,0.),
                    (.70,.029,.022), (.70,.615,.535), (.80,.615,.535),
                    (3.98,.615,.535), (4.08,.69,.59)]
        bevel = [(s,dx) for s,dx,_ in cap_rows[:7]]
        round_plan_ends(self.body,self.w,self.l,self.r,bevel)
        for end, name in ((1,"Top end cap"), (-1,"Bottom end cap")):
            part = rings(name+" · black", [section(end,*row) for row in cap_rows],
                         self.housing, black)
            round_plan_ends(part,self.w,self.l,self.r,bevel)
            part.data.set_sharp_from_angle(angle=.52)
            if end == -1:
                endcap = part
        for p in self.body.data.polygons:
            if abs(p.normal.y)>.99995 or abs(p.normal.z)>.99995:
                p.use_smooth=False

        center=(0,-self.l/2,-self.depth/2)
        side=(0,-1,0)
        vertical=(0,0,1)
        window=center
        self.bore(endcap,"Connector opening",window,8.94,3.04,1.32,
                  depth=3.24,lip=.082,normal=side,up=vertical)
        led=(-8.05,window[1],window[2])
        self.bore(endcap,"Status lens seat",led,.80,.80,.40,depth=.66,lip=.027,normal=side,up=vertical)
        ww=[(8.85,2.99,1.30,-2.90),(8.85,2.99,1.30,-.59),(8.74,2.89,1.25,-.51),
            (8.40,2.60,1.16,-.51),(8.40,2.60,1.16,-2.90)]
        shell=rings("USB-C · drawn metal sleeve",
                    [[(x,y,z) for x,y in outline(a,b,c,30)] for a,b,c,z in ww],
                    self.details,material("Connector · darkened sleeve","#38383a",.55,.38),closed_profile=True)
        place(shell,window,side,vertical)
        tongue=rings("USB-C · insulator tongue",planar_layers(outline(6.55,.66,.30),
                     [(.91,-2.95),(1.,-2.76),(1.,-1.24),(.95,-1.03)]),
                     self.details,self.rubber)
        place(tongue,window,side,vertical)
        contact_mat=material("Connector · contacts","#b29658",.74,.30)
        for sign in [-1,1]:
            for i in range(12):
                contact=rings(f"USB-C · contact {sign:+d}.{i+1:02d}",
                              planar_layers(outline(.18,.77,.07,5),[(1.,-.012),(1.,.012)]),
                              self.details,contact_mat)
                contact.location=((i-5.5)*.5,window[1]+1.89,window[2]+sign*.325)
        lens=cap("Charge indicator · diffuser",self.details,material("Light pipe · opal","#c9c8c4",.08,.24),
                 circle(.378),-.045,dish=-.025,underside=-.56)
        place(lens,led,side,vertical)

    def housing_basic(self):
        """Silver front moulding and a full-length removable AAA cover."""
        half_l, half_w = self.l/2, self.w/2

        def section(y, part, dx=0., dz=0.):
            # The full-length cover arches across the two AAA cells. The same
            # section reaches the cap, as on the photographed straight flanks.
            bottom = -self.depth + dz
            top = -dz
            seam = bottom*.47
            width = half_w-dx
            sag = 1.12
            front_r = 3.70-dx*.35
            back_r = 4.60-dx*.40
            arc = [j*math.pi/72 for j in range(37)]
            gap = 0. if part=="end" else .045
            upper = [(width-front_r+front_r*math.sin(a),
                      top+(seam+gap-top)*(1-math.cos(a))) for a in arc]
            # Order from the left seam, over the front, to the right seam.
            front = [(-x,z) for x,z in reversed(upper)] + upper
            lower = [(width-back_r+back_r*math.cos(a),
                      seam-gap+(bottom+sag-seam+gap)*math.sin(a)) for a in arc]
            across = []
            for j in range(1,64):
                frac=1-j/32
                across.append((frac*(width-back_r),bottom+sag*(1-math.cos(math.pi*frac))/2))
            rear = lower + across + [(-x,z) for x,z in reversed(lower)]
            if part == "end":
                curve = front+rear[1:-1]
            else:
                curve = front if part=="front" else rear
            return [(x,y,z) for x,z in curve]

        # The shell halves soften very slightly at the transverse cap joint.
        shoulder=[(.76,.032,.022),(.87,0.,0.)]
        shoulder.extend((s,0.,0.) for s in (1.1,1.7,2.5,3.5,5.,6.,7.2))
        ys=[(-half_l+s,dx,dz) for s,dx,dz in shoulder]+[(0.,0.,0.)]
        ys.extend((half_l-s,dx,dz) for s,dx,dz in reversed(shoulder))
        self.body=rings("Body",[section(y,"front",dx,dz) for y,dx,dz in ys],self.housing,self.shell)
        self.rear=rings("Battery door · full-length AAA cover",
                        [section(y,"rear",dx,dz) for y,dx,dz in ys],self.housing,self.shell)
        joint=[]
        for y,_,_ in ys:
            z=-self.depth*.47
            joint.append([(x,y,z+h) for x,h in ((-half_w+.10,.044),(half_w-.10,.044),
                                                  (half_w-.10,-.044),(-half_w+.10,-.044))])
        lining=rings("Side joint · dark return",joint,self.housing,self.shadow)
        black=material("End caps · textured black","#252526",.022,.53,.017)
        black.node_tree.nodes["Principled BSDF"].inputs["Specular IOR Level"].default_value=.28
        profile=[(0.,.44,.34),(.05,.27,.22),(.14,.14,.115),(.26,.058,.043),
                 (.40,.018,.012),(.54,0.,0.),(.65,0.,0.),(.76,.032,.022)]
        bevel=[(s,dx) for s,dx,_ in profile[:6]]
        for part in (self.body,self.rear,lining):
            round_plan_ends(part,self.w,self.l,self.r,bevel)
            part.data.set_sharp_from_angle(angle=.62)
        for end,name in ((-1,"Bottom end cap"),(1,"Top end cap")):
            layers=[section(end*(half_l-s),"end",dx,dz) for s,dx,dz in profile]
            part=rings(name+" · black",layers,self.housing,black)
            round_plan_ends(part,self.w,self.l,self.r,bevel)
            part.data.set_sharp_from_angle(angle=.55)
            if end==1:
                self.bore(part,"Upper edge aperture",(0,half_l,-.69),1.88,.34,.17,
                          depth=.56,lip=.032,normal=(0,1,0),up=(0,0,1))
        # The small opening on the reverse is visible just behind the end plate.
        bpy.context.view_layer.update()
        pos,normal=bottom_hit(self.rear,11.7,half_l-2.65)
        self.bore(self.rear,"Rear pinhole",pos,.68,.68,.34,depth=.52,lip=.034,normal=normal)
        self.rear.data.set_sharp_from_angle(angle=.55)

    def plan_loop(self, inset_x, inset_y):
        radius=self.w/2
        medial=self.l/2-radius
        # Constant station count at each depth so edges follow the sweep.
        stations=[]
        n=96
        for i in range(n+1):
            a=math.pi*i/n
            stations.append((math.cos(a),math.sin(a),1.))
        strips=2*math.ceil(medial/.80)
        stations.extend([(-1.,0.,1.-2*i/strips) for i in range(1,strips)])
        for i in range(n+1):
            a=math.pi*(1+i/n)
            stations.append((math.cos(a),math.sin(a),-1.))
        stations.extend([(1.,0.,-1.+2*i/strips) for i in range(1,strips)])
        return [((radius-inset_x)*nx,medial*sy+(radius-inset_y)*ny,medial*sy) for nx,ny,sy in stations]

    def housing_moulded(self):
        upper=[(1.05,1.05,0.),(.80,.80,-.035),(.56,.56,-.13),(.32,.32,-.34),
               (.14,.14,-.62),(.036,.036,-.94),(0,0,-1.24),(0,0,-2.26),
               (.022,.022,-2.32),(.09,.09,-2.38)]
        self.body=rings("Body",[[(x,y,z) for x,y,_ in self.plan_loop(dx,dy)] for dx,dy,z in upper],
                        self.housing,self.shell)
        start=-2.46
        layers=[]
        stations=self.plan_loop(0,0)
        for i in range(74):
            theta=(math.pi/2)*i/73
            c,s=math.cos(theta),math.sin(theta)
            row=[]
            for ox,oy,spine in stations:
                x=(1.-.0025)*ox*c
                y=spine+(oy-spine)*c
                travel=min(1.,max(0.,(abs(y)-2.)/(self.l/2-2.)))
                taper=(.42 if self.chromecast else .38) * travel**1.85
                belly=-self.depth+(self.depth+start)*taper
                z=start+(belly-start)*s
                if self.streamer:
                    yr=self.l/2-73.
                    rr=(x*x+(y-yr)**2)/4.6**2
                    if rr<1.:
                        z+=1.13*(1.-rr)**2
                row.append((x,y,z))
            layers.append(row)
        n=len(stations)
        verts=[p for row in layers for p in row]
        faces=[tuple(reversed(range(n)))]
        for j in range(len(layers)-1):
            for i in range(n):
                k=(i+1)%n
                faces.append((j*n+i,j*n+k,(j+1)*n+k,(j+1)*n+i))
        self.rear=solid("Rear moulding",verts,faces,self.housing,self.rear_finish,flat=[0],merge=True)
        gasket=rings("Perimeter · recessed joint",
                     [[(x,y,z) for x,y,_ in self.plan_loop(.23,.23)] for z in (-2.70,-2.18)],
                     self.housing,material("Joint · tinted polymer","#817d75" if self.streamer else "#94979b",.08,.50))
        if self.chromecast:
            first,last=self.spec["sideButtons"]
            extent=last["yMm"]+last["hMm"]-first["yMm"]
            cy=self.l/2-first["yMm"]-extent/2
            for host in (self.body,self.rear,gasket):
                self.bore(host,"Side rocker seat",(self.w/2,cy,-2.55),
                          3.51,extent+.32,1.755,depth=1.48,lip=.075,normal=(1,0,0))
        seam=self.l/2-(52. if self.chromecast else 60.)
        bow=(lambda x: 1.90*(1-(x/(self.w/2))**2)) if self.chromecast else None
        front=bisect_copy(self.rear,"Rear · fixed upper housing",1,seam+.065,True,bow)
        door=bisect_copy(self.rear,"Battery door · slide cover",1,seam-.065,False,bow)
        # The deep return inside the joint prevents seeing through the casing.
        upper=bisect_copy(self.rear,"Joint stock",1,seam-1.7,True,bow)
        core=bisect_copy(upper,"Battery joint · internal return",1,seam+1.7,False,bow)
        remove(upper)
        for v in core.data.vertices:
            v.co.x *= .979
            v.co.z = -2.46 + (v.co.z+2.46)*.974
        remove(self.rear)
        self.rear=front
        self.back_features(front,door)
        bpy.context.view_layer.update()

    def back_features(self,front,door):
        # Follow the local tangent of the curved back, including the nose IR lens.
        bpy.context.view_layer.update()
        if self.streamer:
            pos,normal=bottom_hit(front,0,self.l/2-25.8)
            self.bore(front,"Finder speaker mouth",pos,4.4,1.6,.77,depth=1.12,lip=.12,normal=normal)
            base=rings("Finder speaker · acoustic cloth",
                       planar_layers(outline(4.32,1.53,.74),[(1.,-1.05),(1.,-.48)]),
                       self.details,material("Speaker · black scrim","#202121",.04,.69,.041))
            place(base,pos,normal)
        else:
            pos,normal=bottom_hit(door,0,-self.l*.26)
            # Conform the G to the actual curved die surface, facing rearwards.
            def on_back(x,y):
                surf,_=bottom_hit(door,-x,pos.y+y)
                return pos.z-surf.z+.006
            logo=Printer("Rear · moulded G",self.legends,
                         material("Back mark · snow","#c5c7c8",.03,.48),2.05,on_back)
            icon(logo,"g")
            mark=logo.object(door)
            place(mark,pos,(0,0,-1))
        pos,normal=bottom_hit(front,0,self.l/2-1.25)
        self.bore(front,"Infrared lens seat",pos,4.90,2.35,1.13,depth=1.1,lip=.085,normal=normal)
        window=cap("Infrared · smoked window",self.details,
                   material("IR window · smoked resin","#28242a",.20,.18),outline(4.82,2.27,1.11),
                   .015,dish=-.055,underside=-.71)
        place(window,pos,normal)
        # Decouple the steep walls of the acoustic and IR openings from the
        # continuous moulded curvature under grazing studio light.
        front.data.set_sharp_from_angle(angle=.22)

    def buttons(self):
        data=self.spec["dpad"]
        x,y=self.xy(data["cx"],data["cy"])
        outer,inner=data["outerR"],data["innerR"]
        self.bore(self.body,"Navigator socket",(x,y,0),2*outer+.30,2*outer+.30,outer+.15,depth=1.05)
        if not self.google:
            seat=rings("Navigator · dark seating membrane",
                       planar_layers(circle(outer+.07,192),
                                     [(.997,-1.045),(1.,-1.015),(1.,-.78),(.998,-.75)]),
                       self.details,self.rubber)
            seat.location=(x,y,0.)
        navmat=material("Navigation · ring",self.spec["dpadFill"],.035,.47 if self.google else .52,.009)
        self.directions(x,y,inner,outer,navmat)
        okmat=material("Navigation · select",self.spec["dpadOkFill"],.035,.49,.010)
        okrad=data["okR"]
        if self.google:
            ok=cap("Key_ok",self.keys,okmat,circle(okrad),.66,dish=.19)
        else:
            face=[(.975,-.59),(1.,-.42),(1.,.46),(.997,.55),(.990,.602),
                  (.979,.622),(.956,.625),(.78,.614),(.50,.603),(.20,.598),(.03,.597)]
            ok=rings("Key_ok",planar_layers(circle(okrad,192),face),self.keys,okmat)
        ok.location=(x,y,0)
        seat_z=-.23 if self.chromecast else -.20
        if self.google:
            cy=next(k["cy"] for k in self.spec["keys"] if k["id"]=="power")
            total=(14.0+8.75) if self.chromecast else (14.8+8.75)
            pocket=[(-.22,seat_z),(-.10,seat_z+.006),(0.,seat_z*.86),(.16,seat_z*.43),
                    (.32,seat_z*.11),(.44,-.004),(.51,0.),(.51,2.)]
            cutter=rings("Lower controls · shared depression",
                         [[(x,y,z) for x,y in outline(total+2*d,8.75+2*d,4.375+d,36)]
                          for d,z in pocket],self.details,None)
            cutter.location.y=self.l/2-cy
            cut(self.body,cutter)
        for data in self.spec["keys"]:
            key=data["id"]
            mat=material("Button · "+data["fill"][1:].upper(),data["fill"],
                         .67 if self.pro and key in ("power","voice") else .035,
                         .30 if self.pro and key in ("power","voice") else .43,.014)
            pigment=material("Print · "+data["textFill"][1:].upper(),data["textFill"],.025,.46)
            if key=="vol":
                self.volume(data,mat,pigment)
                continue
            r=data["r"]
            x,y=self.xy(data["cx"],data["cy"])
            base=seat_z if key in ("power","inputSource","star") and self.google else 0.
            self.bore(self.body,"Key socket · "+key,(x,y,base),2*r+.22,2*r+.22,r+.11,depth=.84)
            if not self.google and key in ("back", "home", "menu", "tv"):
                button = dished_key("Key_"+key, self.keys, mat, r, .67)
                button.location = (x, y, base)
                print_dished_icon(key, button, self.legends, pigment, 1.47)
                continue
            height=.67 if r>5. else .64
            if self.google and key in ("voice","home","back","mute","youtube","netflix"):
                height=.77
            dish=.075 if self.google else .125
            if not self.google and key in ("power","voice"):
                height,dish=(.70,-.045) if self.pro else (.62,-.024)
            btn=cap("Key_"+key,self.keys,mat,circle(r),height,dish=dish)
            btn.location=(x,y,base)
            def surface(u,v):
                f=min(1.,(u*u+v*v)/((r*.918)**2))
                return height-dish*(1-f)**2+.012
            if key in ("youtube","netflix"):
                width=r*(1.29 if self.chromecast else 1.18)
                wordmark(key,btn,self.legends,pigment,width,width/(3.59 if key=="youtube" else 4.34),surface)
            else:
                factor=(1.36 if self.google else 1.47) if r>4.7 else (1.10 if self.google else 1.43)
                if self.chromecast and key in ("voice","mute"):
                    factor=1.64 if key=="voice" else 1.50
                p=Printer("Silk · "+key,self.legends,pigment,factor,surface)
                icon(p,"assistant" if key=="voice" and self.chromecast else key,self.google)
                p.object(btn)
                if self.streamer and key=="voice":
                    # A moulded locator below the microphone symbol, with a
                    # round crest high enough to feel and to cast a small shadow.
                    rib=[(2.96,.65,.67),(3.04,.72,.76),(3.04,.72,.835),
                         (3.00,.68,.91),(2.92,.60,.976),(2.78,.46,1.015),(2.56,.24,1.03)]
                    bar=rings("Microphone key · tactile ridge",
                              [[(u,v,z) for u,v in outline(w,h,h/2,24)] for w,h,z in rib],
                              self.details,mat)
                    bar.location=(x,y-3.08,0.)
                    cut(btn,bar,"UNION")
        if self.google:
            self.microphone(cy,seat_z)
        else:
            brand=material("Case print · warm graphite","#373638",.21,.42)
            for mark,frac,width,aspect in [("nfc",.745,self.w*.081,1.),("xiaomi",.923,self.w*.347,6.18)]:
                print_obj=wordmark(mark,self.body,self.legends,brand,width,width/aspect,lambda x,y:.006)
                print_obj.location.y=self.l*(.5-frac)
        if self.chromecast:
            self.side_switches()

    def directions(self,x,y,inner,outer,mat):
        d=outer-inner
        if self.google:
            profile=[(inner+.07,-.58),(outer-.12,-.58),(outer,-.43),(outer,.40),
                     (outer-.045,.57),(outer-.14,.70),(outer-.27,.776),(outer-.42,.802),
                     (outer-.60,.804),(inner+d*.73,.75),(inner+d*.43,.656),
                     (inner+.48,.591),(inner+.22,.574),(inner+.07,.52),(inner,.38),(inner,-.44)]
        else:
            # The four index marks sit on a nearly level annulus with a narrow
            # rolled edge. The centre key meets that surface along a thin joint.
            profile=[(inner+.07,-.58),(outer-.12,-.58),(outer,-.43),(outer,.47),
                     (outer-.035,.58),(outer-.10,.667),(outer-.20,.717),(outer-.32,.731),
                     (outer-.56,.735),(outer-1.12,.735),(inner+d*.56,.714),
                     (inner+.50,.686),(inner+.23,.682),(inner+.085,.646),(inner,.53),(inner,-.44)]
        for key,ang in [("right",0),("up",90),("left",180),("down",270)]:
            n=64
            layers=[]
            for i in range(n+1):
                angle=math.radians(ang-45+90*i/n)
                layers.append([(r*math.cos(angle),r*math.sin(angle),h) for r,h in profile])
            obj=rings("Key_"+key,layers,self.keys,mat)
            obj.location=(x,y,0)
            if not self.google:
                edge=material("Navigation · polished mould edge",self.spec["dpadFill"],.06,.225)
                obj.data.materials.append(edge)
                for p in obj.data.polygons:
                    if math.hypot(p.center.x,p.center.y)>outer-.18 and p.center.z>.45 and p.normal.z>.08:
                        p.material_index=1
                # The radial indices are recessed into the ring, with a closed
                # floor and a small roundover at each opening.
                a=math.radians(ang)
                rr=outer-.89
                tool=socket(self.details,"Index recess",.56,.27,.135,.18,.025,n=20)
                tool.location=(x+rr*math.cos(a),y+rr*math.sin(a),.735)
                tool.rotation_euler[2]=a
                cut(obj,tool)

    def volume(self,data,mat,pigment):
        w,h,r=data["w"],data["h"],data["rx"]
        x,y=self.xy(data["x"]+w/2,data["y"]+h/2)
        self.bore(self.body,"Rocker well",(x,y,0),w+.27,h+.27,r+.135,depth=.99)
        if not self.google:
            for key, direction in (("volUp", 1), ("volDown", -1)):
                dy = direction*(h/2-r)
                button = dished_key("Key_"+key, self.keys, mat, r, self.relief, bridge_y=-dy)
                button.location = (x, y+dy, 0)
                print_dished_icon(key, button, self.legends, pigment, 1.52)
            return
        # The Porcelain rocker has one continuous face. Parallel inset outlines
        # give its straight sides and round ends the same moulded edge radius.
        profile=[(.18,-.64),(.045,-.53),(0.,-.36),(0.,.30),(.025,.48),(.087,.635),
                 (.18,.745),(.32,.806),(.49,.830),(.80,.837),(1.45,.837)]
        rocker=rings("Rocker master",
                     [[(u,v,z) for u,v in outline(w-2*d,h-2*d,r-d,48)] for d,z in profile],
                     self.keys,mat)
        for key,positive in [("volUp",True),("volDown",False)]:
            btn=bisect_copy(rocker,"Key_"+key,1,0.,positive)
            dy=(1 if positive else -1)*(h/2-r)
            for v in btn.data.vertices:
                if abs(v.co.y)<1e-5 and v.co.z<0.:
                    v.co.y+=(1 if positive else -1)*(-v.co.z)*.045
                v.co.y-=dy
            btn.location=(x,y+dy,0)
            p=Printer("Silk · "+key,self.legends,pigment,1.68,lambda u,v:.839)
            icon(p,key,self.google)
            p.object(btn)
        remove(rocker)

    def microphone(self,cy,seat_z):
        y=self.l/2-cy
        self.bore(self.body,"Microphone mouth",(0,y,seat_z),1.61,.62,.31,depth=.65,lip=.055)
        grille=rings("Microphone · acoustic mesh",planar_layers(outline(1.55,.56,.28),
                     [(1.,-.64),(1.,-.32)]),self.details,self.rubber)
        grille.location=(0,y,seat_z)
        # Unlit light pipe is nearly invisible on the original front panel.
        lx=self.l/2-(105.3 if self.chromecast else 116.6)
        self.bore(self.body,"Indicator seat",(0,lx,0),1.35,1.35,.675,depth=.45,lip=.018)
        lens=rings("Status · unlit light pipe",planar_layers(circle(.660,64),
                   [(1.,-.44),(1.,-.015),(.98,-.006)]),self.details,
                   material("Status · body-tinted light pipe",self.spec["bodyFill"],.045,.38))
        lens.location.y=lx

    def side_switches(self):
        # The two presses share a slot. Their outside ends follow the round
        # pocket and the facing ends have short, nearly square shoulders.
        first,last=self.spec["sideButtons"]
        start=first["yMm"]+first["hMm"]
        gap=last["yMm"]-start
        bridge=rings("Side rocker · centre saddle",
                     planar_layers(outline(3.36,gap+.12,.20,20),
                                   [(.95,-1.44),(1.,-1.35),(1.,-.16),(.95,-.095)]),
                     self.housing,self.shell)
        place(bridge,(self.w/2,self.l/2-start-gap/2,-2.55),(1,0,0))
        for data in self.spec["sideButtons"]:
            length=data["hMm"]
            yy=self.l/2-data["yMm"]-length/2
            zmax=data["protrudeMm"]
            perimeter=[]
            for sx,sy,a in ((1,1,0),(-1,1,90),(-1,-1,180),(1,-1,270)):
                r=1.56 if (sy==1)==(data["id"]=="volUp") else .30
                cx,cy=sx*(1.60-r),sy*(length/2-r)
                for j in range(29):
                    angle=math.radians(a+90*j/28)
                    perimeter.append((cx+r*math.cos(angle),cy+r*math.sin(angle)))
            switch=rings("Key_"+data["id"],planar_layers(perimeter,
                         [(.97,-.56),(1.,-.41),(1.,.38),(.987,.60),(.952,.77),
                          (.886,.87),(.77,zmax)]),
                         self.keys,material("Side rocker · Snow","#e4e5e8",.04,.38,.013))
            place(switch,(self.w/2,yy,-2.55),(1,0,0))

    def studio_setup(self):
        scene=bpy.context.scene
        scene.name=self.code
        scene.unit_settings.system="METRIC"
        scene.unit_settings.scale_length=.001
        scene.unit_settings.length_unit="MILLIMETERS"
        scene["model_id"]=self.spec["id"]
        scene["model_code"]=self.code
        scene["nominal_LWT_mm"]=[self.l,self.w,self.t]
        scene["artwork_points"]=[180,480]
        scene["artwork_yaw_deg"]=6. if self.chromecast else 0.
        scene["geometry_reference"]="dimensions.json; orthographic-3view.svg; photos/"
        scene.world=bpy.data.worlds.new("Studio · neutral wrap")
        scene.world.use_nodes=True
        scene.world.node_tree.nodes["Background"].inputs["Color"].default_value=(.90,.93,1.,1.)
        scene.world.node_tree.nodes["Background"].inputs["Strength"].default_value=.28
        for name,vec in [("Camera_Artwork",(math.sin(math.radians(scene["artwork_yaw_deg"])),0,
                                           math.cos(math.radians(scene["artwork_yaw_deg"])))),
                         ("Camera_Front",(0,0,1)),("Camera_Back",(0,0,-1)),
                         ("Camera_Right",(1,0,0)),("Camera_Bottom",(0,-1,0)),("Camera_Top",(0,1,0)),
                         ("Camera_Rear",(.34,-.14,-1)),
                         ("Camera_ThreeQuarter",(.63,-.32,1)),("Camera_End",(.31,-1,.40))]:
            camera=bpy.data.cameras.new(name)
            obj=bpy.data.objects.new(name,camera)
            self.studio.objects.link(obj)
            camera.type="ORTHO"
            camera.ortho_scale=self.l*480/448
            camera.clip_end=1200
            camera.lens=60
            camera.display_size=7
            normal=Vector(vec).normalized()
            target=Vector((0,0,-self.depth/2))
            obj.location=target+normal*340
            obj.rotation_mode="QUATERNION"
            obj.rotation_quaternion=frame(normal,(0,0,1) if name in ("Camera_Bottom","Camera_Top") else (0,1,0))
            if name=="Camera_Artwork":
                scene.camera=obj
        detail_camera(scene,self.studio)
        if not self.google:
            end_bounce(scene,self.studio)
        for name,pos,target,size,power,color in [
            ("Key softbox",(-76,51,112),(0,8,-3),(76,134),310000,(1.,.953,.907)),
            ("Fill strip",(66,-18,76),(0,-4,-3),(32,152),61360,(.889,.936,1.)),
            ("Top strip",(-7,98,55),(0,28,-4),(66,24),58590,(1.,1.,1.)),
            ("Edge strip",(45,-49,-39),(0,-10,-6),(34,112),118000,(.85,.915,1.)),
            ("Rear softbox",(-56,23,-106),(0,1,-6),(64,130),226000,(1.,.956,.891))]:
            data=bpy.data.lights.new(name,"AREA")
            data.shape="RECTANGLE"
            data.size,data.size_y=size
            data.energy=power
            data["light_watts"]=float(power)
            data.color=color
            obj=bpy.data.objects.new(name,data)
            self.studio.objects.link(obj)
            obj.location=pos
            obj.rotation_euler=(Vector(target)-Vector(pos)).to_track_quat("-Z","Y").to_euler()
        if not self.google:
            key_face_light(scene, self.studio)
        scene.render.engine="CYCLES"
        scene.cycles.samples=160
        scene.cycles.use_denoising=True
        scene.cycles.adaptive_threshold=.012
        scene.cycles.seed=41
        scene.cycles.transparent_max_bounces=4
        scene.cycles.max_bounces=5
        scene.render.film_transparent=True
        scene.render.resolution_x,scene.render.resolution_y=540,1440
        scene.render.resolution_percentage=100
        scene.render.image_settings.file_format="PNG"
        scene.render.image_settings.color_mode="RGBA"
        scene.render.image_settings.color_depth="8"
        scene.render.image_settings.compression=35
        scene.view_settings.view_transform="Khronos PBR Neutral"
        scene.view_settings.exposure=-.75
        scene.render.filepath="//"+self.code+"-render.png"
        for screen in bpy.data.screens:
            for area in screen.areas:
                if area.type=="VIEW_3D":
                    space=area.spaces.active
                    space.overlay.show_overlays=False
                    space.clip_end=1600
                    space.region_3d.view_rotation=frame((.21,-.10,1))
                    space.region_3d.view_distance=self.l*1.66
                    space.region_3d.view_location=(0,0,-self.depth/2)
                    space.region_3d.view_perspective="ORTHO"
                    space.shading.color_type="MATERIAL"
                    space.shading.light="STUDIO"
                    space.shading.show_shadows=True
                    space.shading.show_cavity=True
                    space.shading.cavity_type="WORLD"

    def build(self):
        if self.pro:
            self.housing_pro()
        elif self.google:
            self.housing_moulded()
        else:
            self.housing_basic()
        self.buttons()
        if not self.google:
            # Keep neighbouring fillet normals out of the planar faces after
            # machining the key wells, USB socket and end apertures.
            for obj in self.housing.objects:
                if obj.name.startswith(("Top end cap","Bottom end cap")):
                    for face in obj.data.polygons:
                        if abs(face.normal.y)>.99999 and abs(face.center.y)>self.l/2-.012:
                            face.use_smooth=False
                elif obj==self.body:
                    for face in obj.data.polygons:
                        if face.normal.z>.999999 and abs(face.center.z)<.001:
                            face.use_smooth=False
        self.studio_setup()
        self.asset_hierarchy()
        for obj in self.keys.objects:
            obj["remote_key"]=obj.name.removeprefix("Key_")
            obj["press_axis_local"]=[0.,0.,-1.]
        bpy.context.view_layer.update()
        bpy.context.view_layer.objects.active=self.body
        self.body.select_set(True)
        return self


def build(folder, destination=None):
    if not bpy.app.background:
        raise RuntimeError("Build in an isolated background Blender process.")
    # Only the background factory file is cleared. No open user scene is modified.
    bpy.ops.wm.read_factory_settings(use_empty=True)
    material.cache_clear()
    model=Remote(folder).build()
    destination=Path(destination or model.folder / (model.code+".blend"))
    bpy.context.preferences.filepaths.save_version=0
    bpy.ops.wm.save_as_mainfile(filepath=str(destination.resolve()),compress=True)
    return {"file":str(destination),"keys":len(model.keys.objects),"objects":len(bpy.data.objects)}


if __name__=="__main__":
    args=sys.argv[sys.argv.index("--")+1:]
    build(*args)
