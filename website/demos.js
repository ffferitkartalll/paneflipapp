// Animated mock-ups of the features. Each demo builds a small desktop inside its frame and plays a loop while it is on screen.
// With "reduce motion" on, a demo plays once without waiting and stays on its last state.
const h = (html) => { const t = document.createElement('template'); t.innerHTML = html.trim(); return t.content.firstElementChild; };
const css = (el, o) => Object.assign(el.style, o);
const box = (r) => ({ left: r[0] + '%', top: r[1] + '%', width: r[2] + '%', height: r[3] + '%' });

// Zones as [x, y, width, height] in % of the screen, the part between the menu bar and the Dock; `tall` is one from its top to its bottom.
const tall = (x, w) => [x, 3.2, w, 93.6];
const Z0 = tall(1.6, 38), Z1 = [41.2, 3.2, 57.2, 55.4], Z2 = [41.2, 61.8, 57.2, 35];
const WIDE = tall(1.6, 96.8);

function win(cls, r) {
  const w = h(`<div class="win ${cls}"><div class="bar"><b></b><b></b><b></b><span></span></div><div class="blk"></div></div>`);
  if (r) css(w, box(r));
  return w;
}
function frame(root) {
  root.innerHTML = '<div class="mb"><div class="l"><i style="width:2.2cqw"></i><i style="width:4cqw"></i><i style="width:3.4cqw"></i></div><div class="r"><i style="width:5cqw"></i></div></div><div class="screen"></div>';
  return root.querySelector('.screen');
}
function cursor(sc) {
  const el = h('<div class="cur"><svg viewBox="0 0 14 22"><path d="M1 1v17l4.2-3.8L8.2 21l3.2-1.4-3-6.4H14z" fill="#fff" stroke="#000" stroke-width="1.2" stroke-linejoin="round"/></svg></div>');
  const rip = h('<div class="rip"></div>');
  sc.append(rip, el);
  let x = 95, y = 95;
  return {
    to(nx, ny) { x = nx; y = ny; css(el, { left: nx + '%', top: ny + '%' }); },
    show(on) { el.style.opacity = on ? 1 : 0; },
    click() { css(rip, { left: x + '%', top: y + '%' }); rip.classList.remove('go'); void rip.offsetWidth; rip.classList.add('go'); },
  };
}
// The keys and the trackpad of a demo live in the row under it, so the animation itself stays clean.
function held(root, name = 'k') {
  const ks = root.parentElement.querySelectorAll(`.keys kbd[data-hold="${name}"]`);
  return { press(on) { ks.forEach((k) => k.classList.toggle('on', on)); } };
}
function touch(root) {
  const el = root.parentElement.querySelector('.keys .touch'), fs = el.querySelectorAll('.f');
  return {
    show(on) { el.classList.toggle('live', on); },
    down(on) { el.classList.toggle('down', on); },
    move(n, ms) { fs.forEach((f) => { f.style.transitionDuration = ms + 'ms'; f.style.transform = `translateX(${n * 4}px)`; }); },
  };
}
// The symbols of the Dock's buttons, drawn here: the system's own are not available to a web page.
const PANES = '<svg viewBox="0 0 24 16"><path d="M0 2q0-2 2-2h4v16H2q-2 0-2-2zM18 0h4q2 0 2 2v12q0 2-2 2h-4z" opacity=".5"/><path d="M6 2h7.5v12H6zM15 2h3v12h-3z"/></svg>';
const GEAR = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor"><circle cx="12" cy="12" r="9" stroke-width="3.6" stroke-dasharray="3.53 3.54"/><circle cx="12" cy="12" r="5.6" stroke-width="4.4"/></svg>';
const WINDOWS = '<svg viewBox="0 0 24 24"><rect x="2" y="8" width="15" height="12" rx="2.5"/><path d="M7 5.5h11.5q1.5 0 1.5 1.5v8.5" fill="none" stroke="currentColor" stroke-width="2"/></svg>';
// The Dock: a group with a number and a line for each zone, then the apps in no zone (0). `zones` and `loose` hold the colour of each app's icon,
// `labels` the numbers of the zones when they are not simply counted.
function dock(root, zones, loose, labels = zones.map((_, i) => i + 1)) {
  const icon = (c) => `<i class="ic"><u class="${c}"></u></i>`;
  const group = (apps, label) => `<div class="dz"><div class="head"><b>${label}</b><span>${WINDOWS}</span></div>${apps.map(icon).join('')}</div>`;
  const el = h(`<div class="dock"><div class="tool">${PANES}</div><div class="zones"><div class="lit"></div><div class="foc"></div>${zones.map((a, i) => group(a, labels[i])).join('')}</div>${group(loose, 0)}<div class="sep"></div><i class="ic trash"><u></u></i><div class="tool end">${GEAR}</div></div>`);
  root.append(el);
  const groups = [...el.querySelectorAll('.dz')], foc = el.querySelector('.foc'), lit = el.querySelector('.lit');
  // In cqw, not in % of the zones: these grow when an icon comes in, and the light must not drift meanwhile.
  const span = (g) => { const w = root.clientWidth / 100; return [g.offsetLeft / w, g.offsetWidth / w]; };
  let focused;
  return {
    groups, button: el.querySelector('.tool'),
    head: (n) => groups[n - 1].querySelector('.head'),
    // No number: the focus is on a window in no zone.
    focus(n) {
      focused = n;
      foc.style.opacity = n ? 1 : 0;
      if (n) { const [left, width] = span(groups[n - 1]); css(foc, { left: left + 'cqw', width: width + 'cqw' }); }
    },
    // The zones in view, from one to another: the band behind them takes as long as the layout does to go there, and the focused zone's light goes out as its zone leaves.
    view(from, to, ms) {
      const [left] = span(groups[from - 1]), [x, width] = span(groups[to - 1]);
      css(lit, { transitionDuration: ms + 'ms', clipPath: `inset(0 calc(100% - ${x + width}cqw) 0 ${left}cqw)` });
      css(foc, { transitionDelay: ms * 0.35 + 'ms', opacity: focused >= from && focused <= to ? 1 : 0 });
    },
    raise(n, on) { groups[n - 1].classList.toggle('up', on); },
  };
}
// The middle of an element, in % of the screen, for the cursor.
function at(sc, el) {
  const s = sc.getBoundingClientRect(), r = el.getBoundingClientRect();
  return [((r.left + r.width / 2 - s.left) / s.width) * 100, ((r.top + r.height / 2 - s.top) / s.height) * 100];
}
// The windows of a zone, one behind the other; Mission Control lays them out beside (or `down`: under) one another inside `room`, the zone or what is left of it.
function pile(sc, r, classes, down) {
  const wins = classes.map((c) => win(c, r)), n = wins.length, scale = 0.82 / n;
  sc.append(...wins);
  return {
    wins,
    front(i) { wins.forEach((w, j) => { w.style.zIndex = j === i ? 2 : 1; }); },
    frame(i) { wins.forEach((w, j) => w.classList.toggle('sel', j === i)); },
    spread(room = r) {
      wins.forEach((w, i) => {
        const part = (i + 0.5) / n, x = room[0] + room[2] * (down ? 0.5 : part) - (r[2] * scale) / 2, y = room[1] + room[3] * (down ? part : 0.5) - (r[3] * scale) / 2;
        w.style.transform = `translate(${((x - r[0]) / r[2]) * 100}%, ${((y - r[1]) / r[3]) * 100}%) scale(${scale})`;
      });
    },
    gather() { wins.forEach((w) => { w.style.transform = 'none'; }); },
  };
}
const demos = {
  snap(sc, root) {
    const hl = [Z0, Z1, Z2].map((r) => { const e = h('<div class="hl"></div>'); css(e, box(r)); return e; });
    const c = win('w2 p2'), cur = cursor(sc), keys = held(root), d = dock(root, [['w1'], ['w2'], ['w5']], ['w2', 'w6']);
    // The window's icon stands with the apps in no zone until the window is let go over the zone.
    const placed = (on) => { d.groups[1].querySelector('.ic').classList.toggle('gone', !on); d.groups[3].querySelector('.ic').classList.toggle('gone', on); };
    sc.append(win('w1 p1', Z0), win('w5 p3', Z2), c, ...hl);
    const LOOSE = [63, 52, 30, 34], OVER = [55, 12, 30, 34];
    const hold = (r) => cur.to(r[0] + r[2] / 2, r[1] + 4);
    return {
      // The light stands at zone 2 already, unlit, so that it comes on there and does not slide in.
      reset() { css(c, box(LOOSE)); placed(false); d.focus(2); d.focus(); hl.forEach((e) => e.classList.remove('on', 'hot')); keys.press(false); cur.show(false); cur.to(92, 90); },
      async body(wait) {
        cur.show(true); hold(LOOSE); await wait(1100);
        keys.press(true); hl.forEach((e) => e.classList.add('on')); hl[2].classList.add('hot'); await wait(600);
        css(c, box(OVER)); hold(OVER); await wait(450); hl[2].classList.remove('hot'); hl[1].classList.add('hot'); await wait(900);
        // Let go: the window fills the zone.
        cur.click(); hl.forEach((e) => e.classList.remove('on', 'hot')); keys.press(false); css(c, box(Z1)); placed(true); await wait(450); d.focus(2); await wait(650);
        cur.show(false); await wait(400);
      },
    };
  },

  dock(sc, root) {
    const loose = win('w7 p1'), LOOSE = [56, 30, 30, 44];
    sc.append(win('w1 p1', Z0), win('w2 p2', Z1), win('w5 p3', Z2), loose);
    const d = dock(root, [['w1'], ['w2', 'w7'], ['w5']], ['w7', 'w6']);
    const slot = d.groups[1].querySelectorAll('.ic')[1], source = d.groups[3].querySelector('.ic');
    const fly = h('<u class="fly w7"></u>');
    sc.append(fly);
    const cur = cursor(sc);
    const move = (p) => { cur.to(...p); css(fly, { left: p[0] + '%', top: p[1] + '%' }); };
    return {
      reset() {
        css(loose, { ...box(LOOSE), zIndex: 3 }); fly.style.opacity = 0; source.className = 'ic'; slot.className = 'ic gone';
        d.focus(1); cur.show(false); move([80, 80]);
      },
      async body(wait) {
        cur.show(true); await wait(500);
        // A click on a window: its zone gets the focus, and the light goes to its group.
        cur.to(60, 12); await wait(1000); cur.click(); d.focus(2); await wait(1300);
        // An icon in no zone is dragged into the zone's group: a place opens, and the app's window goes to the zone.
        move(at(sc, source)); await wait(1100);
        fly.style.opacity = 1; source.className = 'ic gone'; slot.className = 'ic gap'; await wait(500);
        d.focus(2); move(at(sc, slot)); await wait(1200);
        slot.className = 'ic'; fly.style.opacity = 0; cur.click(); css(loose, box(Z1)); await wait(1200);
        cur.show(false); await wait(500);
      },
    };
  },

  stack(sc, root) {
    sc.append(win('w1 p1', Z0), win('w5 p3', Z2));
    const s = pile(sc, Z1, ['w2 p2', 'w3 p1', 'w4 p3']), d = dock(root, [['w1'], ['w2', 'w3', 'w4'], ['w5']], ['w6']), cur = cursor(sc);
    const open = held(root, 'open'), next = held(root, 'next'), ret = held(root, 'ret');
    const press = async (wait, key, then) => { key.press(true); await wait(250); then(); await wait(450); key.press(false); await wait(700); };
    return {
      reset() { s.front(0); s.frame(-1); s.gather(); d.focus(2); d.raise(2, false); [open, next, ret].forEach((k) => k.press(false)); cur.show(false); cur.to(80, 80); },
      async body(wait) {
        await wait(700);
        // With the keys: the zone's windows side by side inside the zone, the arrow keys move the frame, Return brings the framed one forward.
        await press(wait, open, () => s.spread()); await wait(300);
        await press(wait, next, () => s.frame(0)); await press(wait, next, () => s.frame(1));
        await press(wait, ret, () => { s.frame(-1); s.front(1); s.gather(); }); await wait(700);
        // With the pointer: the zone's number in the Dock, then a click on a window.
        cur.show(true); cur.to(...at(sc, d.head(2))); await wait(900); d.raise(2, true); await wait(600); cur.click(); s.spread(); await wait(1100);
        d.raise(2, false); cur.to(...at(sc, s.wins[2])); await wait(900); s.frame(2); await wait(500); cur.click(); s.frame(-1); s.front(2); s.gather(); await wait(1000);
        cur.show(false); await wait(300);
      },
    };
  },

  grid(sc, root) {
    const piles = [pile(sc, Z0, ['w1 p1', 'w7 p3'], true), pile(sc, Z1, ['w2 p2', 'w3 p1', 'w4 p3']), pile(sc, Z2, ['w5 p3', 'w6 p1'])];
    // The search bar takes its room under the zones, just above the Dock; they make place for it.
    const rooms = [Z0, Z1, Z2].map((r) => [r[0], r[1] * 0.9, r[2], r[3] * 0.9]);
    const bar = h('<div class="find"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="3" stroke-linecap="round"><circle cx="10" cy="10" r="6.5"/><path d="M15 15l6 6"/></svg><span></span><em>3 zones · 7 windows</em></div>');
    sc.append(bar);
    const d = dock(root, [['w1', 'w7'], ['w2', 'w3', 'w4'], ['w5', 'w6']], []);
    const text = bar.querySelector('span'), wins = piles.flatMap((p) => p.wins), found = piles[2].wins[1];
    const open = held(root, 'open'), ret = held(root, 'ret');
    const type = (t) => { text.textContent = t || 'Search windows'; text.classList.toggle('typed', !!t); wins.forEach((w) => w.classList.toggle('dim', !!t && w !== found)); piles[2].frame(t ? 1 : -1); };
    return {
      reset() { piles.forEach((p) => { p.front(0); p.gather(); }); type(''); d.focus(2); bar.classList.remove('show'); open.press(false); ret.press(false); },
      async body(wait) {
        await wait(700);
        open.press(true); await wait(250); piles.forEach((p, i) => p.spread(rooms[i])); bar.classList.add('show'); await wait(450); open.press(false); await wait(1300);
        for (const t of ['r', 're', 'rep', 'repo', 'repor', 'report']) { type(t); await wait(170); }
        await wait(1100);
        ret.press(true); await wait(250); type(''); piles[2].front(1); d.focus(3); piles.forEach((p) => p.gather()); bar.classList.remove('show'); await wait(450); ret.press(false); await wait(900);
      },
    };
  },

  focus(sc, root) {
    const big = win('w5 p3', Z2), d = dock(root, [['w1'], ['w2'], ['w5']], ['w6']);
    sc.append(win('w1 p1', Z0), win('w2 p2', Z1), big);
    const fo = h('<div class="fo"></div>');
    sc.append(fo);
    // The frame does not travel: it shows round the zone the focus reached and fades.
    const flash = async (wait, n, r) => { d.focus(n); css(fo, { ...box(r), opacity: 1 }); await wait(500); fo.style.opacity = 0; };
    const l = held(root, 'l'), k = held(root, 'k'), ret = held(root, 'ret');
    const press = async (wait, key, then) => { key.press(true); await wait(250); await then(); await wait(450); key.press(false); await wait(900); };
    return {
      reset() { d.focus(1); fo.style.opacity = 0; css(big, { ...box(Z2), zIndex: 1 }); [l, k, ret].forEach((x) => x.press(false)); },
      async body(wait) {
        await wait(800);
        await press(wait, l, () => flash(wait, 2, Z1));
        await press(wait, k, () => flash(wait, 3, Z2));
        // Enlarged for a while, then back in its zone.
        await press(wait, ret, () => css(big, { ...box(WIDE), zIndex: 9 }));
        await wait(1400);
        css(big, box(Z2)); await wait(1500);
      },
    };
  },

  beyond(sc, root) {
    const clip = h('<div class="clip"></div>'), strip = h('<div class="strip"></div>');
    const R0 = tall(101.6, 46.4), R1 = tall(149.6, 48.8);
    strip.append(win('w1 p1', Z0), win('w2 p2', Z1), win('w5 p3', Z2), win('w6 p3', R0), win('w7 p1', R1));
    clip.append(strip); sc.append(clip);
    const d = dock(root, [['w1'], ['w2'], ['w5'], ['w6'], ['w7']], ['w3'], [1, 2, 3, '+1', '+2']);
    const right = held(root, 'right'), left = held(root, 'left'), keys = held(root, 'scroll'), pad = touch(root);
    const go = (away, ms) => { css(strip, { transitionDuration: ms + 'ms', transform: `translateX(${away ? -100 : 0}%)` }); d.view(...(away ? [4, 5] : [1, 3]), ms); };
    return {
      reset() { d.focus(1); go(false, 0); [right, left, keys].forEach((k) => k.press(false)); pad.show(false); pad.down(false); pad.move(3, 0); },
      async body(wait) {
        // First the keys alone: one press, one zone-width over.
        await wait(700);
        right.press(true); await wait(260); go(true, 1500); await wait(1700); right.press(false); await wait(1000);
        left.press(true); await wait(260); go(false, 1500); await wait(1700); left.press(false); await wait(900);
        // Then the same, held on and scrolled with two fingers.
        keys.press(true); pad.show(true); await wait(800);
        pad.down(true); await wait(250);
        pad.move(-4, 1600); go(true, 1600); await wait(1500); await wait(500);
        pad.down(false); await wait(1500);
        pad.move(-3, 0); await wait(80); pad.down(true); await wait(250);
        pad.move(4, 1600); go(false, 1600); await wait(1500); await wait(400);
        pad.down(false); keys.press(false); pad.show(false); await wait(300);
      },
    };
  },

  editor(sc, root) {
    sc.classList.add('canvas');
    // The layout is saved when the editor closes: until then the Dock shows the zone there was.
    dock(root, [['w1', 'w2', 'w5']], ['w6']);
    const mk = (n) => { const z = h(`<div class="z"><b>${n}</b><span></span></div>`); sc.append(z); return z; };
    const line = (cls) => { const l = h(`<div class="ln ${cls}"><i></i></div>`); sc.append(l); return l; };
    const A = mk(1), B = mk(2), C = mk(3), v = line('v'), across = line('a'), cur = cursor(sc);
    // A zone says its size in points, and its share while a line that stands on one is dragged.
    const put = (z, r, share = '') => { css(z, { ...box(r), opacity: 1 }); z.lastChild.textContent = `${Math.round(r[2] * 15.6)} × ${Math.round(r[3] * 7.9)}`; z.lastChild.dataset.share = share; };
    return {
      reset() {
        put(A, WIDE); put(B, tall(41.2, 57.2)); put(C, Z2); [B, C, v, across].forEach((e) => { e.style.opacity = 0; });
        css(v, { left: '40.4%', top: '3.2%', height: '93.6%' }); v.classList.remove('step'); css(across, { left: '41.2%', top: '60.2%', width: '57.2%' });
        cur.show(false); cur.to(40.4, 30);
      },
      async body(wait) {
        cur.show(true); cur.to(40.4, 40); await wait(900); cur.click(); await wait(250);
        put(A, Z0); put(B, tall(41.2, 57.2)); v.style.opacity = 1; await wait(1100);
        cur.to(70, 60); await wait(1000); cur.click(); await wait(250);
        put(B, Z1); put(C, Z2); across.style.opacity = 1; await wait(1100);
        // The line is dragged by its handle until it sticks at a third.
        cur.to(40.4, 50); await wait(1000);
        cur.to(34.1, 50); v.style.left = '34.1%'; css(across, { left: '34.9%', width: '63.5%' });
        put(A, tall(1.6, 31.7), '1/3'); put(B, [34.9, 3.2, 63.5, 55.4]); put(C, [34.9, 61.8, 63.5, 35]); await wait(900); v.classList.add('step'); await wait(1000);
        A.lastChild.dataset.share = ''; cur.show(false); await wait(300);
      },
    };
  },

  scenes(sc, root) {
    const THREE = [tall(1.6, 31.2), tall(34.4, 31.2), tall(67.2, 31.2)];
    const wins = [win('w1 p1'), win('w2 p2'), win('w5 p3')];
    sc.append(...wins);
    const d = dock(root, [['w1'], ['w2'], ['w5']], ['w6']);
    const menu = h('<div class="menu"><div class="more">Scene</div><hr><div>Edit Layout</div><hr><div>Quit</div></div>'), sub = h('<div class="menu"><div>Default</div><div>Scene 2</div></div>');
    sc.append(menu, sub);
    const cur = cursor(sc), scene = menu.firstChild, rows = sub.children;
    const mark = (n) => [...rows].forEach((r, i) => r.classList.toggle('tick', i === n));
    const lay = (zones) => wins.forEach((w, i) => css(w, box(zones[i])));
    return {
      reset() {
        lay([Z0, Z1, Z2]); d.focus(1); mark(0); [menu, sub].forEach((m) => m.classList.remove('show')); [scene, ...rows].forEach((r) => r.classList.remove('on')); d.button.classList.remove('on');
        const x = at(sc, d.button)[0]; menu.style.left = `calc(${x}% - 2cqw)`; sub.style.left = `calc(${x}% + 16cqw)`; cur.show(false); cur.to(50, 60);
      },
      async body(wait) {
        cur.show(true); await wait(300); cur.to(...at(sc, d.button)); await wait(900); d.button.classList.add('on'); await wait(300); cur.click(); menu.classList.add('show'); await wait(900);
        cur.to(...at(sc, scene)); await wait(900); scene.classList.add('on'); sub.classList.add('show'); await wait(700);
        cur.to(...at(sc, rows[1])); await wait(900); rows[1].classList.add('on'); await wait(500); cur.click(); await wait(300);
        mark(1); [menu, sub].forEach((m) => m.classList.remove('show')); d.button.classList.remove('on'); lay(THREE); await wait(400); cur.show(false); await wait(1600);
      },
    };
  },
};

function runner(root, demo) {
  const reduce = matchMedia('(prefers-reduced-motion: reduce)').matches;
  if (reduce) root.classList.add('static');
  let gen = 0, visible = false;
  const jump = (fn) => { root.classList.add('nt'); fn(); void root.offsetWidth; root.classList.remove('nt'); };
  const start = async () => {
    const my = ++gen;
    const wait = (ms) => new Promise((res, rej) => setTimeout(() => (visible && my === gen ? res() : rej(new Error('stop'))), reduce ? 0 : ms));
    try {
      do { jump(() => demo.reset()); await wait(80); await demo.body(wait); await wait(2200); } while (!reduce);
    } catch (e) { /* scrolled out of view: the next time it is visible it starts again */ }
  };
  // Until it is seen a demo stands in its first state, not with its loose windows in the corner.
  jump(() => demo.reset());
  new IntersectionObserver((entries) => {
    visible = entries[0].isIntersecting;
    if (visible) start();
  }, { threshold: 0.4 }).observe(root);
}

document.querySelectorAll('[data-demo]').forEach((root) => {
  const sc = frame(root);
  runner(root, demos[root.dataset.demo](sc, root));
});
