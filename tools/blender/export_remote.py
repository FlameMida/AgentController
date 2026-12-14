"""Export 2D orthographic artwork, hotspots.json, and models-manifest.json
from RemoteStudio-20261212 Blender master projects.

Usage (single model artwork + hotspots):
    blender -b RemoteStudio-20261212/Blender/RC003-MS.blend -P tools/blender/export_remote.py -- \
        --model rc003 --artwork-out Resources/RemoteArtwork/rc003-xiaomi-2-pro

Usage (batch all 4 models: artwork + hotspots + models-manifest.json):
    blender -b -P tools/blender/export_remote.py -- \
        --studio-dir RemoteStudio-20261212 --resources-dir Resources
"""
import argparse
import json
import math
import os
import sys
from collections import defaultdict
from pathlib import Path

import bpy
from mathutils import Vector

CANVAS_POINTS = (180, 480)
VERTICAL_FILL_RATIO = 448.0 / 480.0

MODEL_SPECS = [
    {
        "manifest_key": "rc003",
        "blend": "RC003-MS.blend",
        "artwork_dir": "rc003-xiaomi-2-pro",
        "yaw_degrees": 0.0,
    },
    {
        "manifest_key": "rc001",
        "blend": "RC001-MS.blend",
        "artwork_dir": "rc001-xiaomi-2",
        "yaw_degrees": 0.0,
    },
    {
        "manifest_key": "g9n9n",
        "blend": "G9N9N.blend",
        "artwork_dir": "g9n9n-chromecast",
        "yaw_degrees": 6.0,
    },
    {
        "manifest_key": "gy3le",
        "blend": "GY3LE.blend",
        "artwork_dir": "gy3le-google-streamer",
        "yaw_degrees": 0.0,
    },
]

KEY_NAME_ALIASES = {
    "select": "ok",
    "vol_up": "volUp",
    "vol_down": "volDown",
    "assistant": "voice",
    "input": "inputSource",
}


def canonical_key_id(obj_name: str) -> str:
    raw = obj_name[4:] if obj_name.startswith("Key_") else obj_name
    return KEY_NAME_ALIASES.get(raw, raw)


def area(ring):
    return 0.5 * sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(ring, ring[1:] + ring[:1]))


def reduce_line(points, tolerance=0.025):
    if len(points) < 3:
        return points
    a, b = points[0], points[-1]
    dx, dy = b[0] - a[0], b[1] - a[1]
    div = dx * dx + dy * dy
    best, index = 0.0, 0
    for i, (x, y) in enumerate(points[1:-1], 1):
        t = max(0.0, min(1.0, ((x - a[0]) * dx + (y - a[1]) * dy) / div)) if div else 0.0
        d = math.hypot(x - a[0] - t * dx, y - a[1] - t * dy)
        if d > best:
            best, index = d, i
    if best <= tolerance:
        return [a, b]
    return reduce_line(points[: index + 1], tolerance)[:-1] + reduce_line(points[index:], tolerance)


def simplify_ring(loop):
    i = min(range(len(loop)), key=lambda k: loop[k])
    loop = loop[i:] + loop[:i]
    j = max(range(len(loop)), key=lambda k: loop[k])
    return reduce_line(loop[: j + 1])[:-1] + reduce_line(loop[j:] + loop[:1])[:-1]


def scanline(loops, y):
    crossings = []
    for loop in loops:
        for a, b in zip(loop, loop[1:] + loop[:1]):
            if (a[1] <= y < b[1]) or (b[1] <= y < a[1]):
                t = (y - a[1]) / (b[1] - a[1])
                crossings.append(a[0] + t * (b[0] - a[0]))
    crossings.sort()
    return [(a, b) for a, b in zip(crossings[::2], crossings[1::2]) if b - a > 1e-5]


def iter_descendant_meshes(root_obj, deps):
    stack = [root_obj]
    while stack:
        obj = stack.pop()
        if obj.type == "MESH" and not obj.hide_render:
            yield obj
        stack.extend(obj.children)


