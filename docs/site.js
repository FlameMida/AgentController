'use strict';

const english = document.documentElement.lang === 'en';
const text = (zh, en) => english ? en : zh;
const modelBase = new URL('models/', document.currentScript.src);
const byId = id => document.getElementById(id);
// 保留原生控件，直到增强播放器的交互全部绑定成功。
function setupFilm() {
    const player = byId('player');
    const film = byId('film');
    // 原生控件回退时也不提供视频的右键下载菜单。
    film.addEventListener('contextmenu', event => event.preventDefault());
    const cover = player.querySelector('.film-hit');
    const toggle = byId('toggle');
    const seek = byId('seek');
    const audio = byId('audio');
    const captions = byId('subtitles');
    const wide = byId('wide');
    const track = film.textTracks[0];
    const errorMessage = byId('playError');

    function clock(seconds) {
        return Math.floor(seconds / 60) + ':' + String(Math.floor(seconds % 60)).padStart(2, '0');
    }
    function control(button, label, icon) {
        button.title = label;
        button.setAttribute('aria-label', label);
        button.querySelector('use').setAttribute('href', '#ico-' + icon);
    }
    // 暂停时把进度条拖到尽头，浏览器未必会触发 ended。
    function atEnd() {
        return film.ended || (film.paused && film.duration > 0 && film.currentTime >= film.duration);
    }
    function syncPlayback() {
        const state = atEnd() ? 'ended' : !film.paused ? 'playing' :
            film.currentTime > 0 ? 'paused' : 'idle';
        player.dataset.state = state;
        const label = atEnd() ? text('重播', 'Replay') : film.paused ? text('播放', 'Play') : text('暂停', 'Pause');
        control(toggle, label, film.paused ? 'triangle' : 'pause');
        cover.setAttribute('aria-label', label + text('宣传片', ' the film'));
    }
    function syncClock() {
        const duration = Number.isFinite(film.duration) && film.duration > 0 ? film.duration : 32;
        const seconds = film.currentTime;
        seek.max = duration;
        seek.value = seconds;
        seek.style.setProperty('--played', 100 * seconds / duration + '%');
        seek.setAttribute('aria-valuetext', clock(seconds) + ' / ' + clock(duration));
        byId('elapsed').textContent = clock(seconds);
        byId('duration').textContent = clock(duration);
    }
    function syncSound() {
        const silent = film.muted || film.volume === 0;
        control(audio, silent ? text('开启声音', 'Unmute') : text('静音', 'Mute'), silent ? 'muted' : 'volume');
    }
    function syncCaptions() {
        captions.hidden = !track;
        captions.setAttribute('aria-pressed', String(track?.mode === 'showing'));
        captions.title = track?.mode === 'showing' ? text('关闭中文字幕', 'Hide captions') : text('开启中文字幕', 'Show captions');
    }
    function syncFullscreen() {
        const full = document.fullscreenElement === player || player.classList.contains('cinema');
        control(wide, full ? text('退出全屏', 'Exit full screen') : text('全屏', 'Full screen'), full ? 'contract' : 'expand');
    }
    function nativeControls() {
        cover.hidden = true;
        player.querySelector('.transport').hidden = true;
        film.controls = true;
        errorMessage.hidden = !film.error;
    }
    async function playOrPause() {
        if (!film.paused) {
            film.pause();
            return;
        }
        if (atEnd()) film.currentTime = 0;
        try {
            await film.play();
        } catch (error) {
            if (error.name !== 'AbortError') nativeControls();
        }
    }
    cover.onclick = toggle.onclick = playOrPause;
    seek.oninput = () => {
        film.currentTime = Number(seek.value);
        syncClock();
    };
    audio.onclick = () => {
        if (film.volume === 0) {
            film.volume = 1;
            film.muted = false;
        } else film.muted = !film.muted;
    };
    captions.onclick = () => {
        if (track) track.mode = track.mode === 'showing' ? 'disabled' : 'showing';
        syncCaptions();
    };
    // 嵌入式浏览器可能拒绝系统全屏，保留同一台播放器和当前进度。
    function expandInWindow(expand) {
        player.classList.toggle('cinema', expand);
        syncFullscreen();
        wide.focus({ preventScroll: true });
    }
    document.addEventListener('keydown', event => {
        if (event.key === 'Escape' && player.classList.contains('cinema')) expandInWindow(false);
    });
    wide.onclick = async () => {
        try {
            if (player.classList.contains('cinema')) expandInWindow(false);
            else if (document.fullscreenElement === player) await document.exitFullscreen();
            else if (document.fullscreenEnabled && player.requestFullscreen) await player.requestFullscreen();
            else if (film.webkitEnterFullscreen && film.readyState > 0) film.webkitEnterFullscreen();
            else expandInWindow(true);
        } catch {
            if (!document.fullscreenElement) expandInWindow(true);
        }
    };
    document.addEventListener('fullscreenchange', syncFullscreen);
    film.textTracks.addEventListener('change', syncCaptions);
    film.addEventListener('volumechange', syncSound);
    film.addEventListener('error', nativeControls);
    for (const event of ['play', 'pause', 'ended', 'seeked']) film.addEventListener(event, syncPlayback);
    for (const event of ['timeupdate', 'durationchange', 'loadedmetadata']) film.addEventListener(event, syncClock);
    syncClock();
    syncSound();
    syncPlayback();
    syncCaptions();
    syncFullscreen();
    if (film.error) return nativeControls();
    film.controls = false;
    cover.hidden = false;
    player.querySelector('.transport').hidden = false;
}
setupFilm();

const copy = byId('copy');
let timer;
copy.onclick = async () => {
    const commands = byId('commands');
    const tip = copy.querySelector('span');
    try {
        await navigator.clipboard.writeText(commands.textContent);
        tip.textContent = text('已复制', 'Copied');
    } catch {
        const range = document.createRange();
        range.selectNodeContents(commands);
        const selection = getSelection();
        selection.removeAllRanges();
        selection.addRange(range);
        tip.textContent = text('已选中，请复制', 'Selected. Copy the text.');
    }
    clearTimeout(timer);
    timer = setTimeout(() => { tip.textContent = text('复制命令', 'Copy commands'); }, 2400);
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
const names = { move: text('方向环', 'D-pad'), voice: text('语音键', 'Voice'), follow: text('OK 键', 'OK') };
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
    label.textContent = text('正视图', 'Front view');
    reset.hidden = drag.hidden = true;
    const img = new Image();
    img.onload = () => {
        if (ticket !== revision || viewer?.ready) return;
        loadedSprite = model;
        spin.style.backgroundImage = 'url("' + img.src + '")';
        label.textContent = text('多角度渲染', 'Multi-angle');
        reset.hidden = drag.hidden = false;
    };
    img.src = modelBase.href + model + '-turn.webp';
}
async function showModel() {
    active = true;
    const ticket = ++revision;
    loadedSprite = '';
    viewer?.hide();
    restore();
    label.textContent = text('加载 3D…', 'Loading 3D…');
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
            fallback.src = modelBase.href + model + '.webp';
            fallback.alt = byId('current').textContent + text(' 正面', ', front view');
            showModel();
        } else {
            focusKey();
        }
        byId('feedback').textContent = text('当前机型为 ', 'Selected remote: ') + byId('current').textContent + text('。网页演示无需连接设备。', '. No device connection required.');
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
