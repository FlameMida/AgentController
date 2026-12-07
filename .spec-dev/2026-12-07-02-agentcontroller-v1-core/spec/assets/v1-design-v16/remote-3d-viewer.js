import * as THREE from "./three.module.min.js";
import { GLTFLoader } from "./GLTFLoader.js";
import { OrbitControls } from "./OrbitControls.js";
import { RoomEnvironment } from "./RoomEnvironment.js";
import { CSS3DRenderer, CSS3DObject } from "./CSS3DRenderer.js";

const loader = new GLTFLoader();
const modelCache = new Map();
let manifestPromise = null;
const ASSET_VER = "v14"; // cache-bust after updated Blender master exports

export function loadManifest() {
  if (!manifestPromise) {
    manifestPromise = fetch(`/files/models/manifest.json?v=${ASSET_VER}`).then((r) => r.json());
  }
  return manifestPromise;
}

function loadRawModel(remoteId) {
  if (!modelCache.has(remoteId)) {
    const p = new Promise((resolve, reject) => {
      loader.load(
        `/files/models/${remoteId}.glb?v=${ASSET_VER}`,
        (gltf) => {
          const root = gltf.scene;
          const box = new THREE.Box3().setFromObject(root);
          const center = new THREE.Vector3();
          box.getCenter(center);
          root.position.sub(center);

          const wrapper = new THREE.Group();
          wrapper.add(root);
          wrapper.userData.offset = center.clone();
          wrapper.userData.size = box.getSize(new THREE.Vector3());
          wrapper.userData.maxZ = box.max.z - center.z;

          root.traverse((obj) => {
            if (obj.isMesh && obj.material) {
              const mats = Array.isArray(obj.material) ? obj.material : [obj.material];
              mats.forEach((m) => {
                if (m.isMeshStandardMaterial) {
                  m.envMapIntensity = 0.88;
                  m.needsUpdate = true;
                }
              });
            }
          });
          resolve(wrapper);
        },
        undefined,
        (err) => reject(err)
      );
    });
    modelCache.set(remoteId, p);
  }
  return modelCache.get(remoteId);
}

function relaxVertical(items, minY, maxY, minGap) {
  if (!items.length) return;
  items.sort((a, b) => a.targetY - b.targetY);
  for (const it of items) it.y = Math.max(minY, Math.min(maxY, it.targetY));
  for (let pass = 0; pass < 14; pass++) {
    for (let i = 1; i < items.length; i++) {
      const diff = items[i].y - items[i - 1].y;
      if (diff < minGap) {
        const push = (minGap - diff) * 0.5;
        items[i - 1].y -= push;
        items[i].y += push;
      }
    }
    for (const it of items) it.y = Math.max(minY, Math.min(maxY, it.y));
  }
}

/**
 * Reusable Three.js WebGL + CSS3DRenderer interactive 3D remote viewer:
 * - Real updated Blender GLB meshes + PBR studio lighting
 * - Coplanar CSS3DObject annotation sheet mounted in the EXACT SAME 3D rotation plane as the remote face
 *   (rotates, tilts, zooms, and foreshortens in rigid lockstep with the 3D remote!)
 * - Clickable 3D Key_* meshes AND clickable coplanar 3D annotation cards
 * - OrbitControls attached to host container so dragging anywhere orbits seamlessly
 */
