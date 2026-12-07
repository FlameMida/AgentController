"""Millimetre-space solid modelling primitives for the remote artwork masters."""
import math
from functools import lru_cache

import bmesh
import bpy
from mathutils import Matrix, Vector

TAU = math.tau


def collection(name):
    group = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(group)
    return group


def linear(hex_color):
    values = [int(hex_color.lstrip("#")[i:i+2], 16) / 255 for i in (0, 2, 4)]
    return tuple(v / 12.92 if v <= .04045 else ((v + .055) / 1.055) ** 2.4 for v in values) + (1.,)


@lru_cache(maxsize=None)
def material(name, color, metal=0., rough=.42, grain=0.):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = linear(color)
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    shader = nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = mat.diffuse_color
    shader.inputs["Metallic"].default_value = metal
    shader.inputs["Roughness"].default_value = rough
    if name.startswith(("Print","Legend","Case print")):
        shader.inputs["Specular IOR Level"].default_value=.13
    if grain:
        coord = nodes.new("ShaderNodeTexCoord")
        coord.location = (-620, -80)
        noise = nodes.new("ShaderNodeTexNoise")
        noise.label = "Tool finish · millimetre coordinates"
        noise.location = (-400, -80)
        noise.inputs["Scale"].default_value = 17. if metal else 10.
        noise.inputs["Detail"].default_value = 1.8
        links.new(coord.outputs["Object"], noise.inputs["Vector"])
        bump = nodes.new("ShaderNodeBump")
        bump.location = (-140, -70)
        bump.inputs["Strength"].default_value = .16
        bump.inputs["Distance"].default_value = grain
        links.new(noise.outputs["Fac"], bump.inputs["Height"])
        links.new(bump.outputs["Normal"], shader.inputs["Normal"])
    return mat


def solid(name, verts, faces, group, mat, flat=(), merge=False):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    bm = bmesh.new()
    bm.from_mesh(mesh)
    if merge:
        bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=.000015)
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    bm.to_mesh(mesh)
    bm.free()
    if mat:
        mesh.materials.append(mat)
    obj = bpy.data.objects.new(name, mesh)
    group.objects.link(obj)
    flat = set(flat)
    for polygon in mesh.polygons:
        polygon.use_smooth = polygon.index not in flat
    return obj


def rings(name, layers, group, mat, *, closed_profile=False, merge=False):
    count = len(layers[0])
    assert all(len(row) == count for row in layers)
    verts = [pos for row in layers for pos in row]
    faces = []
    for j in range(len(layers) if closed_profile else len(layers)-1):
        start, end = j*count, ((j+1) % len(layers))*count
        for i in range(count):
            k = (i+1) % count
            faces.append((start+i, start+k, end+k, end+i))
    flat = []
    if not closed_profile:
        flat = [len(faces), len(faces)+1]
        faces += [tuple(reversed(range(count))), tuple(range(len(verts)-count, len(verts)))]
    return solid(name, verts, faces, group, mat, flat=flat, merge=merge)


def outline(width, length, radius, n=25, straight_step=None):
    """Counterclockwise rounded rectangle. A stadium has just two semicircles."""
    r = min(radius, width/2, length/2)
    a, b = width/2-r, length/2-r
    points = []
    for x, y, angle in [(a,b,0),(-a,b,90),(-a,-b,180),(a,-b,270)]:
        for i in range(n+1):
            t = math.radians(angle + 90*i/n)
            p = (x+r*math.cos(t), y+r*math.sin(t))
            if not points or math.dist(p, points[-1]) > 1e-8:
                points.append(p)
    if math.dist(points[0], points[-1]) < 1e-8:
        points.pop()
    if not straight_step:
        return points
    sampled = []
    for p, q in zip(points, points[1:]+points[:1]):
        subdivisions = max(1, math.ceil(math.dist(p,q)/straight_step))
        sampled.extend((p[0]+(q[0]-p[0])*i/subdivisions,
                        p[1]+(q[1]-p[1])*i/subdivisions) for i in range(subdivisions))
    return sampled


def circle(radius, n=128):
    return [(radius*math.cos(TAU*i/n), radius*math.sin(TAU*i/n)) for i in range(n)]


def planar_layers(perimeter, profile):
    return [[(x*scale, y*scale, z) for x,y in perimeter] for scale,z in profile]


def frame(normal, up=(0,1,0)):
    normal = Vector(normal).normalized()
    right = Vector(up).cross(normal).normalized()
    vertical = normal.cross(right)
    return Matrix((right, vertical, normal)).transposed().to_quaternion()


