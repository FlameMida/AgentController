"""Render the light/dark artwork and project key geometry into a shared point canvas.

blender -b model.blend -P tools/blender/export_remote.py -- OUTPUT_DIRECTORY
"""
import json
import math
import os
import sys
from collections import defaultdict
from pathlib import Path

import bpy
from mathutils import Vector


def area(ring):
    return .5*sum(a[0]*b[1]-b[0]*a[1] for a,b in zip(ring,ring[1:]+ring[:1]))


def reduce_line(points, tolerance=.023):
    if len(points)<3:
        return points
    a,b=points[0],points[-1]
    dx,dy=b[0]-a[0],b[1]-a[1]
    div=dx*dx+dy*dy
    best,index=0.,0
    for i,(x,y) in enumerate(points[1:-1],1):
        t=max(0.,min(1.,((x-a[0])*dx+(y-a[1])*dy)/div)) if div else 0.
        d=math.hypot(x-a[0]-t*dx,y-a[1]-t*dy)
        if d>best:
            best,index=d,i
    if best<=tolerance:
        return [a,b]
    return reduce_line(points[:index+1],tolerance)[:-1]+reduce_line(points[index:],tolerance)


def simplify_ring(loop):
    # Split the loop at opposite extrema before simplifying, preserving closure.
    i=min(range(len(loop)),key=lambda k:loop[k])
    loop=loop[i:]+loop[:i]
    j=max(range(len(loop)),key=lambda k:loop[k])
    return reduce_line(loop[:j+1])[:-1]+reduce_line(loop[j:]+loop[:1])[:-1]


def scanline(loops,y):
    crossings=[]
    for loop in loops:
        for a,b in zip(loop,loop[1:]+loop[:1]):
            if (a[1]<=y<b[1]) or (b[1]<=y<a[1]):
                t=(y-a[1])/(b[1]-a[1])
                crossings.append(a[0]+t*(b[0]-a[0]))
    crossings.sort()
    return [(a,b) for a,b in zip(crossings[::2],crossings[1::2]) if b-a>.00001]


def silhouette(mesh, points, facing):
    # Interior edges cancel between adjacent camera-facing faces. This preserves
    # the crescent-shaped D-pad sectors and their clearance around Select.
    edge_counts=defaultdict(int)
    for f in mesh.polygons:
        if f.normal.dot(facing)>1e-7:
            for a,b in f.edge_keys:
                edge_counts[(a,b)]+=1
    neighbors=defaultdict(set)
    for (a,b),n in edge_counts.items():
        if n==1:
            neighbors[a].add(b)
            neighbors[b].add(a)
    loops=[]
    while neighbors:
        start=min(neighbors)
        chain=[start]
        here=start
        while here in neighbors:
            nxt=min(neighbors[here])
            neighbors[here].remove(nxt)
            neighbors[nxt].remove(here)
            if not neighbors[here]:
                del neighbors[here]
            if not neighbors[nxt]:
                del neighbors[nxt]
            if nxt==start:
                break
            chain.append(nxt)
            here=nxt
        loop=[points[i] for i in chain]
        if len(loop)>2 and abs(area(loop))>.002:
            loops.append(loop)
    if not loops:
        raise ValueError("Empty projected key silhouette: "+mesh.name)
    return sorted(loops,key=lambda p:abs(area(p)),reverse=True)