export class Remote3DViewer {
  constructor(container, opts = {}) {
    this.container = container;
    this.opts = {
      enableZoom: false,
      fov: 28,
      distanceScale: 2.55,
      coplanar: false, // mount coplanar CSS3D annotation sheet
      darkSheet: false,
      pxPerMm: 3.1,
      sheetWidthMm: 146,
      sheetHeightMm: 152,
      cardWidthPx: 142,
      onSelectKey: null,
      onHoverKey: null,
      ...opts,
    };

    this.scene = new THREE.Scene();
    this.cssScene = new THREE.Scene();

    const w = Math.max(160, container.clientWidth || 474);
    const h = Math.max(200, container.clientHeight || 426);

    this.camera = new THREE.PerspectiveCamera(this.opts.fov, w / h, 1, 2500);

    this.renderer = new THREE.WebGLRenderer({
      antialias: true,
      alpha: true,
      powerPreference: "high-performance",
      preserveDrawingBuffer: true,
    });
    this.renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
    this.renderer.setSize(w, h);
    this.renderer.outputColorSpace = THREE.SRGBColorSpace;
    this.renderer.toneMapping = THREE.ACESFilmicToneMapping;
    this.renderer.toneMappingExposure = 1.08;

    this.canvas = this.renderer.domElement;
    this.canvas.style.position = "absolute";
    this.canvas.style.inset = "0";
    this.canvas.style.width = "100%";
    this.canvas.style.height = "100%";
    this.canvas.style.display = "block";
    container.appendChild(this.canvas);

    // Synchronized CSS3D renderer layered cleanly above WebGL canvas
    this.cssRenderer = new CSS3DRenderer();
    this.cssRenderer.setSize(w, h);
    this.cssDom = this.cssRenderer.domElement;
    this.cssDom.style.position = "absolute";
    this.cssDom.style.inset = "0";
    this.cssDom.style.pointerEvents = "none";
    this.cssDom.style.overflow = "hidden";
    container.appendChild(this.cssDom);

    // Studio environment reflections
    const pmrem = new THREE.PMREMGenerator(this.renderer);
    this.envRT = pmrem.fromScene(new RoomEnvironment(), 0.04);
    this.scene.environment = this.envRT.texture;
    pmrem.dispose();

    const hemi = new THREE.HemisphereLight(0xffffff, 0xd4dae8, 0.88);
    this.scene.add(hemi);

    const keyLight = new THREE.DirectionalLight(0xffffff, 1.38);
    keyLight.position.set(110, 180, 230);
    this.scene.add(keyLight);

    const fillLight = new THREE.DirectionalLight(0xeef4ff, 0.62);
    fillLight.position.set(-140, 40, 150);
    this.scene.add(fillLight);

    const rimLight = new THREE.DirectionalLight(0xdbe8ff, 0.68);
    rimLight.position.set(-40, -120, -190);
    this.scene.add(rimLight);

    // Bind OrbitControls to container so dragging works smoothly everywhere (even starting on a callout card!)
    this.container.style.cursor = "grab";
    this.controls = new OrbitControls(this.camera, this.container);
    this.controls.enableDamping = true;
    this.controls.dampingFactor = 0.09;
    this.controls.enablePan = false;
    this.controls.enableZoom = !!this.opts.enableZoom;
    this.controls.rotateSpeed = 0.85;
    this.controls.minDistance = 135;
    this.controls.maxDistance = 680;

    this.currentRemoteId = null;
    this.modelGroup = null;
    this.keyMeshes = new Map();
    this.meshToKeyId = new Map();
    this.origMaterials = new Map();
    this.selectedKeyId = null;
    this.hoveredKeyId = null;
    this.manifest = null;
    this.modelOffset = new THREE.Vector3();
    this.modelHeight = 138;
    this.modelWidth = 35;
    this.modelFrontZ = 4.5;

    // Coplanar 3D annotation sheet
    this.sheetEl = null;
    this.sheetObj = null;
    this.lastAnnotations = null;

    this.camTargetAnim = null;
    this.raycaster = new THREE.Raycaster();
    this.pointerDownPos = null;
    this.isDragging = false;
    this.disposed = false;

    this._bindEvents();
    this._ro = new ResizeObserver(() => this.resize());
    this._ro.observe(container);

    this._raf = requestAnimationFrame(() => this._loop());
  }

