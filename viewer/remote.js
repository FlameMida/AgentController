import {
    AmbientLight, Box3, Color, DirectionalLight, Group, OrthographicCamera,
    PMREMGenerator, Raycaster, Scene, Vector2, Vector3, WebGLRenderer
} from 'three';
import { GLTFLoader } from 'three/examples/jsm/loaders/GLTFLoader.js';
import { RoomEnvironment } from 'three/examples/jsm/environments/RoomEnvironment.js';

// 机身正面朝向 Blender 的 +Z，glTF 导出后长轴朝 -Z。
export function createViewer(host, point, onLost) {
    const canvas = document.createElement('canvas');
    const context = canvas.getContext('webgl2', { alpha: true, antialias: true });
    if (!context) throw new Error('WebGL 2 unavailable');
    const renderer = new WebGLRenderer({ canvas, context, alpha: true, antialias: true });
    renderer.setPixelRatio(Math.min(2, devicePixelRatio || 1));
    renderer.setClearColor(0, 0);
    const scene = new Scene();
    const camera = new OrthographicCamera(-1,1,1,-1,.01,30);
    camera.position.z = 6;
    const pivot = new Group();
    scene.add(pivot);
    const room = new RoomEnvironment();
    const pmrem = new PMREMGenerator(renderer);
    const lighting = pmrem.fromScene(room, .035);
    scene.environment = lighting.texture;
    scene.environmentIntensity = .48;
    room.dispose();
    pmrem.dispose();
    const key = new DirectionalLight(0xfff6ec, 1.65);
    key.position.set(-4, 6, 5);
    const rim = new DirectionalLight(0xffede7, 2.5);
    rim.position.set(3, 2, -2);
    scene.add(key, rim, new AmbientLight(0xffffff, .40));
    const loader = new GLTFLoader();
    const reduced = matchMedia('(prefers-reduced-motion: reduce)');
    let current = null;
    let marker = null;
    let markers = [];
    let ready = false;
    let raf = 0;
    let request = null;
    let width, height;
    let cameraPose = [.1,-.34,-.25];
    const v = new Vector3();
    const ray = new Raycaster();
    const pointer = new Vector2();
    let keyNodes = [];

    function centerOf(node) {
        const [x,y,z] = node.userData.center_mm;
        return current.localToWorld(v.set(x/1000, z/1000, -y/1000)).project(camera);
    }

    // 先取最前面的表面，避免从背面点穿机身。缝隙处只吸附到邻近的键心。
    function pick(x, y) {
        if (!ready) return;
        pointer.set(x / width * 2 - 1, 1 - y / height * 2);
        ray.setFromCamera(pointer, camera);
        const face = ray.intersectObject(current, true)[0];
        for (let obj = face?.object; obj && obj !== current; obj = obj.parent) {
            if (obj.name.startsWith('Key_')) return obj.name.slice(4);
        }
        let closest = 13;
        let picked;
        for (const node of keyNodes) {
            const angle = cameraPose[1];
            if (node.userData.face === 'right' ? -Math.sin(angle) < .12 : Math.cos(angle) < .3) continue;
            const pos = centerOf(node);
            const distance = Math.hypot((pos.x-pointer.x)*width/2, (pos.y-pointer.y)*height/2);
            if (distance < closest) {
                closest = distance;
                picked = node.name.slice(4);
            }
        }
        return picked;
    }

    function draw() {
        if (!ready || !width || !height) return;
        pivot.rotation.set(...cameraPose, 'ZXY');
        renderer.render(scene,camera);
        if (!marker) return;
        centerOf(marker);
        const x = (1 + v.x) * width / 2;
        const y = (1 - v.y) * height / 2;
        const front = marker.userData.face === 'right'
            ? -Math.sin(cameraPose[1]) > .05
            : Math.cos(cameraPose[1]) > .22;
        point(x, y, front && x > 5 && x < width - 5 && y > 25 && y < height - 15);
    }
    function resize() {
        width = host.clientWidth;
        height = host.clientHeight;
        if (!width || !height) return;
        renderer.setSize(width,height,false);
        const s = Math.min(1, width / height);
        camera.top = 1.24 / Math.min(1, s * 1.7);
        camera.bottom = -camera.top;
        camera.right = camera.top * width / height;
        camera.left = -camera.right;
        camera.updateProjectionMatrix();
        draw();
    }
    function dispose(root) {
        const resources = new Set();
        root.traverse(obj => {
            if (obj.isMesh) {
                resources.add(obj.geometry);
                resources.add(obj.material);
            }
        });
        resources.forEach(r => r.dispose());
    }
    function restoreColor() {
        for (const [mesh, original] of markers) {
            mesh.material.dispose();
            mesh.material = original;
        }
        markers = [];
    }
    function hide() {
        cancelAnimationFrame(raf);
        request?.abort();
        canvas.hidden = true;
        ready = false;
        marker = null;
        keyNodes = [];
        restoreColor();
        if (current) {
            pivot.remove(current);
            dispose(current);
            current = null;
        }
    }
    function focus(mode, pressed) {
        if (!ready) return;
        restoreColor();
        const voice = current.getObjectByName('Key_voice') ? 'voice' : 'assistant';
        const keys = pressed ? [pressed] : mode === 'move' ? ['right','left','up','down'] :
            [mode === 'voice' ? voice : 'select'];
        for (const name of keys) {
            const node = current.getObjectByName('Key_' + name);
            if (!node) continue;
            if (name === keys[0]) marker = node;
            node.traverse(obj => {
                if (!obj.isMesh || !obj.material.emissive || /print|cavity|recess/i.test(obj.material.name)) return;
                markers.push([obj, obj.material]);
                obj.material = obj.material.clone();
                obj.material.color.copy(new Color(0xff4b35));
                obj.material.emissive.set(0x9a1a0a);
                obj.material.emissiveIntensity = .36;
            });
        }
        // 连续点击时保持角度，按键始终停在用户手指下方。
        if (pressed) {
            cancelAnimationFrame(raf);
            draw();
            return;
        }
        const pose = mode === 'voice' ? [.10,.19,.16] :
            mode === 'move' ? [.10,-.34,-.28] : [-.1,.28,-.09];
        cancelAnimationFrame(raf);
        const from = cameraPose.slice();
        from[1] = pose[1] + Math.atan2(Math.sin(from[1]-pose[1]),Math.cos(from[1]-pose[1]));
        const start = performance.now();
        function step(now) {
            const t = reduced.matches ? 1 : Math.min(1, Math.max(0, (now-start)/450));
            cameraPose = pose.map((value,i) => value + (from[i] - value) * (1-t)**3);
            draw();
            if (t < 1) raf = requestAnimationFrame(step);
        }
        step(start);
    }
    async function load(model, valid) {
        if (context.isContextLost()) throw new Error('Context lost');
        const controller = new AbortController();
        request = controller;
        const timer = setTimeout(() => controller.abort(), 20000);
        let bytes;
        try {
            const response = await fetch(new URL('./models/' + model + '.glb', import.meta.url), {signal:controller.signal});
            if (!response.ok) throw new Error('Model unavailable');
            bytes = await response.arrayBuffer();
        } finally {
            clearTimeout(timer);
        }
        if (!valid()) return false;
        const gltf = await loader.parseAsync(bytes, '');
        if (!valid() || context.isContextLost()) {
            dispose(gltf.scene);
            if (valid()) throw new Error('Context lost');
            return false;
        }
        current = gltf.scene;
        current.traverse(node => {
            if (node.name.startsWith('Key_') && node.userData.center_mm) keyNodes.push(node);
        });
        current.rotation.x = Math.PI / 2;
        current.updateMatrixWorld(true);
        const box = new Box3().setFromObject(current, true);
        const scale = 2 / box.getSize(v).y;
        current.scale.setScalar(scale);
        current.position.copy(box.getCenter(v)).multiplyScalar(-scale);
        pivot.add(current);
        cameraPose = [.07,-.85,-.15];
        canvas.hidden = false;
        ready = true;
        resize();
        return true;
    }
    function rotate(dx,dy) {
        cancelAnimationFrame(raf);
        cameraPose[1] += dx;
        cameraPose[0] = Math.max(-1.32, Math.min(1.32, cameraPose[0]+dy));
        draw();
    }
    canvas.hidden = true;
    canvas.setAttribute('aria-hidden','true');
    canvas.addEventListener('webglcontextlost', event => { event.preventDefault(); onLost(); });
    host.prepend(canvas);
    const sizing = new ResizeObserver(resize);
    sizing.observe(host);
    return { get ready() { return ready; }, focus, load, rotate, hide, pick };
}