def place(obj, position, normal=(0,0,1), up=(0,1,0)):
    obj.location = position
    obj.rotation_mode = "QUATERNION"
    obj.rotation_quaternion = frame(normal, up)
    return obj


def cut(target, tool, operation="DIFFERENCE", consume=True):
    bpy.context.view_layer.update()
    mod = target.modifiers.new("Machine outline", "BOOLEAN")
    mod.solver = "MANIFOLD"
    mod.operation = operation
    mod.object = tool
    with bpy.context.temp_override(object=target, active_object=target):
        bpy.ops.object.modifier_apply(modifier=mod.name)
    if not target.data.polygons:
        raise ValueError(f"Empty result on {target.name}, {operation}, {tool.name}")
    if consume:
        mesh = tool.data
        bpy.data.objects.remove(tool, do_unlink=True)
        if mesh.users == 0:
            bpy.data.meshes.remove(mesh)


def socket(group, name, width, height, radius, depth=.86, lip=.13, shoulder=0., n=32):
    # A rounded upper lip, vertical wall and inset floor are all cut into the host.
    profile = [(-.08, -depth), (0., -depth+.08), (0., shoulder-lip),
               (.020*lip/.13, shoulder-lip*.52), (.064*lip/.13, shoulder-lip*.16),
               (lip, shoulder), (lip, shoulder+2.4)]
    ringlist = []
    for delta,z in profile:
        loop = outline(width+2*delta, height+2*delta, radius+delta,n)
        ringlist.append([(x,y,z) for x,y in loop])
    return rings(name,ringlist,group,None)


def cap(name, group, mat, shape, height, *, dish=0., underside=-.59):
    # Small rolling fillets around the skirt. A negative dish gives a convex crown.
    profile = [(.964,underside),(.991,underside+.065),(1.,underside+.14),
               (1.,height-.32),(.995,height-.205),(.983,height-.11),
               (.966,height-.044),(.943,height-.009),(.918,height)]
    for f in (.82,.70,.56,.40,.23,.09):
        profile.append((f, height-dish*(1-(f/.918)**2)**2))
    profile.append((.025,height-dish))
    return rings(name,planar_layers(shape,profile),group,mat)


def dished_key(name, group, mat, radius, rim_height, *, bridge_y=None):
    """Xiaomi lower controls. A signed bridge_y extends a bowl to the rocker centre."""
    sag = .62  # Visual fit to Xiaomi's macro, in mm.
    bevel = .14
    face_radius = radius - bevel
    bowl_radius = face_radius - .035
    count = 160
    half = count // 2
    sign = -1 if bridge_y is not None and bridge_y > 0 else 1
    unit = [(math.cos(TAU*i/count), sign*math.sin(TAU*i/count)) for i in range(count)]
    verts, faces, flat = [], [], []

    def vertex(x, y, z):
        verts.append((x, y, z))
        return len(verts)-1

    def connect(a, b):
        for i in range(len(a)):
            j = (i+1) % len(a)
            faces.append((a[i], a[j], b[j], b[i]))

    def boundary(r, z):
        if bridge_y is None:
            return [vertex(r*x, r*y, z) for x, y in unit]
        arc = [vertex(r*x, r*y, z) for x, y in unit[:half+1]]
        # The two flat bridge tops meet at the centreline. Below the surface
        # the partition recedes into each half, leaving internal clearance.
        cut_y = bridge_y + sign * .035 * (rim_height-z)
        split = [vertex(r*unit[i % count][0], cut_y, z) for i in range(half, count+1)]
        return arc + split

    profile = [(radius-.09, -.59), (radius, -.50)]
    for i in range(9):
        angle = math.pi/2*i/8
        profile.append((face_radius + bevel*math.cos(angle),
                        rim_height - bevel + bevel*math.sin(angle)))
    first = boundary(*profile[0])
    flat.append(len(faces))
    faces.append(tuple(reversed(first)))
    outer = first
    for r, z in profile[1:]:
        next_row = boundary(r, z)
        if bridge_y is not None:
            flat.extend(range(len(faces)+half+1, len(faces)+2*half+1))
        connect(outer, next_row)
        outer = next_row

    if bridge_y is None:
        lip = outer
    else:
        lip = outer[:half+1] + [vertex(face_radius*x, face_radius*y, rim_height)
                                for x, y in unit[half+1:]]
        split = outer[half+1:]
        for j in range(half):
            i = half+j
            flat.append(len(faces))
            faces.append((lip[i], lip[(i+1) % count], split[j+1], split[j]))

    # A paraboloid keeps its slope almost to the circular boundary. Ease the
    # last 0.12 mm into the flat lip so the rocker reads as one moulded part.
    shoulder = 1 - .12/bowl_radius
    fractions = [1., (1+shoulder)/2, shoulder] + [shoulder*i/32 for i in range(31, 0, -1)]
    for t in fractions:
        height_fraction = t*t
        if t > shoulder:
            u = (t-shoulder)/(1-shoulder)
            height_fraction += 2*(1-shoulder)*u*u*(1-u)
        r = bowl_radius*t
        z = rim_height - sag*(1-height_fraction)
        row = [vertex(r*x, r*y, z) for x, y in unit]
        connect(lip, row)
        lip = row
    pole = vertex(0, 0, rim_height-sag)
    faces.extend((lip[i], lip[(i+1) % count], pole) for i in range(count))
    return solid(name, verts, faces, group, mat, flat=flat)