  _bindEvents() {
    this.container.addEventListener("pointerdown", (e) => {
      this.pointerDownPos = { x: e.clientX, y: e.clientY };
      this.pointerDownCardKey = e.target.closest?.(".c3d-card")?.dataset?.c3dKey || null;
      this.isDragging = true;
      this.camTargetAnim = null;
      this.container.style.cursor = "grabbing";
    });
    window.addEventListener("pointerup", () => {
      if (this.isDragging) {
        this.isDragging = false;
        this.container.style.cursor = this.hoveredKeyId ? "pointer" : "grab";
      }
    });
    this.container.addEventListener("pointermove", (e) => {
      if (this.isDragging) return;
      const card = e.target.closest?.(".c3d-card");
      if (card) {
        const kid = card.dataset.c3dKey;
        if (kid !== this.hoveredKeyId) {
          this.hoveredKeyId = kid;
          this._applyHighlights();
          this.container.style.cursor = "pointer";
          if (this.opts.onHoverKey) this.opts.onHoverKey(kid);
        }
        return;
      }
      const kid = this._raycastKey(e);
      if (kid !== this.hoveredKeyId) {
        this.hoveredKeyId = kid;
        this._applyHighlights();
        this.container.style.cursor = kid ? "pointer" : "grab";
        if (this.opts.onHoverKey) this.opts.onHoverKey(kid);
      }
    });
    this.container.addEventListener("pointerleave", () => {
      if (this.hoveredKeyId) {
        this.hoveredKeyId = null;
        this._applyHighlights();
        if (this.opts.onHoverKey) this.opts.onHoverKey(null);
      }
    });
    this.container.addEventListener("click", (e) => {
      if (this.pointerDownPos) {
        const dist = Math.hypot(e.clientX - this.pointerDownPos.x, e.clientY - this.pointerDownPos.y);
        if (dist > 6) return;
      }
      // Note: OrbitControls calls setPointerCapture(container) on pointerdown, which retargets click e.target to container!
      // Resolve clicked coplanar card via elementFromPoint + pointerDownCardKey fallback.
      const hitEl = document.elementFromPoint(e.clientX, e.clientY);
      const card = e.target.closest?.(".c3d-card") || hitEl?.closest?.(".c3d-card");
      const cardKey = card?.dataset?.c3dKey || this.pointerDownCardKey;
      this.pointerDownCardKey = null;
      if (cardKey) {
        e.stopPropagation();
        if (this.opts.onSelectKey) this.opts.onSelectKey(cardKey);
        return;
      }
      const kid = this._raycastKey(e);
      if (kid && this.opts.onSelectKey) {
        this.opts.onSelectKey(kid);
      }
    });
  }

  _raycastKey(e) {
    if (!this.modelGroup) return null;
    const rect = this.canvas.getBoundingClientRect();
    if (!rect.width || !rect.height) return null;
    const ndc = new THREE.Vector2(
      ((e.clientX - rect.left) / rect.width) * 2 - 1,
      -((e.clientY - rect.top) / rect.height) * 2 + 1
    );
    this.raycaster.setFromCamera(ndc, this.camera);
    const hits = this.raycaster.intersectObjects(this.modelGroup.children, true);
    for (const h of hits) {
      let cur = h.object;
      while (cur) {
        if (this.meshToKeyId.has(cur)) return this.meshToKeyId.get(cur);
        cur = cur.parent;
      }
      if (h.object.name === "Body") break;
    }
    return null;
  }

