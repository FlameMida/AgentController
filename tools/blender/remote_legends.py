"""Self-contained solid pad-print artwork. All positions are on the cap itself."""
import json
import math
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector

from remote_geometry import circle, outline, solid


def arc(cx, cy, r, start, end, steps=36):
    return [(cx+r*math.cos(math.radians(start+(end-start)*i/steps)),
             cy+r*math.sin(math.radians(start+(end-start)*i/steps))) for i in range(steps+1)]


class Printer:
    def __init__(self, name, group, mat, scale=1., surface=None):
        self.name, self.group, self.mat = name, group, mat
        self.scale = scale
        self.surface = surface or (lambda x,y: 0.)
        self.vertices, self.faces = [], []

    def shape(self, points):
        n, offset = len(points), len(self.vertices)
        for dz in (0., .009):
            for x,y in points:
                u,v = self.scale*x, self.scale*y
                self.vertices.append((u,v,self.surface(u,v)+dz))
        self.faces.extend([tuple(offset+i for i in reversed(range(n))),
                           tuple(offset+n+i for i in range(n))])
        for i in range(n):
            j=(i+1)%n
            self.faces.append((offset+i,offset+j,offset+n+j,offset+n+i))

    def dot(self,x,y,r):
        self.shape([(x+a,y+b) for a,b in circle(r,36)])

    def stroke(self,points,width=.16,closed=False):
        if closed:
            # A closed ribbon with a real opening, including its inside wall.
            outer,inner=self.offsets(points,width,True)
            n, first=len(outer),len(self.vertices)
            for dz in (0., .009):
                for line in (outer,inner):
                    for x,y in line:
                        u,v=x*self.scale,y*self.scale
                        self.vertices.append((u,v,self.surface(u,v)+dz))
            for i in range(n):
                j=(i+1)%n
                for a,b,c,d in [(i,j,n+j,n+i),(2*n+i,3*n+i,3*n+j,2*n+j),
                                (i,2*n+i,2*n+j,j),(n+i,n+j,3*n+j,3*n+i)]:
                    self.faces.append((a+first,b+first,c+first,d+first))
            return
        left,right=self.offsets(points,width,False)
        direction=lambda p,q: math.degrees(math.atan2(q[1]-p[1],q[0]-p[0]))
        a=direction(points[-2],points[-1])
        b=direction(points[0],points[1])
        end=arc(*points[-1],width/2,a+90,a-90,12)[1:-1]
        start=arc(*points[0],width/2,b-90,b-270,12)[1:-1]
        self.shape(left+end+list(reversed(right))+start)

    @staticmethod
    def offsets(points,width,closed):
        pts=[Vector((x,y)) for x,y in points]
        normals=[]
        for a,b in zip(pts, pts[1:]+([pts[0]] if closed else [])):
            v=(b-a).normalized()
            normals.append(Vector((-v.y,v.x)))
        left,right=[],[]
        for i,p in enumerate(pts):
            before=normals[(i-1)%len(normals)] if closed or i else normals[0]
            after=normals[i%len(normals)] if closed or i<len(pts)-1 else normals[-1]
            n=(before+after).normalized()
            delta=n*(width/2 / max(.42,n.dot(after)))
            left.append(tuple(p+delta))
            right.append(tuple(p-delta))
        return left,right

    def object(self,parent,xy=(0.,0.,0.)):
        obj=solid(self.name,self.vertices,self.faces,self.group,self.mat)
        # Flat ink (including the edges) avoids metallic glints in the silk screen.
        for p in obj.data.polygons:
            p.use_smooth=False
        obj.parent=parent
        obj.location=xy
        return obj