def world_bounds_m(root_obj, deps):
    xs, ys, zs = [], [], []
    for obj in iter_descendant_meshes(root_obj, deps):
        ev = obj.evaluated_get(deps)
        mesh = ev.to_mesh()
        try:
            mat = ev.matrix_world
            for v in mesh.vertices:
                p = mat @ v.co
                xs.append(p.x)
                ys.append(p.y)
                zs.append(p.z)
        finally:
            ev.to_mesh_clear()
    return Vector((min(xs), min(ys), min(zs))), Vector((max(xs), max(ys), max(zs)))


def ensure_artwork_camera(scene, remote_obj, yaw_degrees: float):
    deps = bpy.context.evaluated_depsgraph_get()
    bmin, bmax = world_bounds_m(remote_obj, deps)
    center = (bmin + bmax) * 0.5
    height_m = bmax.y - bmin.y
    ortho_scale_m = height_m / VERTICAL_FILL_RATIO

    cam_name = "Camera_Artwork"
    cam_obj = bpy.data.objects.get(cam_name)
    if cam_obj is None:
        cam_data = bpy.data.cameras.new(cam_name)
        cam_obj = bpy.data.objects.new(cam_name, cam_data)
        scene.collection.objects.link(cam_obj)
    else:
        cam_data = cam_obj.data

    cam_data.type = "ORTHO"
    cam_data.ortho_scale = ortho_scale_m
    cam_data.clip_start = 0.001
    cam_data.clip_end = 10.0

    yaw_rad = math.radians(yaw_degrees)
    dist = 0.35
    normal = Vector((math.sin(yaw_rad), 0.0, math.cos(yaw_rad))).normalized()
    cam_obj.location = center + normal * dist
    cam_obj.rotation_mode = "XYZ"
    cam_obj.rotation_euler = (0.0, yaw_rad, 0.0)
    scene.camera = cam_obj
    bpy.context.view_layer.update()
    return cam_obj, ortho_scale_m