  async setRemote(remoteId, resetCam = false) {
    if (this.currentRemoteId === remoteId && this.modelGroup) {
      if (resetCam) this.setCameraPreset("3d", true);
      return;
    }
    this.currentRemoteId = remoteId;
    const [manifest, template] = await Promise.all([loadManifest(), loadRawModel(remoteId)]);
    if (this.disposed || this.currentRemoteId !== remoteId) return;

    this.manifest = manifest[remoteId];
    if (this.modelGroup) this.scene.remove(this.modelGroup);
    this.keyMeshes.clear();
    this.meshToKeyId.clear();
    this.origMaterials.clear();

    const clone = template.clone(true);
    this.modelOffset = template.userData.offset.clone();
    this.modelHeight = template.userData.size.y || 138;
    this.modelWidth = template.userData.size.x || 35;
    this.modelFrontZ = template.userData.maxZ || 4.5;

    clone.traverse((obj) => {
      if (!obj.isMesh) return;
      const nm = obj.name || "";
      let kid = null;
      let isKeyMesh = false;

      // Resolve canonical keyId walking up parent Group (handles GLTFLoader multi-primitive meshes like Key_up -> Key_up_1, Key_up_2!)
      let cur = obj;
      while (cur && cur !== clone) {
        const cn = cur.name || "";
        if (cn.startsWith("Key_")) {
          const raw = cn.slice(4);
          if (this.manifest && this.manifest.keys[raw]) {
            kid = raw;
            isKeyMesh = true;
            break;
          }
          const stripped = raw.replace(/_\d+$/, "");
          if (this.manifest && this.manifest.keys[stripped]) {
            kid = stripped;
            isKeyMesh = true;
            break;
          }
        }
        cur = cur.parent;
      }

      if (!kid && (nm.startsWith("Silk · ") || nm.startsWith("Silk_"))) {
        const candidate = nm.replace(/^Silk\s*[·_]\s*/, "").replace(/_\d+$/, "").trim();
        if (this.manifest && this.manifest.keys[candidate]) kid = candidate;
      } else if (!kid && nm.startsWith("Print · ")) {
        const candidate = nm.replace(/^Print\s*·\s*/, "").replace(/_\d+$/, "").trim();
        if (this.manifest && this.manifest.keys[candidate]) kid = candidate;
      }

      if (kid) {
        this.meshToKeyId.set(obj, kid);
        if (isKeyMesh) {
          if (!this.keyMeshes.has(kid)) this.keyMeshes.set(kid, []);
          this.keyMeshes.get(kid).push(obj);
          if (obj.material) {
            const mats = Array.isArray(obj.material)
              ? obj.material.map((m) => m.clone())
              : [obj.material.clone()];
            obj.material = Array.isArray(obj.material) ? mats : mats[0];
            this.origMaterials.set(
              obj,
              mats.map((m) => ({
                color: m.color ? m.color.clone() : null,
                emissive: m.emissive ? m.emissive.clone() : new THREE.Color(0x000000),
                emissiveIntensity: m.emissiveIntensity || 0,
              }))
            );
          }
        }
      }
    });

    this.modelGroup = clone;
    this.scene.add(this.modelGroup);
    this._applyHighlights();
    if (this.lastAnnotations) this.setCoplanarAnnotations(this.lastAnnotations);
    this.setCameraPreset("3d", !resetCam);
    this.resize();
  }