class Projector:
    def __init__(self,scene):
        self.scene=scene
        self.deps=bpy.context.evaluated_depsgraph_get()
        cam=scene.camera
        self.width,self.height=scene["artwork_points"]
        matrix=cam.calc_matrix_camera(self.deps,x=self.width,y=self.height)
        self.matrix=matrix @ cam.matrix_world.inverted()
        self.inverse=self.matrix.inverted()
        self.normal=cam.matrix_world.to_3x3() @ Vector((0,0,1))
        self.normal.normalize()

    def xy(self,world):
        clip=self.matrix @ world.to_4d()
        return ((1+clip.x/clip.w)*self.width/2,(1-clip.y/clip.w)*self.height/2)

    def hits(self,key,x,y):
        ndc=Vector((2*x/self.width-1,1-2*y/self.height,-1.,1.))
        start=self.inverse @ ndc
        origin=start.to_3d()/start.w
        hit,_,_,_,obj,_=self.scene.ray_cast(self.deps,origin,-self.normal)
        if hit:
            while obj:
                if obj.name==key.name:
                    return True
                obj=obj.parent
        return False

    def visible_paths(self,key,bounds):
        # With a yawed camera, adjacent sectors can hide a key's vertical skirt.
        # Trace the visible part of the projected mesh, refining every crossing
        # against the assembled 3-D scene. The grid spacing is < 1 raster pixel.
        xmin,ymin,xmax,ymax=bounds
        step=.22
        xmin-=step
        ymin-=step
        nx=math.ceil((xmax-xmin)/step)+2
        ny=math.ceil((ymax-ymin)/step)+2
        def at(i,j):
            return self.hits(key,xmin+i*step,ymin+j*step)
        states=[[at(i,j) for i in range(nx)] for j in range(ny)]
        positions={}
        neighbors=defaultdict(list)
        def crossing(a,b):
            edge=tuple(sorted((a,b)))
            if edge not in positions:
                inside,outside=(a,b) if states[a[1]][a[0]] else (b,a)
                for _ in range(10):
                    mid=((inside[0]+outside[0])*.5,(inside[1]+outside[1])*.5)
                    if at(*mid):
                        inside=mid
                    else:
                        outside=mid
                positions[edge]=(xmin+(inside[0]+outside[0])*.5*step,
                                 ymin+(inside[1]+outside[1])*.5*step)
            return edge
        for j in range(ny-1):
            for i in range(nx-1):
                values=[states[j][i],states[j][i+1],states[j+1][i+1],states[j+1][i]]
                if all(values) or not any(values):
                    continue
                corners=[(i,j),(i+1,j),(i+1,j+1),(i,j+1)]
                cross=[crossing(corners[k],corners[(k+1)%4]) for k in range(4)
                       if values[k]!=values[(k+1)%4]]
                pairs=[(0,1)]
                if len(cross)==4:
                    pairs=[(0,1),(2,3)] if at(i+.5,j+.5)==values[0] else [(3,0),(1,2)]
                for m,n in pairs:
                    a,b=cross[m],cross[n]
                    neighbors[a].append(b)
                    neighbors[b].append(a)
        loops=[]
        while neighbors:
            start=next(iter(neighbors))
            here=start
            loop=[]
            while True:
                loop.append(positions[here])
                nxt=neighbors[here].pop()
                neighbors[nxt].remove(here)
                if not neighbors[here]:
                    del neighbors[here]
                if not neighbors[nxt]:
                    del neighbors[nxt]
                if nxt==start:
                    break
                here=nxt
            if abs(area(loop))>.002:
                loops.append(loop)
        if not loops:
            raise ValueError("Key has no visible area: "+key.name)
        return sorted(loops,key=lambda loop:abs(area(loop)),reverse=True)

    def record(self,obj):
        evaluated=obj.evaluated_get(self.deps)
        mesh=evaluated.data
        matrix=evaluated.matrix_world
        points=[self.xy(matrix @ v.co) for v in mesh.vertices]
        facing=matrix.to_3x3().transposed() @ self.normal
        key_id=obj["remote_key"]
        xmin,xmax=min(p[0] for p in points),max(p[0] for p in points)
        ymin,ymax=min(p[1] for p in points),max(p[1] for p in points)
        if abs(self.normal.x)+abs(self.normal.y)>1e-6:
            loops=self.visible_paths(obj,(xmin,ymin,xmax,ymax))
        else:
            # The rocker dish has inner silhouette edges inside its solid skirt.
            loops=silhouette(mesh,points,facing)[:1]
        paths=[simplify_ring(loop) for loop in loops]
        # The route anchor is on the actual key silhouette at the height of a
        # visible press point. Its ray must resolve to this key or its lettering.
        for fraction in (.5,.45,.55,.40,.60,.35,.65):
            y=ymin+(ymax-ymin)*fraction
            spans=sorted(scanline(paths,y),key=lambda e:e[1]-e[0],reverse=True)
            for a,b in spans:
                x=(a+b)/2
                if self.hits(obj,x,y):
                    return {"key":key_id,"mesh":obj.name,"bounds":[round(v,5) for v in
                            (xmin,ymin,xmax-xmin,ymax-ymin)],
                            "hitPaths":[[[round(v,5) for v in p] for p in loop] for loop in paths],
                            "pressPoint":[round(x,5),round(y,5)],
                            "leaderAnchors":{"left":[round(a,5),round(y,5)],
                                             "right":[round(b,5),round(y,5)]}}
        raise ValueError("No visible press point: "+obj.name)


