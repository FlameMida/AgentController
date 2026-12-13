'use strict';

const byId = id => document.getElementById(id);
const player = byId('player');
const film = player.querySelector('video');
const errorMessage = byId('playError');
document.querySelectorAll('.movie').forEach(link => {
    link.addEventListener('click', event => {
        if (!player.showModal || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
        event.preventDefault();
        player.showModal();
        if (film.ended) film.currentTime = 0;
        film.play().catch(() => { errorMessage.hidden = !film.error; });
    });
});
film.addEventListener('error', () => { errorMessage.hidden = false; });
film.addEventListener('playing', () => { errorMessage.hidden = true; });
byId('dismiss').onclick = () => player.close();
player.addEventListener('close', () => film.pause());
player.addEventListener('click', event => {
    if (event.target !== player) return;
    const r = player.getBoundingClientRect();
    if (event.clientX < r.left || event.clientX > r.right || event.clientY < r.top || event.clientY > r.bottom) player.close();
});

const copy = byId('copy');
let timer;
copy.onclick = async () => {
    const commands = byId('commands');
    const tip = copy.querySelector('span');
    try {
        await navigator.clipboard.writeText(commands.textContent);
        tip.textContent = '已复制';
    } catch {
        const range = document.createRange();
        range.selectNodeContents(commands);
        const selection = getSelection();
        selection.removeAllRanges();
        selection.addRange(range);
        tip.textContent = '已选中，请复制';
    }
    clearTimeout(timer);
    timer = setTimeout(() => { tip.textContent = '复制命令'; }, 2400);
};

const stage = byId('stage');
const view = byId('view');
const drag = byId('drag');
const label = byId('format');
const target = byId('target');
const reset = byId('reset');
const fallback = byId('fallback');
const spin = byId('spin');
const modelButtons = Array.from(document.querySelectorAll('button[data-model]'));
const features = Array.from(document.querySelectorAll('button[data-feature]'));
const reduced = matchMedia('(prefers-reduced-motion: reduce)');
const names = { move: '方向环', voice: '语音键', follow: 'OK 键' };
// 与正面图对应的毫米坐标，用于没有 WebGL 的设备。
const measures = {
    'RC003-MS': [35, 138, 31.16, 9.01, 9.36, 11.01],
    'RC001-MS': [37, 146.5, 34.36, 8.81, 10.46, 11.54],
    'G9N9N': [38, 122, 18.76, 9.335, 43.77, 11.5625],
    'GY3LE': [38, 137, 18.72, -9.38, 59.18, 11.4195],
};
let model = 'RC003-MS';
let mode = 'move';
let active = false;
let revision = 0;
let viewer;
let engine;
let spriteIndex = 15;
let loadedSprite = '';
let dragging;

function point(x, y, visible) {
    target.hidden = !visible;
    if (!visible) return;
    target.style.transform = 'translate(' + x + 'px,' + y + 'px)';
    target.classList.toggle('left', x > view.clientWidth - 127);
}
function fallbackPoint() {
    if (viewer?.ready || !spin.hidden) return;
    const [, length, pad, speechX, speechY, keyX] = measures[model];
    const x = mode === 'move' ? keyX : mode === 'voice' ? speechX : 0;
    const y = (mode === 'voice' ? speechY : pad) - length / 2;
    const r = 16 * Math.PI / 180;
    const { width, height } = view.getBoundingClientRect();
    const size = height * 0.81 / length;
    point(width / 2 + size * (x * Math.cos(r) - y * Math.sin(r)),
        height / 2 + size * (x * Math.sin(r) + y * Math.cos(r)), true);
}
function restore() {
    spin.hidden = true;
    fallback.hidden = false;
    spriteIndex = 15;
    fallbackPoint();
}
function rotatePreview(inc) {
    if (loadedSprite !== model) return;
    spriteIndex = Math.min(24, Math.max(0, spriteIndex + inc));
    const step = Math.round(spriteIndex);
    spin.style.backgroundPosition = (step % 5) * 25 + '% ' + Math.floor(step / 5) * 25 + '%';
    spin.hidden = false;
    target.hidden = fallback.hidden = true;
}
function stills(ticket) {
    if (ticket !== revision) return;
    viewer?.hide();
    restore();
    label.textContent = '正视图';
    reset.hidden = drag.hidden = true;
    const img = new Image();
    img.onload = () => {
        if (ticket !== revision || viewer?.ready) return;
        loadedSprite = model;
        spin.style.backgroundImage = 'url("' + img.src + '")';
        label.textContent = '多角度渲染';
        reset.hidden = drag.hidden = false;
    };
    img.src = 'models/' + model + '-turn.webp';
}
async function showModel() {
    active = true;
    const ticket = ++revision;
    loadedSprite = '';
    viewer?.hide();
    restore();
    label.textContent = '加载 3D…';
    reset.hidden = drag.hidden = true;
    try {
        engine ??= import('./viewer.js');
        const module = await engine;
        if (ticket !== revision) return;
        viewer ??= module.createViewer(view, point, () => stills(revision));
        const shown = await viewer.load(model, () => ticket === revision);
        if (ticket !== revision || !shown) return;
        fallback.hidden = spin.hidden = true;
        viewer.focus(mode);
        label.textContent = '3D';
        reset.hidden = drag.hidden = false;
    } catch {
        stills(ticket);
    }
}
function focusKey() {
    stage.dataset.mode = mode;
    byId('keyname').textContent = names[mode];
    if (viewer?.ready) viewer.focus(mode);
    else restore();
}
features.forEach(button => {
    button.addEventListener('click', () => {
        mode = button.dataset.feature;
        features.forEach(b => {
            b.setAttribute('aria-expanded', String(b === button));
            b.closest('article').classList.toggle('active', b === button);
            byId(b.getAttribute('aria-controls')).hidden = b !== button;
        });
        focusKey();
        if (matchMedia('(max-width:700px)').matches) {
            stage.scrollIntoView({ block: 'start', behavior: reduced.matches ? 'instant' : 'smooth' });
        }
    });
});
modelButtons.forEach(button => {
    button.addEventListener('click', () => {
        modelButtons.forEach(b => b.setAttribute('aria-pressed', String(b === button)));
        const selected = button.dataset.model;
        if (model !== selected) {
            model = selected;
            byId('sku').textContent = model;
            byId('current').textContent = button.querySelector('strong').textContent;
            fallback.src = 'models/' + model + '.webp';
            fallback.alt = byId('current').textContent + ' 正面';
            showModel();
        } else {
            focusKey();
        }
        byId('feedback').textContent = '当前机型为 ' + byId('current').textContent + '。网页演示无需连接设备。';
        stage.scrollIntoView({ block: 'center', behavior: reduced.matches ? 'instant' : 'smooth' });
    });
});
view.addEventListener('pointerdown', e => {
    if (e.button !== 0 || !e.isPrimary) return;
    dragging = { x: e.clientX, y: e.clientY, pointer: e.pointerId };
    view.setPointerCapture(e.pointerId);
});
view.addEventListener('pointermove', e => {
    if (!dragging || e.pointerId !== dragging.pointer) return;
    const x = e.clientX - dragging.x, y = e.clientY - dragging.y;
    if (viewer?.ready) viewer.rotate(x * 0.013, y * 0.009);
    else rotatePreview(x / 9);
    dragging.x = e.clientX;
    dragging.y = e.clientY;
});
view.addEventListener('lostpointercapture', () => { dragging = null; });
view.addEventListener('keydown', e => {
    if (e.key === 'Home') { e.preventDefault(); focusKey(); return; }
    if (!['ArrowLeft','ArrowRight','ArrowUp','ArrowDown'].includes(e.key)) return;
    e.preventDefault();
    const x = Number(e.key === 'ArrowRight') - Number(e.key === 'ArrowLeft');
    const y = Number(e.key === 'ArrowDown') - Number(e.key === 'ArrowUp');
    if (viewer?.ready) viewer.rotate(.28 * x, .15 * y);
    else rotatePreview((x || y) * 2);
});
reset.onclick = focusKey;
new ResizeObserver(fallbackPoint).observe(view);
focusKey();
if ('IntersectionObserver' in window) {
    const lazy = new IntersectionObserver(items => {
        if (!items.some(i => i.isIntersecting)) return;
        lazy.disconnect();
        if (!active) showModel();
    }, { rootMargin: '120px' });
    lazy.observe(view);
} else showModel();