class Projector:
    def __init__(self, scene):
        self.scene = scene
        self.deps = bpy.context.evaluated_depsgraph_get()
        self.width, self.height = CANVAS_POINTS
        cam = scene.camera
        matrix = cam.calc_matrix_camera(self.deps, x=self.width, y=self.height)
        self.matrix = matrix @ cam.matrix_world.inverted()
        self.inverse = self.matrix.inverted()
        self.normal = (cam.matrix_world.to_3x3() @ Vector((0, 0, 1))).normalized()

    def xy(self, world: Vector):
        clip = self.matrix @ world.to_4d()
        return ((1.0 + clip.x / clip.w) * self.width / 2.0, (1.0 - clip.y / clip.w) * self.height / 2.0)

    def hits(self, key_root, x: float, y: float) -> bool:
        ndc = Vector((2.0 * x / self.width - 1.0, 1.0 - 2.0 * y / self.height, -1.0, 1.0))
        start = self.inverse @ ndc
        origin = start.to_3d() / start.w
        hit, _, _, _, obj, _ = self.scene.ray_cast(self.deps, origin, -self.normal)
        if hit:
            while obj:
                if obj.name == key_root.name:
                    return True
                obj = obj.parent
        return False

    def visible_paths(self, key_root, bounds):
        xmin, ymin, xmax, ymax = bounds
        step = 0.22
        xmin -= step
        ymin -= step
        nx = math.ceil((xmax - xmin) / step) + 2
        ny = math.ceil((ymax - ymin) / step) + 2

        def at(i, j):
            return self.hits(key_root, xmin + i * step, ymin + j * step)

        states = [[at(i, j) for i in range(nx)] for j in range(ny)]
        positions = {}
        neighbors = defaultdict(list)

        def crossing(a, b):
            edge = tuple(sorted((a, b)))
            if edge not in positions:
                inside, outside = (a, b) if states[a[1]][a[0]] else (b, a)
                for _ in range(10):
                    mid = ((inside[0] + outside[0]) * 0.5, (inside[1] + outside[1]) * 0.5)
                    if at(*mid):
                        inside = mid
                    else:
                        outside = mid
                positions[edge] = (
                    xmin + (inside[0] + outside[0]) * 0.5 * step,
                    ymin + (inside[1] + outside[1]) * 0.5 * step,
                )
            return edge

        for j in range(ny - 1):
            for i in range(nx - 1):
                values = [states[j][i], states[j][i + 1], states[j + 1][i + 1], states[j + 1][i]]
                if all(values) or not any(values):
                    continue
                corners = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]
                cross = [
                    crossing(corners[k], corners[(k + 1) % 4])
                    for k in range(4)
                    if values[k] != values[(k + 1) % 4]
                ]
                pairs = [(0, 1)]
                if len(cross) == 4:
                    pairs = [(0, 1), (2, 3)] if at(i + 0.5, j + 0.5) == values[0] else [(3, 0), (1, 2)]
                for m, n in pairs:
                    a, b = cross[m], cross[n]
                    neighbors[a].append(b)
                    neighbors[b].append(a)

        loops = []
        while neighbors:
            start = next(iter(neighbors))
            here = start
            loop = []
            while True:
                loop.append(positions[here])
                nxt = neighbors[here].pop()
                neighbors[nxt].remove(here)
                if not neighbors[here]:
                    del neighbors[here]
                if not neighbors[nxt]:
                    del neighbors[nxt]
                if nxt == start:
                    break
                here = nxt
            if abs(area(loop)) > 0.002:
                loops.append(loop)
        if not loops:
            raise ValueError("Key has no visible area: " + key_root.name)
        return sorted(loops, key=lambda loop: abs(area(loop)), reverse=True)

    def record(self, key_root):
        points = []
        for mesh_obj in iter_descendant_meshes(key_root, self.deps):
            ev = mesh_obj.evaluated_get(self.deps)
            mesh = ev.to_mesh()
            try:
                mat = ev.matrix_world
                points.extend(self.xy(mat @ v.co) for v in mesh.vertices)
            finally:
                ev.to_mesh_clear()

        if not points:
            raise ValueError("No vertices for key: " + key_root.name)

        xmin = min(p[0] for p in points)
        xmax = max(p[0] for p in points)
        ymin = min(p[1] for p in points)
        ymax = max(p[1] for p in points)
        loops = self.visible_paths(key_root, (xmin, ymin, xmax, ymax))
        paths = [simplify_ring(loop) for loop in loops]

        # Recompute tight visible bounds from the actual traced visible loops
        vis_xs = [p[0] for loop in paths for p in loop]
        vis_ys = [p[1] for loop in paths for p in loop]
        vxmin, vxmax = min(vis_xs), max(vis_xs)
        vymin, vymax = min(vis_ys), max(vis_ys)

        key_id = canonical_key_id(key_root.name)
        for fraction in (0.5, 0.45, 0.55, 0.40, 0.60, 0.35, 0.65, 0.25, 0.75):
            y = vymin + (vymax - vymin) * fraction
            spans = sorted(scanline(paths, y), key=lambda e: e[1] - e[0], reverse=True)
            for a, b in spans:
                x = (a + b) * 0.5
                if self.hits(key_root, x, y):
                    return {
                        "key": key_id,
                        "mesh": key_root.name,
                        "bounds": [round(v, 5) for v in (vxmin, vymin, vxmax - vxmin, vymax - vymin)],
                        "hitPaths": [[[round(v, 5) for v in p] for p in loop] for loop in paths],
                        "pressPoint": [round(x, 5), round(y, 5)],
                        "leaderAnchors": {
                            "left": [round(a, 5), round(y, 5)],
                            "right": [round(b, 5), round(y, 5)],
                        },
                    }
        raise ValueError("No visible press point: " + key_root.name)


def build_manifest_entry(remote_obj, manifest_key: str):
    deps = bpy.context.evaluated_depsgraph_get()
    bmin, bmax = world_bounds_m(remote_obj, deps)
    mm = 1000.0
    keys_doc = {}
    key_roots = sorted((o for o in remote_obj.children if o.name.startswith("Key_")), key=lambda o: canonical_key_id(o.name))
    for key_root in key_roots:
        key_id = canonical_key_id(key_root.name)
        kmin, kmax = world_bounds_m(key_root, deps)
        empty_pos = key_root.matrix_world.translation * mm
        mid = (kmin + kmax) * 0.5 * mm
        size = (kmax - kmin) * mm
        is_right_side = manifest_key == "g9n9n" and key_id in ("volUp", "volDown")
        if is_right_side:
            anchor = [kmax.x * mm, empty_pos.y, empty_pos.z]
            center = [mid.x, empty_pos.y, empty_pos.z]
        else:
            anchor = [empty_pos.x, empty_pos.y, kmax.z * mm]
            center = [empty_pos.x, empty_pos.y, mid.z]
        keys_doc[key_id] = {
            "mesh": key_root.name,
            "center": [round(v, 3) for v in center],
            "anchor": [round(v, 3) for v in anchor],
            "size": [round(v, 3) for v in size],
        }

    return {
        "bboxMin": [round(v * mm, 3) for v in bmin],
        "bboxMax": [round(v * mm, 3) for v in bmax],
        "size": [round((bmax[i] - bmin[i]) * mm, 3) for i in range(3)],
        "keys": keys_doc,
    }