  /**
   * Builds/updates the coplanar 3D annotation sheet (SVG leader lines + clickable HTML cards)
   * positioned flush with the remote's front face (Z = modelFrontZ + 0.65) in Three.js world space.
   * When the user drags/rotates/zooms, CSS3DRenderer transforms this entire plane with the exact
   * same perspective camera matrix as the WebGL remote — 100% locked in the same rotation plane!
   */
  setCoplanarAnnotations(data) {
    this.lastAnnotations = data;
    if (!this.opts.coplanar || !this.manifest || !data) return;

    const pxPerMm = this.opts.pxPerMm;
    const sheetW = Math.round(this.opts.sheetWidthMm * pxPerMm);
    const sheetH = Math.round(this.opts.sheetHeightMm * pxPerMm);
    const cardW = this.opts.cardWidthPx;

    if (!this.sheetEl) {
      this.sheetEl = document.createElement("div");
      this.sheetEl.className = `c3d-sheet ${this.opts.darkSheet ? "dark" : "light"}`;
      this.sheetObj = new CSS3DObject(this.sheetEl);
      this.cssScene.add(this.sheetObj);
    }

    this.sheetEl.style.width = `${sheetW}px`;
    this.sheetEl.style.height = `${sheetH}px`;
    this.sheetObj.scale.set(1 / pxPerMm, 1 / pxPerMm, 1 / pxPerMm);
    this.sheetObj.position.set(0, 0, this.modelFrontZ + 0.65);

    const cx = sheetW / 2;
    const cy = sheetH / 2;
    const halfRemW = (this.modelWidth * 0.5) * pxPerMm;
    const gapPx = this.opts.darkSheet ? 28 : 20;
    const leftCardX = Math.max(4, cx - halfRemW - gapPx - cardW);
    const rightCardX = Math.min(sheetW - cardW - 4, cx + halfRemW + gapPx);

    const leftItems = [];
    const rightItems = [];
    for (const item of data.items) {
      const mInfo = this.manifest.keys[item.id];
      if (!mInfo) continue;
      const wx = mInfo.anchor[0] - this.modelOffset.x;
      const wy = mInfo.anchor[1] - this.modelOffset.y;
      const ax = cx + wx * pxPerMm;
      const ay = cy - wy * pxPerMm;
      const entry = { ...item, ax, ay, targetY: ay };
      if (item.side === "l") leftItems.push(entry);
      else rightItems.push(entry);
    }

    const maxPerSide = Math.max(leftItems.length, rightItems.length, 6);
    const minGap = this.opts.darkSheet
      ? Math.max(44, Math.min(56, (sheetH - 56) / maxPerSide))
      : Math.max(39, Math.min(48, (sheetH - 44) / maxPerSide));
    relaxVertical(leftItems, 28, sheetH - 28, minGap);
    relaxVertical(rightItems, 28, sheetH - 28, minGap);

    const all = [...leftItems, ...rightItems];
    let linesHTML = "";
    let cardsHTML = "";

    for (const it of all) {
      const isSel = it.id === data.selectedKey;
      const visible = data.showAll !== false || isSel;
      const xPos = it.side === "l" ? leftCardX : rightCardX;
      if (visible) {
        const attachX = it.side === "l" ? xPos + cardW : xPos;
        const elbowX = it.side === "l" ? attachX + 12 : attachX - 12;
        const stroke = isSel
          ? (this.opts.darkSheet ? "#60a5fa" : "var(--accent)")
          : (this.opts.darkSheet ? "rgba(226,232,240,0.40)" : "var(--callout-line)");
        const sw = isSel ? 2.2 : 1.25;
        const dotFill = isSel
          ? (this.opts.darkSheet ? "#3b82f6" : "var(--accent)")
          : (this.opts.darkSheet ? "#e2e8f0" : "var(--callout-kn)");
        linesHTML += `<polyline points="${it.ax.toFixed(1)},${it.ay.toFixed(1)} ${elbowX.toFixed(1)},${it.y.toFixed(1)} ${attachX.toFixed(1)},${it.y.toFixed(1)}" fill="none" stroke="${stroke}" stroke-width="${sw}" stroke-linecap="round"/>
          <circle cx="${it.ax.toFixed(1)}" cy="${it.ay.toFixed(1)}" r="${isSel ? 3.8 : 2.4}" fill="${dotFill}" stroke="${this.opts.darkSheet ? 'rgba(15,23,42,0.8)' : '#fff'}" stroke-width="0.9"/>`;
      }

      const ovrDot = it.isOvr ? `<span class="ovr-dot" title="当前场景专属覆盖"></span>` : "";
      cardsHTML += `<div class="c3d-card ${it.side} ${isSel ? "sel" : ""} ${it.isNone ? "none" : ""} ${visible ? "" : "hidden-by-filter"}" data-c3d-key="${it.id}" style="left:${xPos.toFixed(1)}px;top:${it.y.toFixed(1)}px;width:${cardW}px">
        <div class="kn">${it.side === "l" ? ovrDot : ""}<span>${it.name}</span>${it.side === "r" ? ovrDot : ""}</div>
        <div class="kv">${it.value}</div>
      </div>`;
    }

    this.sheetEl.innerHTML = `<svg class="c3d-lines" width="${sheetW}" height="${sheetH}" viewBox="0 0 ${sheetW} ${sheetH}">${linesHTML}</svg>${cardsHTML}`;
  }

  setSelectedKey(keyId) {
    if (this.selectedKeyId === keyId) return;
    this.selectedKeyId = keyId;
    this._applyHighlights();
  }

  _applyHighlights() {
    for (const [kid, meshes] of this.keyMeshes.entries()) {
      const isSel = kid === this.selectedKeyId;
      const isHov = kid === this.hoveredKeyId;
      for (const m of meshes) {
        const origList = this.origMaterials.get(m);
        if (!origList || !m.material) continue;
        const mats = Array.isArray(m.material) ? m.material : [m.material];
        mats.forEach((mat, i) => {
          const orig = origList[i];
          if (!orig || !mat || !mat.emissive) return;
          if (isSel) {
            if (orig.color && mat.color) mat.color.copy(orig.color).lerp(new THREE.Color(0x1d8cff), 0.72);
            mat.emissive.setHex(0x0a84ff);
            mat.emissiveIntensity = 0.62;
          } else if (isHov) {
            if (orig.color && mat.color) mat.color.copy(orig.color).lerp(new THREE.Color(0x3b82f6), 0.34);
            mat.emissive.setHex(0x3b82f6);
            mat.emissiveIntensity = 0.28;
          } else {
            if (orig.color && mat.color) mat.color.copy(orig.color);
            mat.emissive.copy(orig.emissive);
            mat.emissiveIntensity = orig.emissiveIntensity;
          }
        });
      }
    }
  }