def icon(p, key, google=False):
    s, fill = p.stroke,p.shape
    if key=="power":
        s(arc(0,-.09,.80,126,414),.21)
        s([(0,1.02),(0,.02)],.22)
    elif key=="voice":
        if google:
            fill([(x,y+.25) for x,y in outline(.66,1.48,.33,12)])
            s(arc(0,-.08,.65,180,360),.16)
            s([(0,-.71),(0,-1.00)],.17)
        else:
            s([(x,y+.14) for x,y in outline(.94,1.55,.47,12)],.16,True)
            s([(-.86,.05)]+arc(0,-.10,.86,180,360)+[(.86,.05)],.16)
    elif key=="assistant":
        for x,y,r in [(-.43,.27,.52),(.49,-.62,.30),(.53,.12,.245),(.93,.56,.14)]:
            p.dot(x,y,r)
    elif key=="back":
        if google:
            s([(-.08,.79),(-.90,0),(-.08,-.79)],.27)
            s([(-.78,0),(.92,0)],.27)
        else:
            s([(.30,.89),(-.56,0),(.30,-.89)],.165)
    elif key=="home":
        if google:
            fill([(-.78,-.81),(-.78,.20),(0,.91),(.78,.20),(.78,-.81),
                  (.19,-.81),(.19,-.22),(-.19,-.22),(-.19,-.81)])
        else:
            s([(-.72,-.75),(-.72,.24),(0,.89),(.72,.24),(.72,-.75)],.16,True)
    elif key=="menu":
        for y in (-.60,0,.60):
            s([(-.86,y),(.86,y)],.16)
    elif key=="tv":
        s(outline(2.28,1.62,.32,10),.14,True)
        s([(-.64,.32),(-.09,.32)],.12)
        s([(-.365,.32),(-.365,-.33)],.12)
        s([(.06,.32),(.34,-.32),(.62,.32)],.12)
    elif key in ("volUp","volDown"):
        s([(-.78,0),(.78,0)],.16)
        if key=="volUp":
            s([(0,-.78),(0,.78)],.16)
    elif key=="mute":
        fill([(-1.,.24),(-.62,.24),(-.10,.72),(-.10,-.72),(-.62,-.24),(-1.,-.24)])
        s([(.23,.29),(.86,-.30)],.20)
        s([(.23,-.30),(.86,.29)],.20)
    elif key=="inputSource":
        s([(-.80,.66),(.82,.66),(.82,-.68),(-.80,-.68)],.20)
        s([(-1,0),(.24,0)],.20)
        s([(-.08,.35),(.27,0),(-.08,-.35)],.20)
    elif key=="star":
        fill([(r*math.cos(math.pi/2+i*math.pi/5),r*math.sin(math.pi/2+i*math.pi/5))
              for i,r in enumerate([.98,.43]*5)])
    elif key=="g":
        s(arc(0,0,.80,43,349,62),.34)
        fill([(.04,.14),(.96,.14),(.96,-.09),(.83,-.39),(.60,-.29),(.64,-.10),(.04,-.10)])
    else:
        raise ValueError(key)


def print_dished_icon(key, button, group, mat, scale):
    """Lay thin ink on the actual curved mesh, including long straight strokes."""
    printer = Printer("Silk · "+key, group, mat, scale)
    icon(printer, key)
    mark = printer.object(button)
    bm = bmesh.new()
    bm.from_mesh(mark.data)
    bmesh.ops.triangulate(bm, faces=list(bm.faces))
    for axis in (0, 1):
        bounds = [v.co[axis] for v in bm.verts]
        spacing = .32
        for step in range(math.floor(min(bounds)/spacing)+1, math.ceil(max(bounds)/spacing)):
            normal = Vector((0., 0., 0.))
            normal[axis] = 1.
            bmesh.ops.bisect_plane(bm, geom=list(bm.verts)+list(bm.edges)+list(bm.faces),
                                   plane_co=normal*(step*spacing), plane_no=normal, dist=1e-7)
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts)>3])
    down = Vector((0., 0., -1.))
    for v in bm.verts:
        hit, point, _, _ = button.ray_cast(Vector((v.co.x, v.co.y, 3.)), down)
        if not hit:
            bm.free()
            raise ValueError("Legend outside press face on "+button.name)
        v.co.z += point.z + .002
    bm.to_mesh(mark.data)
    bm.free()
    mark.data.update()


def wordmark(key, parent, group, mat, width, height, surface):
    # Normalised contours from the supplied, rectified product photographs.
    # Outer loops and counters retain opposite windings in a single filled curve.
    contours=json.loads(Path(__file__).with_name("print_outlines.json").read_text())[key]
    curve=bpy.data.curves.new("Print master · "+key,"CURVE")
    curve.dimensions="2D"
    curve.fill_mode="BOTH"
    curve.extrude=.004
    for loop in contours:
        spline=curve.splines.new("POLY")
        spline.points.add(len(loop)-1)
        for point,(x,y) in zip(spline.points,loop):
            point.co=(x*width,y*height,0,1)
        spline.use_cyclic_u=True
    source=bpy.data.objects.new("Print master",curve)
    group.objects.link(source)
    deps=bpy.context.evaluated_depsgraph_get()
    mesh=bpy.data.meshes.new_from_object(source.evaluated_get(deps))
    bpy.data.objects.remove(source,do_unlink=True)
    bpy.data.curves.remove(curve)
    for vert in mesh.vertices:
        vert.co.z+=surface(vert.co.x,vert.co.y)+.005
    # Curve conversion splits cap and side vertices at their shading seams.
    bm=bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.remove_doubles(bm,verts=list(bm.verts),dist=.00003)
    bmesh.ops.recalc_face_normals(bm,faces=list(bm.faces))
    bm.to_mesh(mesh)
    bm.free()
    mesh.name="Print · "+key
    result=bpy.data.objects.new(mesh.name,mesh)
    group.objects.link(result)
    mesh.materials.append(mat)
    result.parent=parent
    return result
