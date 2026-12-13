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
const keyNames = {
    right: text('向右','Right'), left: text('向左','Left'), up: text('向上','Up'), down: text('向下','Down'),
    voice: names.voice, assistant: names.voice, select: names.follow,
    menu: text('菜单','Menu'), tv: 'TV', power: text('电源','Power'),
    vol_up: text('音量 +','Volume +'), vol_down: text('音量 −','Volume −'),
    back: text('返回','Back'), home: text('主页','Home'), mute: text('静音','Mute'),
    star: text('收藏','Favorite'), input: text('输入源','Input'),
    netflix: 'Netflix', youtube: 'YouTube'
};
const directions = ['left','right','up','down'];
const actions = [...document.querySelectorAll('[data-action]')];
const profiles = [...document.querySelectorAll('[data-profile]')];
const response = byId('response');
const keyname = byId('keyname');
const phrase = byId('phrase');
const sample = phrase.textContent;
let selected = 0;
let profile = 'ai';
let lastKey = null;
let volume = 50, muted = false, playing = false;
let typing;
let model = 'RC003-MS';
let mode = 'move';
let active = false;
let revision = 0;
let viewer;
let engine;
let spriteIndex = 15;
let loadedSprite = '';
let dragging;

function voiceKey() {
    return keyLayout[model].keys.voice ? 'voice' : 'assistant';
}
function activeKey() {
    return lastKey || ({ move:'right', voice:voiceKey(), follow:'select' })[mode];
}

function point(x, y, visible) {
    target.hidden = !visible;
    if (!visible) return;
    target.style.transform = 'translate(' + x + 'px,' + y + 'px)';
    target.classList.toggle('left', x > view.clientWidth - Math.max(125, keyname.offsetWidth + 56));
}