def round_plan_ends(obj, width, length, radius, bevel):
    """Carry an end cap around the plan-view corners without a wide stripe across the face."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    tangent = width/2-radius
    # Cut the face into strips before bending it. A single many-sided end face
    # would otherwise triangulate straight across the curved corners.
    for side in (-1,1):
        for j in range(21):
            x = side*(tangent+radius*math.sin(j*math.pi/42))
            bmesh.ops.bisect_plane(bm, geom=list(bm.verts)+list(bm.edges)+list(bm.faces),
                                   plane_co=(x,0,0), plane_no=(1,0,0), dist=1e-6)
    bm.faces.ensure_lookup_table()
    curved_faces = [f for f in bm.faces if len(f.verts)>4 and
                    any(abs(v.co.x)>tangent+.00001 and length/2-abs(v.co.y)<7 for v in f.verts)]
    if curved_faces:
        bmesh.ops.triangulate(bm, faces=curved_faces)
    for v in bm.verts:
        x,y = abs(v.co.x),v.co.y
        station = length/2-abs(y)
        if x<=tangent or station>=7.:
            continue
        # The edge already has a small end bevel. Subtract its axial inset
        # to keep the *outer silhouette* on the specified circular arc.
        margin = max(0.,width/2-x)
        old_inset=0.
        for (s0,d0),(s1,d1) in zip(bevel,bevel[1:]):
            if d1<=margin<=d0:
                old_inset = s0+(s1-s0)*(d0-margin)/(d0-d1)
                break
        arc_inset = radius-math.sqrt(max(0.,radius*radius-(x-tangent)**2))
        fraction=max(0.,min(1.,(station-1.)/6.))
        weight=1.-fraction*fraction*(3.-2.*fraction)
        v.co.y -= math.copysign(max(0.,arc_inset-old_inset)*weight,y)
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.update()


def bisect_copy(source, name, axis, level, keep_positive, bow=None):
    """Close the cut so both independent mouldings remain watertight."""
    bm = bmesh.new()
    bm.from_mesh(source.data)
    if bow:
        for v in bm.verts:
            v.co[axis] -= bow(v.co.x)
    plane = Vector((0.,0.,0.))
    plane[axis] = level
    norm = Vector((0.,0.,0.))
    norm[axis] = 1.
    bmesh.ops.bisect_plane(bm, geom=list(bm.verts)+list(bm.edges)+list(bm.faces),
                           dist=1e-7, plane_co=plane, plane_no=norm,
                           clear_inner=keep_positive, clear_outer=not keep_positive)
    edges = [e for e in bm.edges if e.is_boundary]
    cap_faces = bmesh.ops.holes_fill(bm, edges=edges)["faces"]
    for face in cap_faces:
        face.smooth = False
    if bow:
        for v in bm.verts:
            v.co[axis] += bow(v.co.x)
        # The back-door joint may be curved across its width.
        bmesh.ops.triangulate(bm, faces=cap_faces)
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    for m in source.data.materials:
        mesh.materials.append(m)
    obj = bpy.data.objects.new(name,mesh)
    source.users_collection[0].objects.link(obj)
    obj.matrix_world = source.matrix_world.copy()
    return obj


def remove(obj):
    mesh = obj.data
    bpy.data.objects.remove(obj, do_unlink=True)
    if not mesh.users:
        bpy.data.meshes.remove(mesh)


def bottom_hit(obj, x, y):
    hit, pos, normal, _ = obj.ray_cast(Vector((x,y,-100)),Vector((0,0,1)))
    if not hit:
        raise ValueError(f"No rear surface at {x}, {y} on {obj.name}")
    return pos, normal