def write_hotspots(scene, remote_obj, manifest_key: str, outdir: Path):
    projector = Projector(scene)
    key_roots = sorted(
        (o for o in remote_obj.children if o.name.startswith("Key_")),
        key=lambda o: canonical_key_id(o.name),
    )
    doc = {
        "schemaVersion": 1,
        "model": manifest_key,
        "canvas": {
            "width": CANVAS_POINTS[0],
            "height": CANVAS_POINTS[1],
            "unit": "pt",
            "origin": "topLeft",
            "x": "right",
            "y": "down",
            "rasterScales": [2, 3],
        },
        "camera": {
            "name": scene.camera.name,
            "yawDegrees": round(math.degrees(math.atan2(projector.normal.x, projector.normal.z)), 5),
            "orthoScaleMm": round(scene.camera.data.ortho_scale * 1000.0, 6),
        },
        "keys": [projector.record(o) for o in key_roots],
    }
    path = outdir / "hotspots.json"
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(doc, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    os.replace(tmp, path)
    return len(doc["keys"])


def enable_cycles_gpu(scene):
    scene.render.engine = "CYCLES"
    scene.render.film_transparent = True
    try:
        prefs = bpy.context.preferences.addons["cycles"].preferences
        prefs.compute_device_type = "METAL"
        prefs.get_devices()
        gpu_found = False
        for d in prefs.devices:
            if d.type == "METAL":
                d.use = True
                gpu_found = True
            else:
                d.use = False
        if gpu_found:
            scene.cycles.device = "GPU"
    except Exception:
        scene.cycles.device = "CPU"
    scene.cycles.use_denoising = True
    scene.cycles.samples = 96


def capture_lighting_baseline(scene):
    lights = {o.name: o.data.energy for o in scene.objects if o.type == "LIGHT"}
    world_strength = None
    if scene.world and scene.world.node_tree:
        bg = scene.world.node_tree.nodes.get("Background")
        if bg:
            world_strength = bg.inputs["Strength"].default_value
    return {
        "lights": lights,
        "world_strength": world_strength,
        "exposure": scene.view_settings.exposure,
    }


def apply_theme_lighting(scene, baseline, theme: str, is_dark_keys: bool):
    if theme == "light":
        for name, energy in baseline["lights"].items():
            obj = bpy.data.objects.get(name)
            if obj and obj.type == "LIGHT":
                obj.data.energy = energy
        if baseline["world_strength"] is not None and scene.world and scene.world.node_tree:
            bg = scene.world.node_tree.nodes.get("Background")
            if bg:
                bg.inputs["Strength"].default_value = baseline["world_strength"]
        scene.view_settings.exposure = baseline["exposure"]
        return

    # Dark UI surface variant: lift rim & fill gently so dark elastomer keys and
    # metallic silhouettes remain crisp against dark obsidian backdrops.
    rim_boost = 1.45 if is_dark_keys else 1.25
    fill_boost = 1.22 if is_dark_keys else 1.10
    for name, energy in baseline["lights"].items():
        obj = bpy.data.objects.get(name)
        if not (obj and obj.type == "LIGHT"):
            continue
        if "rim" in name.lower():
            obj.data.energy = energy * rim_boost
        elif "fill" in name.lower() or "frontal" in name.lower():
            obj.data.energy = energy * fill_boost
        else:
            obj.data.energy = energy
    if baseline["world_strength"] is not None and scene.world and scene.world.node_tree:
        bg = scene.world.node_tree.nodes.get("Background")
        if bg:
            bg.inputs["Strength"].default_value = baseline["world_strength"] * (1.28 if is_dark_keys else 1.12)
    scene.view_settings.exposure = baseline["exposure"] + (0.16 if is_dark_keys else 0.06)


def render_png(scene, outdir: Path, theme: str, scale: int):
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.image_settings.color_depth = "8"
    scene.render.resolution_x = CANVAS_POINTS[0] * scale
    scene.render.resolution_y = CANVAS_POINTS[1] * scale
    scene.render.resolution_percentage = 100

    destination = outdir / f"{theme}@{scale}x.png"
    destination.parent.mkdir(parents=True, exist_ok=True)
    staging = destination.with_name("._tmp_" + destination.name)
    scene.render.filepath = str(staging.resolve())
    bpy.ops.render.render(write_still=True)
    os.replace(staging, destination)
    return destination


def export_current_model(manifest_key: str, artwork_out: Path, yaw_degrees: float, render_images: bool = True):
    scene = bpy.context.scene
    remote_obj = bpy.data.objects["Remote"]
    ensure_artwork_camera(scene, remote_obj, yaw_degrees)
    manifest_entry = build_manifest_entry(remote_obj, manifest_key)
    key_count = write_hotspots(scene, remote_obj, manifest_key, artwork_out)
    print(f"[export_remote] {manifest_key}: hotspots={key_count} -> {artwork_out / 'hotspots.json'}")

    if render_images:
        enable_cycles_gpu(scene)
        baseline = capture_lighting_baseline(scene)
        is_dark_keys = manifest_key in ("rc003", "rc001")
        for theme in ("light", "dark"):
            apply_theme_lighting(scene, baseline, theme, is_dark_keys=is_dark_keys)
            for scale in (2, 3):
                out_path = render_png(scene, artwork_out, theme, scale)
                print(f"[export_remote] {manifest_key}: rendered {out_path}")
    return manifest_entry


def main():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    parser = argparse.ArgumentParser()
    parser.add_argument("--studio-dir", type=Path, help="RemoteStudio-20261212 directory for batch export")
    parser.add_argument("--resources-dir", type=Path, help="Resources output directory for batch export")
    parser.add_argument("--model", type=str, help="Single model manifest key (rc003/rc001/g9n9n/gy3le)")
    parser.add_argument("--artwork-out", type=Path, help="Output directory for single model artwork + hotspots")
    parser.add_argument("--yaw", type=float, default=None, help="Override camera yaw in degrees")
    parser.add_argument("--manifest-only", action="store_true", help="Only write models-manifest.json and hotspots")
    args = parser.parse_args(argv)

    if args.studio_dir and args.resources_dir:
        manifest = {}
        for spec in MODEL_SPECS:
            blend_path = args.studio_dir / "Blender" / spec["blend"]
            bpy.ops.wm.open_mainfile(filepath=str(blend_path.resolve()))
            artwork_out = args.resources_dir / "RemoteArtwork" / spec["artwork_dir"]
            manifest[spec["manifest_key"]] = export_current_model(
                manifest_key=spec["manifest_key"],
                artwork_out=artwork_out,
                yaw_degrees=spec["yaw_degrees"],
                render_images=not args.manifest_only,
            )
        manifest_path = args.resources_dir / "RemoteModels" / "models-manifest.json"
        manifest_path.parent.mkdir(parents=True, exist_ok=True)
        tmp = manifest_path.with_suffix(".tmp")
        tmp.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        os.replace(tmp, manifest_path)
        print(f"[export_remote] wrote manifest -> {manifest_path}")
    elif args.model and args.artwork_out:
        spec = next((s for s in MODEL_SPECS if s["manifest_key"] == args.model), None)
        yaw = args.yaw if args.yaw is not None else (spec["yaw_degrees"] if spec else 0.0)
        export_current_model(
            manifest_key=args.model,
            artwork_out=args.artwork_out,
            yaw_degrees=yaw,
            render_images=not args.manifest_only,
        )
    else:
        parser.error("Provide either (--studio-dir and --resources-dir) or (--model and --artwork-out)")


if __name__ == "__main__":
    main()