// 正面图及 25 帧转台沿用 Blender 的正交相机与轴向。
function projection(key) {
    const shape = keyLayout[model];
    let [x, y, z, radius] = shape.keys[key];
    const { width, height } = view.getBoundingClientRect();
    let scale = height * .81 / shape.length;
    if (!spin.hidden) {
        const n = model === 'RC003-MS' ? 113 : 69;
        const t = Math.round(n * (.04 + .96 * Math.round(spriteIndex)/24)) / n;
        const a = ((1-t)**2*112 - 26*t*(1-t) - 27*t*t) * Math.PI/180;
        const d = .1 + .155*Math.sin(t*Math.PI);
        z += 4;
        y = (y + (Math.sin(a)*x+Math.cos(a)*z)*d) / Math.hypot(1,d);
        x = Math.cos(a)*x - Math.sin(a)*z;
        scale = height * .81 / Math.round(shape.length + 10.9);
    }
    const r = 16 * Math.PI/180;
    return [width/2 + scale*(x*Math.cos(r)+y*Math.sin(r)),
            height/2 + scale*(x*Math.sin(r)-y*Math.cos(r)), radius*scale];
}
function fallbackPoint() {
    if (viewer?.ready) return;
    const [x,y] = projection(activeKey());
    point(x,y,true);
}
function pick(x, y) {
    if (viewer?.ready) return viewer.pick(x,y);
    let match, nearest = Infinity;
    for (const key of Object.keys(keyLayout[model].keys)) {
        const [kx,ky,r] = projection(key);
        const distance = Math.hypot(kx-x,ky-y);
        if (distance <= Math.max(13,r+4) && distance < nearest) {
            match = key;
            nearest = distance;
        }
    }
    return match;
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
        engine ??= import('./viewer.js?v=press4');
        const module = await engine;
        if (ticket !== revision) return;
        viewer ??= module.createViewer(view, point, () => stills(revision));
        const shown = await viewer.load(model, () => ticket === revision);
        if (ticket !== revision || !shown) return;
        fallback.hidden = spin.hidden = true;
        viewer.focus(mode, lastKey);
        label.textContent = '3D';
        reset.hidden = drag.hidden = false;
    } catch {
        stills(ticket);
    }
}
function display(key = null) {
    lastKey = key;
    stage.dataset.mode = mode;
    keyname.textContent = key ? keyNames[key] : names[mode];
    if (viewer?.ready) viewer.focus(mode, key);
    else if (key) fallbackPoint();
    else restore();
}
function notify(message) {
    response.textContent = message;
    if (!reduced.matches) {
        response.animate([{opacity:.48, transform:'translateY(3px)'},{opacity:1,transform:'none'}], {duration:225});
        target.querySelector('i').animate([{scale:1.8},{scale:1}],{duration:210});
    }
}
function panel(feature) {
    mode = feature;
    features.forEach(b => {
        const on = b.dataset.feature === mode;
        b.setAttribute('aria-expanded', String(on));
        b.closest('article').classList.toggle('active', on);
        byId(b.getAttribute('aria-controls')).hidden = !on;
    });
}
function choose(n) {
    selected = (n + actions.length) % actions.length;
    actions.forEach((b,i) => b.setAttribute('aria-pressed',String(i === selected)));
    return actions[selected].textContent;
}
function press(key) {
    if (!key || !(key in keyLayout[model].keys)) return;
    let result;
    if (directions.includes(key)) {
        panel('move');
        const next = choose(selected + (key === 'right' || key === 'down' ? 1 : -1));
        result = text('选中「'+next+'」', 'Selected '+next);
    } else if (key === voiceKey()) {
        panel('voice');
        clearInterval(typing);
        let i = 0;
        phrase.textContent = reduced.matches ? sample : '';
        if (!reduced.matches) {
            typing = setInterval(() => {
                phrase.textContent = sample.slice(0,++i);
                if (i >= sample.length) clearInterval(typing);
            }, 900/sample.length);
        }
        result = sample;
    } else if (key === 'select') {
        if (mode === 'move') {
            const value = actions[selected].textContent;
            result = text('确认「'+value+'」', 'Confirmed '+value);
        } else {
            panel('follow');
            if (profile === 'music') {
                playing = !playing;
                result = playing ? text('播放音乐','Play music') : text('暂停音乐','Pause music');
            } else result = text('发送消息','Send message');
        }
    } else if (key === 'vol_up' || key === 'vol_down' || key === 'mute') {
        if (key === 'mute') muted = !muted;
        else {
            muted = false;
            volume = Math.max(0,Math.min(100,volume + (key === 'vol_up' ? 10 : -10)));
        }
        result = muted ? text('已静音','Muted') : text('音量 ','Volume ') + volume + '%';
    } else {
        const examples = {
            power: text('显示系统菜单','Show system menu'), back: text('返回上一步','Go back'),
            home: text('显示桌面','Show desktop'), menu: text('切换窗口','Switch windows'),
            tv: text('切换控制模式','Toggle control mode'), input: text('切换输入源','Switch input'),
            star: text('打开收藏','Open favorites'), netflix: text('打开 Netflix','Open Netflix'),
            youtube: text('打开 YouTube','Open YouTube')
        };
        result = examples[key];
    }
    display(key);
    notify(keyNames[key] + ' · ' + result);
}
actions.forEach((b,i) => b.onclick = () => {
    choose(i);
    press('select');
});
document.querySelector('.dictation').onclick = () => press(voiceKey());
profiles.forEach(b => b.onclick = () => {
    profile = b.dataset.profile;
    profiles.forEach(p => p.setAttribute('aria-pressed',String(p === b)));
    display();
    notify(b.textContent + text(' · 按 OK 试试',' · Press OK to try it'));
});
byId('ok').onclick = () => press('select');
keyname.onclick = () => press(activeKey());
features.forEach(button => {
    button.addEventListener('click', () => {
        if (button.getAttribute('aria-expanded') === 'true') {
            button.setAttribute('aria-expanded','false');
            button.closest('article').classList.remove('active');
            byId(button.getAttribute('aria-controls')).hidden = true;
            return;
        }
        panel(button.dataset.feature);
        display();
        notify(text('试试高亮按键 · ', 'Try the highlighted button · ') + names[mode]);
        if (matchMedia('(max-width:700px)').matches) {
            stage.scrollIntoView({ block: 'start', behavior: reduced.matches ? 'instant' : 'smooth' });
        }
    });
});
modelButtons.forEach(button => {
    button.addEventListener('click', () => {
        modelButtons.forEach(b => b.setAttribute('aria-pressed', String(b === button)));
        const selectedModel = button.dataset.model;
        lastKey = null;
        keyname.textContent = names[mode];
        if (model !== selectedModel) {
            model = selectedModel;
            byId('sku').textContent = model;
            byId('current').textContent = button.querySelector('strong').textContent;
            fallback.src = modelBase.href + model + '.webp';
            fallback.alt = byId('current').textContent + text(' 正面', ', front view');
            showModel();
        } else display();
        panel(mode);
        notify(text('已切换至 ', 'Selected ') + byId('current').textContent);
        stage.scrollIntoView({ block: 'center', behavior: reduced.matches ? 'instant' : 'smooth' });
    });
});
view.addEventListener('pointerdown', e => {
    if (e.button !== 0 || !e.isPrimary || e.target.closest('button')) return;
    dragging = { x: e.clientX, y: e.clientY, pointer: e.pointerId, moved: false };
    view.setPointerCapture(e.pointerId);
});
view.addEventListener('pointermove', e => {
    if (!dragging) {
        if (e.pointerType === 'mouse') {
            const bounds = view.getBoundingClientRect();
            view.toggleAttribute('data-over', Boolean(pick(e.clientX-bounds.left,e.clientY-bounds.top)));
        }
        return;
    }
    if (e.pointerId !== dragging.pointer) return;
    const x = e.clientX - dragging.x, y = e.clientY - dragging.y;
    if (!dragging.moved && Math.hypot(x,y) < 6) return;
    dragging.moved = true;
    if (viewer?.ready) viewer.rotate(x * 0.013, y * 0.009);
    else rotatePreview(x / 9);
    dragging.x = e.clientX;
    dragging.y = e.clientY;
});
view.addEventListener('pointerup', e => {
    if (!dragging || e.pointerId !== dragging.pointer) return;
    const tap = !dragging.moved && Math.hypot(e.clientX-dragging.x,e.clientY-dragging.y) < 6;
    dragging = null;
    if (!tap) return;
    const bounds = view.getBoundingClientRect();
    const x = e.clientX-bounds.left, y = e.clientY-bounds.top;
    press(pick(x,y));
});
view.addEventListener('lostpointercapture', () => { dragging = null; });
view.addEventListener('keydown', e => {
    if (e.key === 'Home') { e.preventDefault(); display(); return; }
    if (e.target === view && (e.key === 'Enter' || e.key === ' ')) {
        e.preventDefault();
        press(activeKey());
        return;
    }
    if (!['ArrowLeft','ArrowRight','ArrowUp','ArrowDown'].includes(e.key)) return;
    e.preventDefault();
    const x = Number(e.key === 'ArrowRight') - Number(e.key === 'ArrowLeft');
    const y = Number(e.key === 'ArrowDown') - Number(e.key === 'ArrowUp');
    if (viewer?.ready) viewer.rotate(.28 * x, .15 * y);
    else rotatePreview((x || y) * 2);
});
reset.onclick = () => {
    display();
    notify(text('视角已复位，点击按键试试。','View reset. Tap a button.'));
};
new ResizeObserver(fallbackPoint).observe(view);
display();
if ('IntersectionObserver' in window) {
    const lazy = new IntersectionObserver(items => {
        if (!items.some(i => i.isIntersecting)) return;
        lazy.disconnect();
        if (!active) showModel();
    }, { rootMargin: '120px' });
    lazy.observe(view);
} else showModel();