def write_hotspots(outdir):
    scene=bpy.context.scene
    scene.camera=bpy.data.objects["Camera_Artwork"]
    bpy.context.view_layer.update()
    projector=Projector(scene)
    objects=sorted((o for o in scene.objects if o.type=="MESH" and o.name.startswith("Key_")),
                   key=lambda o:o.name)
    doc={"schemaVersion":1,"model":scene["model_id"],
         "canvas":{"width":projector.width,"height":projector.height,"unit":"pt",
                   "origin":"topLeft","x":"right","y":"down","rasterScales":[2,3]},
         "camera":{"name":scene.camera.name,"yawDegrees":round(math.degrees(math.atan2(projector.normal.x,projector.normal.z)),5),
                   "orthoScaleMm":round(scene.camera.data.ortho_scale,6)},
         "keys":[projector.record(o) for o in objects]}
    path=Path(outdir)/"hotspots.json"
    path.parent.mkdir(parents=True,exist_ok=True)
    tmp=path.with_suffix(".tmp")
    tmp.write_text(json.dumps(doc,ensure_ascii=False,indent=2)+"\n")
    os.replace(tmp,path)
    return {"keys":len(doc["keys"]),"path":str(path)}


def set_theme(scene, theme):
    if theme not in ("light","dark"):
        raise ValueError(theme)
    dark=theme=="dark"
    factors={"Key softbox":.81,"Fill strip":1.28,"Edge strip":1.62,"Top strip":.91,"Rear softbox":1.10}
    for light in bpy.data.lights:
        if "light_watts" in light:
            light.energy=light["light_watts"]*(factors.get(light.name,1.) if dark else 1.)
    scene.world.node_tree.nodes["Background"].inputs["Strength"].default_value=.35 if dark else .28
    scene.view_settings.exposure=-.58 if dark else -.75


def render(outdir,theme,scale):
    if scale not in (2,3):
        raise ValueError("Expected @2x or @3x output")
    scene=bpy.context.scene
    scene.camera=bpy.data.objects["Camera_Artwork"]
    set_theme(scene,theme)
    width,height=scene["artwork_points"]
    scene.render.resolution_x=width*scale
    scene.render.resolution_y=height*scale
    scene.render.resolution_percentage=100
    destination=Path(outdir)/(theme+"@"+str(scale)+"x.png")
    destination.parent.mkdir(parents=True,exist_ok=True)
    staging=destination.with_name("."+destination.name)
    scene.render.filepath=str(staging.resolve())
    bpy.ops.render.render(write_still=True)
    os.replace(staging,destination)
    return str(destination)


def export(outdir):
    write_hotspots(outdir)
    for theme in ("light","dark"):
        for scale in (2,3):
            render(outdir,theme,scale)


if __name__=="__main__":
    export(Path(sys.argv[sys.argv.index("--")+1]))