  _presetToSpherical(preset) {
    const dist = this.modelHeight * this.opts.distanceScale;
    if (preset === "front") return { r: dist, theta: 0.0, phi: Math.PI / 2 };
    if (preset === "side") return { r: dist * 0.94, theta: 0.86, phi: Math.PI / 2 - 0.10 };
    if (preset === "back") return { r: dist * 0.96, theta: Math.PI - 0.24, phi: Math.PI / 2 - 0.08 };
    // Crisp 3/4 studio hero angle showing both thickness and coplanar annotation plane cleanly
    return { r: dist, theta: -0.22, phi: Math.PI / 2 - 0.11 };
  }

  setCameraPreset(preset, instant = false) {
    const s = this._presetToSpherical(preset);
    const targetPos = new THREE.Vector3().setFromSphericalCoords(s.r, s.phi, s.theta);
    if (instant) {
      this.camera.position.copy(targetPos);
      this.controls.target.set(0, 0, 0);
      this.controls.update();
      this.camTargetAnim = null;
    } else {
      this.camTargetAnim = {
        startPos: this.camera.position.clone(),
        endPos: targetPos,
        t0: performance.now(),
        dur: 420,
      };
    }
  }

  resize() {
    const w = this.container.clientWidth;
    const h = this.container.clientHeight;
    if (!w || !h) return;
    this.camera.aspect = w / h;
    this.camera.updateProjectionMatrix();
    this.renderer.setSize(w, h, false);
    this.cssRenderer.setSize(w, h);
  }

  _loop() {
    if (this.disposed) return;
    this._raf = requestAnimationFrame(() => this._loop());

    if (this.camTargetAnim) {
      const { startPos, endPos, t0, dur } = this.camTargetAnim;
      const raw = Math.min(1, (performance.now() - t0) / dur);
      const ease = 1 - Math.pow(1 - raw, 3);
      const s0 = new THREE.Spherical().setFromVector3(startPos);
      const s1 = new THREE.Spherical().setFromVector3(endPos);
      let dTheta = s1.theta - s0.theta;
      while (dTheta > Math.PI) dTheta -= Math.PI * 2;
      while (dTheta < -Math.PI) dTheta += Math.PI * 2;
      const curS = new THREE.Spherical(
        s0.radius + (s1.radius - s0.radius) * ease,
        s0.phi + (s1.phi - s0.phi) * ease,
        s0.theta + dTheta * ease
      );
      this.camera.position.setFromSpherical(curS);
      if (raw >= 1) this.camTargetAnim = null;
    }

    this.controls.update();
    this.renderer.render(this.scene, this.camera);

    if (this.opts.coplanar && this.sheetEl && this.modelGroup) {
      // Smoothly dissolve front-plane coplanar annotations only when flipping past ~83 deg to view the back housing
      const frontDot = new THREE.Vector3(0, 0, 1).dot(this.camera.position.clone().normalize());
      const op = frontDot <= 0.06 ? 0 : frontDot >= 0.24 ? 1 : (frontDot - 0.06) / 0.18;
      this.sheetEl.style.opacity = op.toFixed(3);
      this.sheetEl.style.visibility = op <= 0.01 ? "hidden" : "visible";
      this.cssRenderer.render(this.cssScene, this.camera);
    }
  }

  dispose() {
    this.disposed = true;
    cancelAnimationFrame(this._raf);
    this._ro.disconnect();
    this.controls.dispose();
    if (this.envRT) this.envRT.dispose();
    this.renderer.dispose();
    if (this.canvas.parentNode) this.canvas.parentNode.removeChild(this.canvas);
    if (this.cssDom.parentNode) this.cssDom.parentNode.removeChild(this.cssDom);
  }
}
