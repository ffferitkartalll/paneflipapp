// The "try it" desktop: a pretend Mac on which PaneFlip is opened for the first time. This file has its displays, windows, Dock and Mission Control;
// play-editor.js the layout editor and the lines between zones, play-settings.js the Settings window, play-start.js the start and the row of buttons.
// The words of the app come from its own string catalog (the `app.` keys of i18n/), so the demo speaks the language of the page.
const PF = (() => {
  const root = document.querySelector('[data-play]'), M = PFModel;
  const t = (key, english) => i18n.t(key, english);
  // A string of the app, by its English text, with its %@ and %lld filled in.
  const T = (english, ...values) => { let i = 0; return t('app.' + english, english).replace(/%(?:(\d)\$)?(?:@|lld)/g, (_, n) => values[n ? n - 1 : i++]); };
  // E('div.a.b', { onclick, title }, child, 'text')
  function E(tag, props = {}, ...kids) {
    const [name, ...cls] = tag.split('.'), el = document.createElement(name);
    if (cls.length) el.className = cls.join(' ');
    for (const [k, v] of Object.entries(props)) {
      if (k.startsWith('on')) el.addEventListener(k.slice(2), v);
      else if (k in el) el[k] = v;
      else if (v != null && v !== false) el.setAttribute(k, v);
    }
    el.append(...kids.flat().filter((k) => k != null && k !== false));
    return el;
  }
  const still = matchMedia('(prefers-reduced-motion: reduce)').matches;
  const dir = () => document.documentElement.dir || 'ltr';

  // MARK: The pretend Mac
  const GLYPHS = {
    text: 'M5 6h14M5 11h14M5 16h9', web: 'M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM3 12h18M12 3c5 5 5 13 0 18M12 3c-5 5-5 13 0 18', files: 'M3 7h7l2 2h9v10H3z', chat: 'M4 5h16v11H10l-5 4v-4H4z',
    pictures: 'M4 5h16v14H4zM4 16l5-5 4 4 3-3 4 4', tables: 'M4 5h16v14H4zM4 10h16M4 14.5h16M10 5v14', player: 'M8 5l11 7-11 7z', shell: 'M4 6l6 6-6 6M12 18h8',
  };
  const APPS = [
    { id: 'files', cls: 'w2', name: () => t('play.app.files', 'Files') }, { id: 'web', cls: 'w3', name: () => t('play.app.web', 'Web Browser') },
    { id: 'text', cls: 'w1', name: () => t('play.app.text', 'Text Editor') }, { id: 'tables', cls: 'w4', name: () => t('play.app.tables', 'Tables') },
    { id: 'chat', cls: 'w7', name: () => t('play.app.chat', 'Chat') }, { id: 'pictures', cls: 'w5', name: () => t('play.app.pictures', 'Pictures') },
    { id: 'player', cls: 'w6', name: () => t('play.app.player', 'Player') }, { id: 'shell', cls: 'w8', name: () => t('play.app.shell', 'Command Line') },
  ];
  const app = (id) => APPS.find((a) => a.id === id);
  const WINDOWS_AT_START = [
    ['files', () => t('play.win.projects', 'Projects'), 160, 120, 1150, 760], ['web', () => t('play.win.news', 'News'), 1180, 60, 1500, 900], ['web', () => t('play.win.maps', 'City map'), 1480, 260, 1400, 860],
    ['text', () => t('play.win.report', 'Yearly report'), 2540, 90, 1050, 820], ['text', () => t('play.win.notes', 'Meeting notes'), 2760, 330, 980, 800], ['tables', () => t('play.win.budget', 'Budget'), 3380, 130, 1250, 780],
    ['chat', () => t('play.win.team', 'Team'), 4180, 420, 820, 760], ['pictures', () => t('play.win.holiday', 'Holiday'), 420, 520, 1200, 720], ['player', () => t('play.win.playlist', 'Playlist'), 3560, 640, 900, 580],
    ['shell', () => t('play.win.build', 'Build'), 1960, 560, 1000, 640],
  ];
  // The usable area is the display less its menu bar and Dock.
  const display = (id, name, w, h, x, y) => ({ id, name, w, h: h - 120, full: h, x, y, on: true, layouts: [M.layout()], offset: 0 });
  const SETTINGS = { restoreSize: true, navigation: true, stopAtZones: false, focusLight: true, hideClosed: false, speed: 2, method: 0, capsLock: false, login: false, ignored: [] };
  const KEYS = {
    edges: ['Control', 'Alt'], snap: ['Control', 'Alt'], enlarge: ['Control', 'Alt', 'Enter'], zoneWindows: ['Control', 'Alt', 'Tab'], windowScroll: ['Control', 'Alt'], undo: ['Control', 'Alt', 'Backspace'], closeNotice: ['Control', 'Alt', 'Escape'],
    up: ['Control', 'Alt', 'KeyI'], left: ['Control', 'Alt', 'KeyJ'], down: ['Control', 'Alt', 'KeyK'], right: ['Control', 'Alt', 'KeyL'], grid: ['Control', 'Alt', 'Meta', 'Tab'],
    scrollRight: ['Control', 'Alt', 'Meta', 'ArrowRight'], scrollLeft: ['Control', 'Alt', 'Meta', 'ArrowLeft'], stripScroll: ['Control', 'Alt', 'Meta'],
  };
  // With Caps Lock as a modifier key ⌃⌥ is ⇪ and ⌃⌥⌘ is ⇪⇧ (StandardShortcuts).
  const standardKeys = (caps) => Object.fromEntries(Object.entries(KEYS).map(([k, v]) => [k, caps ? ['CapsLock', ...(v.includes('Meta') ? ['Shift'] : []), ...v.filter((c) => !['Control', 'Alt', 'Meta'].includes(c))] : v]));

  let S;
  const scene = () => S.scenes.find((s) => s.id === S.active);
  const newScene = () => ({ id: M.layout().id, name: '', layouts: {}, moves: {}, stacks: {}, back: {} });
  function fresh() {
    const main = display('main', () => t('play.display.wide', 'Wide display'), 5120, 1440, 0, 0), side = display('side', () => t('play.display.small', 'Small display'), 1920, 1080, 3200, -1080);
    side.on = false;
    const first = newScene();
    S = {
      running: false, granted: { sip: false, boot: false, access: false }, displays: [main, side], scenes: [first], active: first.id, set: { ...SETTINGS }, keys: standardKeys(false), desk: null, version: '2.1', top: 20, focus: 'w9', history: [],
      wins: WINDOWS_AT_START.map(([a, title, x, y, w, h], i) => ({ id: 'w' + i, app: a, title, disp: 'main', rect: [x, y, w, h], z: i + 1, state: 'open' })), quit: new Set(), fold: { all: false, but: new Set() }, sticky: new Set(), pressed: new Set(), gone: {}, updating: 'idle',
      mc: null, big: null, edges: null, launcher: null, drag: null, notice: null, pointer: null,
    };
  }
  fresh();

  // MARK: What is where
  const shown = () => S.displays.filter((d) => d.on);
  const layoutOf = (d, sc = scene()) => d.layouts.find((l) => l.id === sc.layouts[d.id]) ?? d.layouts[0];
  const win = (id) => S.wins.find((w) => w.id === id);
  const stack = (zone) => (scene().stacks[zone] ??= []);
  const zoneOf = (id) => Object.keys(scene().stacks).find((z) => scene().stacks[z].includes(id)) ?? null;
  // The zone's place, its display and its number; null once it is gone.
  function zoneInfo(zone) {
    for (const d of shown()) { const l = layoutOf(d), z = zone && M.laid(l, d.w, d.h).find((k) => k.id === zone); if (z) return { d, l, z, label: M.label(l, zone) }; }
    return null;
  }
  const live = (zone) => stack(zone).map(win).filter((w) => w.state === 'open');
  const front = (list) => list.reduce((p, w) => (!p || w.z > p.z ? w : p), null);
  const appsOf = (zone) => [...new Set(stack(zone).map((id) => win(id).app))];
  const zonesOfApp = (id) => Object.keys(scene().stacks).filter((z) => appsOf(z).includes(id) && zoneInfo(z));
  const focusedZone = () => { const w = win(S.focus); return w?.state === 'open' ? zoneOf(w.id) : null; };
  const inView = (d, z) => z.rect[0] < (d.offset + 1) * d.w - 1 && z.rect[0] + z.rect[2] > d.offset * d.w + 1;
  const local = (d, r) => [r[0] - d.offset * d.w, ...r.slice(1)];
  const part = (d, [x, y, w, h]) => ({ left: (x / d.w) * 100 + '%', top: (y / d.h) * 100 + '%', width: (w / d.w) * 100 + '%', height: (h / d.h) * 100 + '%' });
  const zoneAt = (d, p) => M.laid(layoutOf(d), d.w, d.h).find((z) => M.contains(local(d, z.rect), p));

  // MARK: The page
  const view = E('div.play-view', { tabIndex: 0, role: 'application' }), desks = E('div.desks'), inner = E('div.desks-in'), over = E('div.over'), tip = E('p.play-tip', { dir: 'auto', 'aria-live': 'polite' }), bar = E('div.play-controls');
  desks.append(inner);
  view.append(desks, over);
  root.replaceChildren(view, tip, bar);
  view.classList.toggle('still', still);
  const pages = {};   // the elements of each display
  function page(d) {
    if (pages[d.id]) return pages[d.id];
    const el = E('div.desk', { 'data-display': d.id }), menu = E('div.menubar', {}, E('b'), E('span')), screen = E('div.area'), box = E('div.dockbox'), marks = E('div.layer'), layer = E('div.layer.top');
    css(el, { width: (d.w / S.displays[0].w) * 100 + '%', marginLeft: (d.x / S.displays[0].w) * 100 + '%', aspectRatio: `${d.w} / ${d.full}` });
    screen.append(marks, layer);
    el.append(menu, screen, box);
    return (pages[d.id] = { el, menu, screen, box, marks, layer });
  }
  const els = {};
  const picture = (id) => h(`<svg viewBox="0 0 24 24"><path d="${GLYPHS[id]}"/></svg>`);
  const glyph = (id) => E(`u.${app(id).cls}`, {}, picture(id));
  const control = (el, name, role = 'button') => { el.tabIndex = 0; el.setAttribute('role', role); el.setAttribute('aria-label', name); };
  const windowEl = (w) => (els[w.id] ??= E(`div.pw.${app(w.app).cls}`, { 'data-win': w.id },
    E('div.bar', {}, E('button.shut', { type: 'button', 'data-do': 'close' }), E('button.mini', { type: 'button', 'data-do': 'min' }), E('span')), E('div.body', {}, picture(w.app)), E('div.name')));

  // MARK: Mission Control
  // The cards of a zone: as large as they fit in its room, row by row.
  function cards(d, z, [x, y, w, h2]) {
    const list = live(z.id), n = list.length;
    let best = [0, 1];
    for (let c = 1; c <= n; c++) { const k = Math.min(w / c / z.rect[2], h2 / Math.ceil(n / c) / z.rect[3]); if (k > best[0]) best = [k, c]; }
    const k = best[0] * 0.86, c = best[1], rows = Math.ceil(n / c);
    return list.map((one, i) => {
      const row = Math.floor(i / c), inRow = row === rows - 1 ? n - row * c : c, cx = x + (w * ((i % c) + 0.5)) / inRow, cy = y + (h2 * (row + 0.5)) / rows;
      return { id: one.id, d, zone: z.id, k, rect: [cx - (z.rect[2] * k) / 2, cy - (z.rect[3] * k) / 2, z.rect[2], z.rect[3]], middle: [cx, cy] };
    });
  }
  function allCards() {
    if (!S.mc) return [];
    return shown().flatMap((d) => M.laid(layoutOf(d), d.w, d.h).filter((z) => S.mc.zone === null || z.id === S.mc.zone).flatMap((z) => {
      const [x, y, w, h2] = z.rect, foot = S.mc.zone === null && S.mc.bar === d.id ? 170 : 0;   // the room of the search bar
      return cards(d, z, [x, y * (1 - foot / d.h), w, h2 * (1 - foot / d.h)]);
    }));
  }
  function openMC(zone, d = pointerDisplay()) {
    if (S.mc) { const same = S.mc.zone === zone; closeMC(); if (same) return; }
    if (!S.running || S.editing) return;
    const filled = (z) => zoneInfo(z) && live(z).length;
    if (zone ? !filled(zone) : !Object.keys(scene().stacks).some(filled)) return;
    if (zone) reveal(zone);
    endEdges();
    const focus = focusedZone();
    S.mc = { zone, bar: d.id, query: '', sel: focus && (!zone || focus === zone) ? S.focus : null, hits: [] };
    S.launcher = null;
    render();
    view.focus({ preventScroll: true });
  }
  function closeMC() { S.mc = null; render(); }
  function choose(id) { S.mc = null; raise(id); render(); }
  function type(query) {
    S.mc.query = query;
    S.mc.hits = M.search(query, allCards().map((c) => ({ id: c.id, title: win(c.id).title(), app: app(win(c.id).app).name() })));
    if (query) S.mc.sel = S.mc.hits[0] ?? null;
    if (S.mc.sel) reveal(zoneOf(S.mc.sel));
    render();
  }
  // Left and Right go on to the cards beyond the edges and to the next display; Up and Down stay among the cards in sight.
  function stepCard(to) {
    const all = allCards().filter((c) => !S.mc.query || S.mc.hits.includes(c.id)), desk = frames();
    const place = (c) => [desk[c.d.id][0] + c.middle[0] - c.d.offset * c.d.w, desk[c.d.id][1] + c.middle[1]];
    const seen = (c) => c.middle[0] > c.d.offset * c.d.w && c.middle[0] < (c.d.offset + 1) * c.d.w;
    const from = all.find((c) => c.id === S.mc.sel);
    if (!from) { S.mc.sel = (all.find(seen) ?? all[0])?.id ?? null; return render(); }
    const [x, y] = place(from), side = to === 'left' || to === 'right', sign = to === 'left' || to === 'up' ? -1 : 1;
    const nearest = (list) => list.map((c) => { const [a, b] = place(c), along = (side ? a - x : b - y) * sign; return { c, along, cost: along + 2 * Math.abs(side ? b - y : a - x) }; })
      .filter((k) => k.along > 1).sort((p, q) => p.cost - q.cost)[0]?.c;
    const own = all.filter((c) => c.d === from.d), next = nearest(own.filter(seen)) ?? (side ? nearest(own) : undefined) ?? nearest(all.filter((c) => c.d !== from.d && seen(c)));
    if (!next) return;
    S.mc.sel = next.id;
    if (side) reveal(next.zone);
    render();
  }

  // MARK: Doing things
  function raise(id) {
    const w = win(id);
    w.state = 'open';
    S.quit.delete(w.app);
    w.z = ++S.top;
    S.focus = id;
    reveal(zoneOf(id));
  }
  const restsOf = (d) => M.rests(layoutOf(d), S.set.stopAtZones);
  const nearestRest = (d) => restsOf(d).reduce((p, r) => (Math.abs(r - d.offset) < Math.abs(p - d.offset) ? r : p));
  // Brings the screen of a zone into view.
  function reveal(zone) { const i = zoneInfo(zone); if (i && !(i.z.rect[0] >= i.d.offset * i.d.w - 1 && i.z.rect[0] + i.z.rect[2] <= (i.d.offset + 1) * i.d.w + 1)) i.d.offset = i.z.at; }
  function scroll(steps, d = pointerDisplay()) {
    const rests = restsOf(d), to = rests.indexOf(nearestRest(d)) + steps;
    d.offset = rests[Math.min(Math.max(to, 0), rests.length - 1)];
    S.launcher = null;
    render();
  }
  function detach(id) { const z = zoneOf(id); if (z) scene().stacks[z] = stack(z).filter((k) => k !== id); }
  const ignored = (w) => S.set.ignored.includes(w.app);
  function snap(id, zone, { at, log = true } = {}) {
    const w = win(id);
    if (ignored(w)) return;
    const before = zoneOf(id), index = before ? stack(before).indexOf(id) : 0;
    detach(id);
    stack(zone).splice(at ?? (before === zone ? index : stack(zone).length), 0, id);
    if (w.state === 'open') { w.z = ++S.top; S.focus = id; }
    if (log && before !== zone) remember({ kind: 'added', id, zone, before, index, rect: w.rect, disp: w.disp });
  }
  // A window leaves its zone: it gets back the size it had, held at the same part of it (`point`: the place, then the part).
  function takeOut(id, point, d) {
    const w = win(id), zone = zoneOf(id), info = zoneInfo(zone), change = { kind: 'removed', id, zone, before: zone, index: stack(zone).indexOf(id), rect: w.rect, disp: w.disp };
    detach(id);
    const size = S.set.restoreSize ? w.rect.slice(2) : info.z.rect.slice(2);
    w.disp = (d ?? info.d).id;
    w.rect = [...(point ? [point[0] - size[0] * point[2], point[1] - Math.min(size[1] * point[3], 60)] : w.rect.slice(0, 2)), ...size];
    keepIn(w);
    remember(change);
  }
  const remember = (change) => { S.history.push(change); notice(change); };
  // A window in no zone always keeps a part of itself on its display.
  function keepIn(w) {
    const d = S.displays.find((k) => k.id === w.disp), [x, y, a, b] = w.rect, wide = Math.min(a, d.w), high = Math.min(b, d.h);
    w.rect = [Math.min(Math.max(x, 200 - wide), d.w - 200), Math.min(Math.max(y, 0), d.h - 100), wide, high];
  }
  // The windows of an app go to a zone together, at a place among its apps.
  function putApp(id, zone, place, from = null) {
    if (S.set.ignored.includes(id)) return;
    const ids = S.wins.filter((w) => w.app === id && zoneOf(w.id) === from).map((w) => w.id), apps = appsOf(zone).filter((a) => a !== id), next = apps[place ?? apps.length];
    for (const k of ids) { const list = stack(zone), i = next ? list.findIndex((m) => win(m).app === next) : -1; snap(k, zone, { at: i < 0 ? list.length : i }); }
    reveal(zone);
    render();
  }
  function dropApp(id, zone) { stack(zone).filter((k) => win(k).app === id).forEach((k) => takeOut(k)); render(); }
  function undo() {
    let c;
    while ((c = S.history.pop())) {
      if (c.kind === 'enlarged') { if (S.big?.id !== c.id) continue; clearTimeout(S.big.timer); S.big = null; break; }
      const w = win(c.id);
      if (c.before && zoneInfo(c.before)) { snap(c.id, c.before, { at: c.index, log: false }); reveal(c.before); w.rect = c.rect; w.disp = c.disp; break; }
      if (c.kind === 'added' && !c.before) { detach(c.id); w.rect = c.rect; w.disp = shown().some((d) => d.id === c.disp) ? c.disp : 'main'; break; }
    }
    hideNotice();
    render();
  }
  function enlarge() {
    if (S.big) { const same = S.big.id === S.focus; endBig(); if (same) return; }
    const zone = focusedZone();
    if (!zone || S.mc) return;
    reveal(zone);
    S.big = { id: S.focus, timer: setTimeout(endBig, 15000) };
    render();
    remember({ kind: 'enlarged', id: S.focus, zone });
  }
  function endBig() { if (!S.big) return; clearTimeout(S.big.timer); S.big = null; if (S.notice?.kind === 'enlarged') hideNotice(); render(); }
  // The displays as they stand on the desk: as the visitor set them, else as the system has them.
  const frames = () => Object.fromEntries(shown().map((d) => { const [x, y] = S.desk?.[d.id] ?? [d.x, d.y]; return [d.id, [x, y, d.w, d.full]]; }));
  function moveFocus(to) {
    if (S.mc || !S.set.navigation) return;
    const desk = frames(), under = S.pointer?.d.on && zoneAt(S.pointer.d, S.pointer.at)?.id, from = focusedZone() ?? (under && live(under).length ? under : null), here = zoneInfo(from);
    if (!here) return;
    const all = shown().flatMap((d) => M.laid(layoutOf(d), d.w, d.h).map((z, i) => ({ id: z.id, d, seen: inView(d, z), number: i + 1, rect: [z.rect[0] - d.offset * d.w + desk[d.id][0], z.rect[1] + desk[d.id][1], z.rect[2], z.rect[3]] })));
    const me = all.find((z) => z.id === from), full = all.filter((z) => z.id !== from && live(z.id).length), own = full.filter((z) => z.d === here.d);
    const next = M.neighbour(me, to, own.filter((z) => z.seen)) ?? (to === 'left' || to === 'right' ? M.neighbour(me, to, own) : undefined) ?? M.neighbour(me, to, full.filter((z) => z.d !== here.d && z.seen));
    if (!next) return;
    raise(front(live(next)).id);
    render();
    const { d, z } = zoneInfo(next), ring = E('div.flash');
    css(ring, part(d, local(d, z.rect)));
    page(d).layer.append(ring);
    setTimeout(() => ring.remove(), 900);
  }
  // Another layout on a display: its windows go to the zones that lie where theirs lay, or back to the ones they had in it.
  function useLayout(d, id) {
    const sc = scene(), old = layoutOf(d);
    if (old.id === id) return;
    const next = d.layouts.find((l) => l.id === id), map = M.moves(old, next), ids = M.zoneIDs(next), kept = (sc.back[old.id] = {});
    for (const zone of M.zoneIDs(old)) {
      for (const w of stack(zone)) { kept[w] = zone; const was = sc.back[id]?.[w]; stack(ids.includes(was) ? was : map[zone]).push(w); }
      delete sc.stacks[zone];
    }
    sc.layouts[d.id] = id;
    d.offset = 0;
  }
  // A layout was changed: the windows of a zone that is gone go to the zone that covers its middle, those of a removed screen to the default zone.
  function saveLayout(d, next) {
    const old = d.layouts.find((l) => l.id === next.id), alive = new Set(M.zoneIDs(next)), now = M.laid({ ...next, gap: 0, margin: 0 }, 1000, 1000);
    for (const z of M.laid(old, 1000, 1000)) {
      if (alive.has(z.id)) continue;
      const to = now.find((k) => M.contains(k.rect, M.middle(z.rect)))?.id ?? M.homeOf(next);
      for (const sc of S.scenes) if (sc.stacks[z.id]) { (sc.stacks[to] ??= []).push(...sc.stacks[z.id]); delete sc.stacks[z.id]; }
    }
    d.layouts = d.layouts.map((l) => (l === old ? next : l));
    d.offset = nearestRest(d);
    S.launcher = null;
  }
  // A layout is taken away: every scene that has it goes back to the display's first one, with its windows.
  function removeLayout(d, id) {
    const active = S.active;
    for (const sc of S.scenes) if (sc.layouts[d.id] === id) { S.active = sc.id; useLayout(d, d.layouts[0].id); }
    S.active = active;
    d.layouts = d.layouts.filter((l) => l.id !== id);
  }
  function useScene(id) {
    if (S.active === id) return;
    endBig();
    S.active = id;
    S.displays.forEach((d) => { d.offset = 0; });
    S.history = [];
    hideNotice();
  }
  function removeScene(id) { if (S.active === id) useScene(S.scenes[0].id); S.scenes = S.scenes.filter((s) => s.id !== id); }
  // A display is unplugged: its windows go to the zones the scene names, else to those that lie where theirs lay; plugged in again, they go back.
  function plug(d, on) {
    S.mc = null;
    endEdges();
    d.on = on;
    if (on) {
      for (const [id, zone] of Object.entries(S.gone)) if (zoneInfo(zone)?.d === d) { detach(id); stack(zone).push(id); }
      S.gone = {};
    } else {
      const other = shown()[0], map = M.moves(layoutOf(d), layoutOf(other)), ids = M.zoneIDs(layoutOf(other));
      for (const zone of M.zoneIDs(layoutOf(d))) for (const id of [...stack(zone)]) { const to = scene().moves[zone]; S.gone[id] = zone; detach(id); stack(ids.includes(to) ? to : map[zone]).push(id); }
      S.wins.filter((w) => w.disp === d.id).forEach((w) => { w.disp = other.id; keepIn(w); });
    }
    render();
  }
  function endEdges() { if (S.edges) { S.edges = null; if (S.notice?.kind === 'edges') hideNotice(); render(); } }

  // MARK: The notice
  let noticeEnd;
  const LINE = { added: 'The window %@ was placed in zone %@.', removed: 'The window %@ was removed from zone %@.', enlarged: 'The window %@ in zone %@ was enlarged to fill the screen.' };
  function notice(change) {
    if (S.mc || S.editing || !S.running || S.notice?.kind === 'edges') return;
    const info = zoneInfo(change.zone);
    S.notice = { d: info?.d ?? S.displays[0], label: info?.label, ...change };
    drawNotice();
    clearTimeout(noticeEnd);
    if (change.kind !== 'edges') noticeEnd = setTimeout(hideNotice, change.kind === 'enlarged' ? 15000 : 3000);
  }
  function hideNotice() { clearTimeout(noticeEnd); S.notice = null; drawNotice(); }
  function drawNotice() {
    view.querySelector('.notice')?.remove();
    const n = S.notice;
    if (!n || S.mc) return;
    const ring = (seconds) => { const r = h('<svg class="ring" viewBox="0 0 28 28"><circle cx="14" cy="14" r="12.5" pathLength="1"/></svg>'); r.style.setProperty('--for', seconds + 's'); return r; };
    const accent = (title, act, extra) => E('button.accent', { type: 'button', onclick: act }, title, extra);
    const el = E('div.notice', { dir: dir(), role: 'status' });
    if (n.kind === 'edges') {
      el.append(E('div', {}, E('span', {}, T('Zone edge editing is on.')), accent(T('Done'), endEdges)));
      if (S.edges.past.length) el.append(E('div', {}, E('span', {}, T('The zone edge was moved.')), accent(T('Undo'), PF.undoEdge)));
    } else {
      const [before, after] = T(LINE[n.kind], '\u0001', n.label).split('\u0001'), big = n.kind === 'enlarged';
      el.append(E('div', {}, E('span', {}, before, E('b', {}, win(n.id).title()), after), accent(T('Undo'), undo, big && ring(15)), !big && E('button.x', { type: 'button', 'aria-label': T('Close'), onclick: hideNotice }, '✕', ring(3))));
    }
    page(n.d).screen.append(el);
  }

  // MARK: Menus and dialogs
  const menus = [];
  const closeMenus = (from = 0) => menus.splice(from).forEach((m) => m.remove());
  // items: { title, tick, off, sub: [...], do } or null for a line; `x`, `y`: its corner on the page, or with `up` the corner it ends at.
  function menu(items, x, y, { up = false, depth = 0 } = {}) {
    closeMenus(depth);
    const openSub = (button, it) => { const r = button.getBoundingClientRect(); menu(it.sub, r.right - 4, r.top - 6, { depth: depth + 1 }); };
    const el = E('div.pmenu', { role: 'menu', dir: dir() }, items.map((it) => (it ? E('button', {
      type: 'button', role: it.tick === undefined ? 'menuitem' : 'menuitemradio', 'aria-checked': it.tick === undefined ? null : String(it.tick), disabled: !!it.off, className: it.tick ? 'tick' : it.sub ? 'more' : '',
      onpointerenter: (e) => { closeMenus(depth + 1); if (it.sub && e.pointerType === 'mouse') openSub(e.currentTarget, it); },
      onclick: (e) => { if (it.sub) return openSub(e.currentTarget, it); closeMenus(); view.focus({ preventScroll: true }); it.do(); },
    }, it.title) : E('hr'))));
    menus.push(el);
    over.append(el);
    const v = view.getBoundingClientRect(), m = el.getBoundingClientRect();
    css(el, { left: Math.max(4, Math.min(x - v.left, v.width - m.width - 4)) + 'px', top: Math.max(4, Math.min(y - v.top - (up ? m.height : 0), v.height - m.height - 4)) + 'px' });
    el.querySelector('button')?.focus({ preventScroll: true });
  }
  view.addEventListener('pointerdown', (e) => { if (menus.length && !e.target.closest('.pmenu')) { closeMenus(); e.stopPropagation(); } }, true);
  // buttons: [title, action, look]; with `field` ({ value, placeholder }) the actions get its text and Return takes the first one.
  function dialog(text, buttons, field) {
    const close = () => { el.remove(); view.focus({ preventScroll: true }); };
    const input = field && E('input', { type: 'text', value: field.value, placeholder: field.placeholder ?? '', maxLength: 60, 'aria-label': text });
    const el = E('div.veil', { onkeydown: (e) => { e.stopPropagation(); if (e.key === 'Escape') { e.preventDefault(); close(); } if (e.key === 'Enter' && e.target === input && !e.isComposing) { e.preventDefault(); close(); buttons[0][1](input.value.trim()); } } },
      E('div.alert', { role: 'alertdialog', 'aria-label': text, dir: dir() }, E('b', {}, text), input, E('div.row', {}, buttons.map(([title, act, look]) => E(`button.btn2${look ? '.' + look : ''}`, { type: 'button', onclick: () => { close(); act?.(input?.value.trim()); } }, title)))));
    over.append(el);
    (input ?? el.querySelector('button')).focus({ preventScroll: true });
  }

  // MARK: The Dock
  // The closed apps of a zone stand after its running ones, with a button between them that hides and shows them. `all` is the choice at the start, `but` the zones changed since.
  const folded = (zone) => S.fold.all !== S.fold.but.has(zone);
  const closedIn = (zone) => appsOf(zone).filter((a) => S.quit.has(a));
  const inBar = (zone) => [...appsOf(zone).filter((a) => !S.quit.has(a)), ...(folded(zone) ? [] : closedIn(zone))];
  function drawDock(d) {
    const { box } = page(d), l = layoutOf(d), ids = S.running ? M.zoneIDs(l) : [], free = APPS.map((a) => a.id).filter((a) => !S.running || !zonesOfApp(a).length), groups = [...ids.map(inBar), free], folds = ids.map((z) => closedIn(z).length > 0 && (folded(z) ? 'hidden' : 'shown')), second = d.id !== 'main';
    const sign = JSON.stringify([S.running, ids, ids.map((z) => M.label(l, z)), groups, folds, [...S.quit], document.documentElement.lang, APPS[0].name()]);
    if (box.sign !== sign) {
      const colours = (list) => list.map((a) => app(a).cls), settings = t('play.sysset', 'System Settings');
      box.replaceChildren();
      box.sign = sign;
      if (second && !S.running) return;   // the bar of another display is the app's
      box.dock = dock(box, groups.slice(0, -1).map(colours), colours(free), ids.map((z) => M.label(l, z)));
      box.firstChild.classList.toggle('plain', !S.running);
      // Another display's bar has its zones and nothing else between the buttons.
      if (second) [box.dock.groups.pop(), ...box.querySelectorAll('.sep, .trash')].forEach((k) => k.remove());
      box.dock.groups.forEach((g, i) => {
        const zone = ids[i] ?? '', head = g.querySelector('.head');
        head.dataset.zone = zone;
        control(head, zone ? `${T('Show the open windows in this zone')}: ${M.label(l, zone)}` : T('Show open windows in all zones'));
        g.querySelectorAll('.ic').forEach((ic, k) => {
          const id = groups[i][k];
          Object.assign(ic.dataset, { app: id, from: zone });
          ic.replaceChildren(glyph(id), E('span.lbl', {}, app(id).name()));
          ic.classList.toggle('ended', S.quit.has(id));
          control(ic, app(id).name());
        });
      });
      folds.forEach((fold, i) => {
        if (!fold) return;
        const el = E(`div.fold.${fold}`, { 'data-fold': ids[i] }, h('<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="3.4" stroke-linecap="round" stroke-linejoin="round"><path d="M15 5l-7 7 7 7"/></svg>'));
        control(el, `${T(fold === 'hidden' ? 'Show the closed apps in this zone' : 'Hide the closed apps in this zone')}: ${M.label(l, ids[i])}`);
        const g = box.dock.groups[i];
        g.insertBefore(el, g.querySelectorAll('.ic')[groups[i].filter((a) => !S.quit.has(a)).length] ?? null);
      });
      // As many zones as make it wider than its display: the whole Dock gets smaller, as the system's does.
      box.style.width = '';
      const wide = box.firstChild.offsetWidth / box.clientWidth;
      if (wide > 1) box.style.width = box.clientWidth / wide + 'px';
      const [start, end] = box.querySelectorAll('.tool');
      for (const [el, tool, name] of [[start, 'settings', 'PaneFlip'], [end, 'system', settings]]) { el.dataset.tool = tool; el.append(E('span.lbl', {}, name)); control(el, name); }
    }
    if (!S.running) return;
    const seen = M.laid(l, d.w, d.h).map((z, i) => (inView(d, z) ? i + 1 : 0)).filter(Boolean), [start, end] = box.querySelectorAll('.tool');
    box.dock.focus((S.set.focusLight && ids.indexOf(focusedZone()) + 1) || undefined);
    box.dock.view(seen[0], seen.at(-1), still ? 0 : 500);
    start.classList.toggle('on', !!S.settingsOpen);
    end.classList.toggle('on', !!S.systemOpen);
  }
  const numbered = (d) => M.zoneIDs(layoutOf(d)).map((zone) => ({ zone, title: T('Zone %@', M.label(layoutOf(d), zone)) }));
  function iconMenu(el) {
    const id = el.dataset.app, from = el.dataset.from || null, list = numbered(displayOf(el));
    const items = S.wins.filter((w) => w.app === id && w.state !== 'closed').map((w) => ({ title: w.title(), tick: w.id === S.focus, do: () => { raise(w.id); render(); } }));
    if (S.running && !S.set.ignored.includes(id)) items.push(null, ...(from
      ? [{ title: T('Remove From Zone'), do: () => dropApp(id, from) }, { title: T('Send To Another Zone'), off: list.length < 2, sub: list.filter((z) => z.zone !== from).map((z) => ({ title: z.title, do: () => putApp(id, z.zone, undefined, from) })) }]
      : [{ title: T('Add To Zone'), sub: list.map((z) => ({ title: z.title, do: () => putApp(id, z.zone) })) }]));
    items.push(null, { title: T('Quit'), off: S.quit.has(id), do: () => { S.quit.add(id); S.wins.filter((w) => w.app === id).forEach((w) => { w.state = 'closed'; }); S.focus = null; render(); } });
    return items[0] ? items : items.slice(1);
  }
  function dockMenu(el) {
    const r = el.getBoundingClientRect(), d = displayOf(el), { tool } = el.dataset, open = (items) => menu(items, r.left, r.top - 8, { up: true });
    if (el.dataset.app) open(iconMenu(el));
    else if (tool === 'settings') open([{ title: T('Scene'), sub: S.scenes.map((s) => ({ title: sceneTitle(s), tick: s.id === S.active, do: () => { useScene(s.id); render(); } })) }, null, { title: T('Edit Layout'), do: () => PF.edit(d, layoutOf(d).id) }, null, { title: T('Quit'), do: () => PF.quit() }]);
    else if (tool === 'system') open([{ title: T('Quit'), off: !S.systemOpen, do: () => PF.system(false) }]);
  }
  const sceneTitle = (s) => s.name || (S.scenes[0] === s ? T('Default') : T('Scene %lld', S.scenes.indexOf(s) + 1));
  const layoutTitle = (d, l) => l.name || (d.layouts[0] === l ? T('Default') : T('Layout %lld', d.layouts.indexOf(l) + 1));
  function clickIcon(id, from) {
    const own = S.wins.filter((w) => w.app === id && zoneOf(w.id) === from), open = own.filter((w) => w.state === 'open');
    if (open.length) raise(front(open).id); else own.forEach((w) => raise(w.id));
    render();
  }
  // A press on something of the Dock, by the pointer or the keyboard.
  function pressDock(el) {
    const { app: id, from, tool, zone, fold } = el.dataset;
    if (tool === 'settings') PF.settings(true);
    else if (tool === 'system') PF.system(!S.systemOpen);
    else if (id) clickIcon(id, from || null);
    else if (fold) {
      const byKey = el.matches(':focus');
      if (!S.fold.but.delete(fold)) S.fold.but.add(fold);
      render();
      if (byKey) root.querySelector(`[data-fold="${fold}"]`)?.focus({ preventScroll: true });
    }
    else if (S.running) openMC(zone || null, displayOf(el));
  }

  // MARK: Drawing
  function render() {
    const had = root.contains(document.activeElement), all = allCards(), focus = win(S.focus), drag = S.drag?.moved && S.drag.rect ? S.drag : null;
    for (const d of S.displays) if (!d.on) pages[d.id]?.el.remove();
    for (const d of shown()) {
      const p = page(d), l = layoutOf(d);
      if (!p.el.isConnected) inner.prepend(p.el);
      p.menu.firstChild.textContent = focus ? app(focus.app).name() : '';
      p.menu.lastChild.textContent = d.name();
      p.marks.replaceChildren(...(drag?.lit ? M.laid(l, d.w, d.h).filter((z) => inView(d, z)).map((z) => { const e = E(`div.hl.on${drag.hot === z.id ? '.hot' : ''}`); css(e, part(d, local(d, z.rect))); return e; }) : []));
      p.el.classList.toggle('mission', S.mc?.zone === null);
      const find = S.mc?.zone === null && S.mc.bar === d.id ? searchBar(all) : null, old = p.layer.querySelector('.find');
      if (old !== find) { old?.remove(); if (find) p.layer.append(find); }
      drawLauncher(d);
      drawDock(d);
    }
    for (const w of S.wins) {
      const el = windowEl(w), info = zoneInfo(zoneOf(w.id)), card = all.find((c) => c.id === w.id), dragged = drag?.id === w.id, d = dragged ? S.pointer.d : info?.d ?? S.displays.find((k) => k.id === w.disp), p = page(d);
      if (el.parentNode !== p.screen) p.screen.insertBefore(el, p.layer);
      const style = { transform: 'none', opacity: 1, pointerEvents: '', zIndex: w.z };
      let rect = info ? local(d, info.z.rect) : w.rect;
      if (card) { rect = local(d, card.rect); Object.assign(style, { transform: `scale(${card.k})` }); el.style.setProperty('--k', card.k); }
      else if (S.big?.id === w.id) { rect = M.inset([0, 0, d.w, d.h], layoutOf(d).margin); style.zIndex = 4000; }
      if (w.state !== 'open') Object.assign(style, { opacity: 0, pointerEvents: 'none', transform: 'translate(40%, 90%) scale(.2)' });
      if (dragged) { rect = drag.rect; style.zIndex = 6000; }
      css(el, { ...part(d, rect), ...style });
      const looks = { shown: card, sel: card && S.mc.sel === w.id, dim: card && S.mc.query && !S.mc.hits.includes(w.id), focused: w.id === S.focus && !S.mc, moving: dragged };
      for (const [name, on] of Object.entries(looks)) el.classList.toggle(name, !!on);
      el.inert = w.state !== 'open';
      el.querySelector('.bar span').textContent = el.querySelector('.name').textContent = w.title();
      control(el, [w.title(), app(w.app).name(), info && T('Zone %@', info.label)].filter(Boolean).join(', '), 'group');
      el.querySelector('.shut').setAttribute('aria-label', T('Close'));
      el.querySelector('.mini').setAttribute('aria-label', t('play.minimize', 'Minimize'));
    }
    if (S.mc) view.querySelector('.notice')?.remove(); else if (S.notice && !view.querySelector('.notice')) drawNotice();
    PF.drawEdges();
    PF.drawControls();
    if (had && !root.contains(document.activeElement)) view.focus({ preventScroll: true });
  }
  // One element for as long as Mission Control is open, so that typing in it is never interrupted.
  function searchBar(all) {
    const el = (S.mc.find ??= E('div.find.show', { dir: dir() }, h('<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="3" stroke-linecap="round"><circle cx="10" cy="10" r="6.5"/><path d="M15 15l6 6"/></svg>'),
      E('input', { type: 'text', placeholder: T('Search windows'), 'aria-label': T('Search windows'), oninput: (e) => type(e.target.value) }), E('em'), E('button', { type: 'button', 'aria-label': T('Close'), onclick: () => type('') }, '✕')));
    const [, input, count, clear] = el.children;
    if (input.value !== S.mc.query) input.value = S.mc.query;
    count.textContent = `${T('%lld zones', new Set(all.map((c) => c.zone)).size)} · ${T('%lld windows', all.length)}`;
    clear.hidden = !S.mc.query;
    return el;
  }

  // MARK: The launcher of an empty zone
  function drawLauncher(d) {
    const { layer } = page(d), zone = S.launcher, info = zoneInfo(zone), old = layer.querySelector('.launcher');
    if (info?.d !== d || live(zone).length) return old?.remove();
    const before = appsOf(zone), rest = APPS.filter((a) => !S.set.ignored.includes(a.id)).sort((p, q) => p.name().localeCompare(q.name())).map((a) => a.id);
    const sign = JSON.stringify([zone, before, rest, info.z.rect, d.offset]);
    if (old?.sign === sign) return;
    const tile = (id, placed) => E('div.tile', {}, E('button.open', { type: 'button', onclick: () => launch(id, zone) }, glyph(id), E('span', {}, app(id).name())),
      E(`button.badge${placed ? '.minus' : ''}`, { type: 'button', 'aria-label': `${placed ? T('Remove') : T('Add')}: ${app(id).name()}`, onclick: () => { if (placed) scene().stacks[zone] = stack(zone).filter((k) => win(k).app !== id); else reserve(id, zone); render(); } }, placed ? '−' : '+'));
    const el = E('div.launcher', { dir: dir() }, before.length > 0 && [E('h4', {}, T('Apps previously placed in this zone')), sortable(E('div.tiles', {}, before.map((id) => tile(id, true))), (from, to) => { reorder(zone, before[from], to); render(); })],
      E('h4', {}, T('All apps')), E('div.tiles', {}, rest.map((id) => tile(id, false))));
    el.sign = sign;
    css(el, part(d, local(d, info.z.rect)));
    if (old) old.replaceWith(el); else layer.append(el);
  }
  // Put on the list of a zone without being opened: closed windows wait there until the app is; an app with open windows brings them along.
  function reserve(id, zone) {
    const closed = S.wins.filter((w) => w.app === id && w.state !== 'open');
    if (closed.length) closed.forEach((w) => snap(w.id, zone, { log: false })); else launch(id, zone);
  }
  function launch(id, zone) {
    S.launcher = null;
    const own = S.wins.filter((w) => w.app === id), here = own.filter((w) => zoneOf(w.id) === zone);
    for (const w of here.length ? here : own) { w.state = 'open'; S.quit.delete(id); snap(w.id, zone); }
    render();
  }
  function reorder(zone, id, to) {
    const ids = stack(zone).filter((k) => win(k).app === id), list = stack(zone).filter((k) => !ids.includes(k)), next = appsOf(zone).filter((a) => a !== id)[to];
    list.splice(next ? list.findIndex((k) => win(k).app === next) : list.length, 0, ...ids);
    scene().stacks[zone] = list;
  }
  // The children of `box` are dragged to another place, by their .grip where they have one; done(from, to).
  function sortable(box, done) {
    box.addEventListener('pointerdown', (e) => {
      const items = [...box.children], from = items.findIndex((k) => k.contains(e.target)), item = items[from], grip = item?.querySelector('.grip');
      if (!item || e.button || (grip && !grip.contains(e.target))) return;
      let to = from, moved = false;
      follow(e, (m, x, y) => {
        if (!moved && Math.hypot(x, y) < 5) return;
        moved = true;
        item.classList.add('carried');
        item.style.translate = `${x}px ${y}px`;
        const near = items.map((k, i) => { const r = k.getBoundingClientRect(); return { i, far: k === item ? Infinity : Math.hypot(r.x + r.width / 2 - m.clientX, r.y + r.height / 2 - m.clientY), size: Math.max(r.width, r.height) / 2 }; }).sort((p, q) => p.far - q.far)[0];
        to = near.far < near.size ? near.i : from;
      }, (ok) => {
        item.style.translate = '';
        item.classList.remove('carried');
        if (!moved) return;
        swallowClick();
        if (ok && to !== from) done(from, to);
      });
    });
    return box;
  }
  // Follows one press to its end, wherever the pointer goes: step(event, x, y) with the way it went, then end(false when it was cut off).
  function follow(e, step, end) {
    const mine = (act) => (m) => { if (m.pointerId === e.pointerId) act(m); };
    const move = mine((m) => step(m, m.clientX - e.clientX, m.clientY - e.clientY));
    const up = mine((m) => { removeEventListener('pointermove', move); removeEventListener('pointerup', up); removeEventListener('pointercancel', up); end(m.type === 'pointerup', m); });
    addEventListener('pointermove', move); addEventListener('pointerup', up); addEventListener('pointercancel', up);
  }
  // The click that follows a drag is not a press on what was dragged.
  function swallowClick() {
    const eat = (c) => { c.stopPropagation(); c.preventDefault(); };
    addEventListener('click', eat, true);
    setTimeout(() => removeEventListener('click', eat, true));
  }

  // MARK: Keys
  const TOKEN = { ControlLeft: 'Control', ControlRight: 'Control', AltLeft: 'Alt', AltRight: 'Alt', ShiftLeft: 'Shift', ShiftRight: 'Shift', MetaLeft: 'Meta', MetaRight: 'Meta', OSLeft: 'Meta', OSRight: 'Meta' };
  const MODIFIERS = ['CapsLock', 'Control', 'Alt', 'Shift', 'Meta'];
  const down = (e) => new Set([...S.sticky, ...(e.ctrlKey ? ['Control'] : []), ...(e.altKey ? ['Alt'] : []), ...(e.shiftKey ? ['Shift'] : []), ...(e.metaKey ? ['Meta'] : []), ...(S.set.capsLock && S.pressed.has('CapsLock') ? ['CapsLock'] : [])]);
  // Exactly the keys of this shortcut are held.
  const held = (name, e) => { const now = down(e), want = S.keys[name]; return S.running && want.length > 0 && want.every((k) => now.has(k) || S.pressed.has(k)) && MODIFIERS.every((k) => want.includes(k) || !now.has(k)); };
  const ACTIONS = {
    enlarge, zoneWindows: () => { const z = S.mc?.zone ?? focusedZone(); if (z) openMC(z); }, undo, closeNotice: () => { if (S.notice && S.notice.kind !== 'enlarged' && S.notice.kind !== 'edges') hideNotice(); },
    up: () => moveFocus('up'), left: () => moveFocus('left'), down: () => moveFocus('down'), right: () => moveFocus('right'), grid: () => openMC(null), scrollRight: () => scroll(1), scrollLeft: () => scroll(-1),
  };
  const ARROWS = { ArrowLeft: 'left', ArrowRight: 'right', ArrowUp: 'up', ArrowDown: 'down' };
  let lastPress = 0, wasDown = false;
  function edgePress(e) {
    const now = held('edges', e);
    if (now && !wasDown) { if (e.timeStamp - lastPress <= 350) { lastPress = 0; PF.edges(!S.edges); } else lastPress = e.timeStamp; }
    wasDown = now;
  }
  function menuKey(e) {
    const list = [...menus.at(-1).querySelectorAll('button:not(:disabled)')], i = list.indexOf(document.activeElement), focus = (el) => el?.focus({ preventScroll: true });
    if (e.key === 'ArrowDown') focus(list[(i + 1) % list.length]);
    else if (e.key === 'ArrowUp') focus(list.at(i - 1));
    else if (e.key === 'ArrowRight' && list[i]?.classList.contains('more')) list[i].click();
    else if (e.key === 'ArrowLeft' && menus.length > 1) { closeMenus(menus.length - 1); focus(menus.at(-1).querySelector('.more')); }
    else if (e.key === 'Escape') { closeMenus(); focus(view); }
    else return false;
    return true;
  }
  function missionKey(e) {
    const field = e.target.matches('input'), { hits, sel, query } = S.mc;
    if (e.key === 'Escape') { if (query) { type(''); view.focus({ preventScroll: true }); } else closeMC(); }
    else if (ARROWS[e.key] && !(field && query && /Left|Right/.test(e.key))) stepCard(ARROWS[e.key]);
    else if (e.key === 'Enter' && !e.target.closest('button')) { if (sel) choose(sel); }
    else if (e.key === 'Tab' && query) { if (hits.length) { S.mc.sel = hits[(hits.indexOf(sel) + (e.shiftKey ? hits.length - 1 : 1)) % hits.length]; reveal(zoneOf(S.mc.sel)); render(); } }
    else { if (S.mc.find && !field && e.key.length === 1 && e.key !== ' ' && !e.ctrlKey && !e.metaKey) S.mc.find.children[1].focus({ preventScroll: true }); return false; }   // the letter goes into the search
    return true;
  }
  root.addEventListener('keydown', (e) => {
    if (e.isComposing) return;
    const stop = () => { e.preventDefault(); e.stopPropagation(); };
    S.pressed.add(TOKEN[e.code] ?? e.code);
    if (PF.record(e)) return stop();
    if (menus.length) { if (menuKey(e)) stop(); return; }
    const onDock = e.target.matches('.dockbox [role=button]') && ['Enter', ' ', 'ArrowUp'].includes(e.key);
    if (S.editing && !onDock) { if (PF.editorKey(e)) stop(); return; }
    if (!e.repeat) edgePress(e);
    // A shortcut: the keys held, with one key of its own.
    if (S.running && !S.editing && !TOKEN[e.code]) for (const [name, act] of Object.entries(ACTIONS)) {
      const own = S.keys[name].filter((k) => !MODIFIERS.includes(k)), now = down(e);
      if (own.length === 1 && own[0] === e.code && MODIFIERS.every((k) => S.keys[name].includes(k) === now.has(k))) { stop(); if (!e.repeat) act(); return; }
    }
    if (S.mc) { if (missionKey(e)) stop(); return; }
    if (e.key === 'Escape') { if (S.edges) { stop(); endEdges(); } else if (S.settingsOpen && over.contains(e.target)) { stop(); PF.settings(false); } return; }
    if (!e.target.matches('.dockbox [role=button], .pw')) return;
    if (e.key === 'Enter' || e.key === ' ') { stop(); if (e.target.dataset.win) { raise(e.target.dataset.win); render(); } else pressDock(e.target); }
    if (e.key === 'ArrowUp' && !e.target.dataset.win) { stop(); dockMenu(e.target); }   // as in the system's Dock
  });
  addEventListener('keyup', (e) => { S.pressed.delete(TOKEN[e.code] ?? e.code); wasDown = wasDown && held('edges', e); });
  addEventListener('blur', () => S.pressed.clear());

  // MARK: The pointer
  const displayOf = (el) => S.displays.find((d) => d.id === el.closest('.desk')?.dataset.display) ?? S.displays[0];
  // The display under a point of the page and the place on it, in its points.
  function spot(e) {
    const near = shown().map((d) => { const r = page(d).screen.getBoundingClientRect(), x = (e.clientX - r.left) / r.width, y = (e.clientY - r.top) / r.height; return { d, at: [x * d.w, y * d.h], out: Math.max(-x, x - 1, -y, y - 1, 0) * r.width }; });
    return near.reduce((p, q) => (q.out < p.out ? q : p));
  }
  const pointerDisplay = () => (S.pointer?.d.on ? S.pointer.d : S.displays[0]);
  let turn = null, press = null;
  view.addEventListener('contextmenu', (e) => {
    if (e.target.matches('input')) return;
    e.preventDefault();
    const el = e.target.closest('.dockbox [role=button]');
    if (el && !S.drag?.moved && !menus.length) { S.drag = null; clearTimeout(press); dockMenu(el); }
  });
  view.addEventListener('pointerdown', (e) => {
    if (e.target.closest('.over, .notice, .find, .launcher, .knob, .line, .ed') || S.drag) return;
    S.pointer = spot(e);
    const el = e.target.closest('.dockbox [role=button]'), w = e.target.closest('.pw');
    if (e.button === 1) {   // the wheel button with the keys held
      const zone = zoneAt(S.pointer.d, S.pointer.at)?.id, strip = held('stripScroll', e);
      if (strip || (held('windowScroll', e) && zone)) { e.preventDefault(); openMC(strip ? null : zone); }
      return;
    }
    if (e.button || (e.target.closest('[data-do]') && !S.mc)) return;
    e.preventDefault();
    view.focus({ preventScroll: true });
    const g = (S.drag = { kind: el ? 'icon' : w ? 'win' : 'desk', el, x: e.clientX, y: e.clientY, touch: e.pointerType !== 'mouse' });
    if (el) {
      Object.assign(g, { app: el.dataset.app, from: el.dataset.from || null });
      if (g.touch) press = setTimeout(() => { S.drag = null; dockMenu(el); }, 550);
    } else if (w) {
      const r = w.getBoundingClientRect();
      Object.assign(g, { id: w.dataset.win, grab: [(e.clientX - r.left) / r.width, (e.clientY - r.top) / r.height] });
      if (!S.mc) { raise(g.id); render(); }
    } else return;
    view.setPointerCapture(e.pointerId);
  });
  view.addEventListener('pointermove', (e) => {
    S.pointer = spot(e);
    const g = S.drag;
    if (!g) return hoverLauncher(e);
    if (g.kind === 'desk' || (g.kind === 'icon' && (!g.app || !S.running)) || (!g.moved && Math.hypot(e.clientX - g.x, e.clientY - g.y) < 5)) return;
    clearTimeout(press);
    g.moved = true;
    S.launcher = null;
    // On a page narrower than the desktop, a drag at its side brings more of it into view.
    const v = desks.getBoundingClientRect();
    if (e.clientX < v.left + 30) desks.scrollLeft -= 14; else if (e.clientX > v.right - 30) desks.scrollLeft += 14;
    if (g.kind === 'icon') return dragIcon(e);
    if (S.mc?.zone) return;   // a zone's own Mission Control has nowhere else to drop a card
    const { d, at } = S.pointer, w = win(g.id), info = zoneInfo(zoneOf(g.id)), card = allCards().find((c) => c.id === g.id);
    if (S.mc && !card) return;   // a window in no zone stands where it is
    const size = (info ? info.z.rect : w.rect).slice(2), k = card?.k ?? 1;
    g.rect = [at[0] - size[0] * k * g.grab[0], at[1] - size[1] * k * g.grab[1], ...size];
    g.lit = !!card || (!ignored(w) && held('snap', e));
    g.hot = g.lit ? zoneAt(d, at)?.id : null;
    // A card held at the side of a display turns it.
    const edge = !card ? 0 : at[0] < d.w * 0.015 ? -1 : at[0] > d.w * 0.985 ? 1 : 0;
    if (!edge) { clearTimeout(turn); turn = null; } else turn ??= setTimeout(() => { turn = null; if (S.drag) scroll(edge, d); }, 700);
    render();
  });
  function release(e) {
    clearTimeout(press);
    clearTimeout(turn);
    turn = null;
    const g = S.drag, ok = e.type === 'pointerup';
    if (!g) return;
    S.drag = null;
    if (g.kind === 'icon') return dropIcon(g, ok);
    if (g.kind === 'desk') {
      if (S.mc && ok) closeMC(); else if (ok && g.touch && Math.abs(e.clientX - g.x) < 8) hoverLauncher(e, true);
      return;
    }
    if (S.mc) {
      if (!g.moved && ok) return allCards().some((c) => c.id === g.id) ? choose(g.id) : closeMC();
      if (g.hot && g.hot !== zoneOf(g.id) && ok) snap(g.id, g.hot);
    } else if (g.moved && ok) {
      const { d, at } = spot(e), w = win(g.id), zone = zoneAt(d, at);
      if (zone && !ignored(w) && held('snap', e)) snap(g.id, zone.id);
      else if (zoneOf(g.id)) takeOut(g.id, [...at, ...g.grab], d);
      else { w.disp = d.id; w.rect = g.rect; keepIn(w); }
      delete S.gone[g.id];   // moved by hand: it stays when its display comes back
    }
    render();
  }
  view.addEventListener('pointerup', release);
  view.addEventListener('pointercancel', release);
  addEventListener('pointerup', () => { if (S.drag?.kind === 'desk') S.drag = null; });
  view.addEventListener('pointerleave', () => { if (S.launcher && !S.drag) { S.launcher = null; render(); } });
  view.addEventListener('click', (e) => {
    const button = e.target.closest('[data-do]');
    if (!button || S.mc) return;
    const w = win(button.closest('.pw').dataset.win);
    w.state = button.dataset.do === 'close' ? 'closed' : 'min';
    S.focus = front(S.wins.filter((k) => k.state === 'open'))?.id ?? null;
    if (S.big?.id === w.id) endBig();
    render();
  });
  // The launcher shows while the pointer rests over the wallpaper of an empty zone that has one, with no key held and nothing else going on.
  function hoverLauncher(e, tapped) {
    const { d, at } = S.pointer, free = S.running && !S.mc && !S.editing && !S.edges && !down(e).size && (tapped || e.pointerType === 'mouse') && !e.target.closest('.over, .dockbox, .pw, .notice, .menubar');
    const zone = free && zoneAt(d, at)?.id, next = zone && layoutOf(d).launch[zone] && !live(zone).length ? zone : null;
    if (next !== S.launcher) { S.launcher = next; render(); }
  }
  function dragIcon(e) {
    const g = S.drag, r = view.getBoundingClientRect(), inside = (el, more = 0) => { const b = el.getBoundingClientRect(); return e.clientX >= b.left && e.clientX <= b.right && e.clientY >= b.top - more && e.clientY <= b.bottom + more; };
    if (!g.fly) { g.fly = E('div.flyer', {}, glyph(g.app), E('span')); over.append(g.fly); g.el.classList.add('gap'); g.gap = E('i.ic.room'); }
    css(g.fly, { left: e.clientX - r.left + 'px', top: e.clientY - r.top + 'px' });
    const on = [...view.querySelectorAll('.dock')].find((k) => inside(k, 14)), group = on && [...on.querySelectorAll('.dz')].find((k) => inside(k, 14)), icons = group ? [...group.querySelectorAll('.ic:not(.room)')].filter((k) => k !== g.el) : [];
    // No place opens over the buttons at the ends; let go outside the Dock, a zone's icon goes back.
    g.fly.lastChild.textContent = !on && g.from ? T('Send back to its zone') : '';
    g.to = group ? { zone: group.querySelector('.head').dataset.zone || null, at: icons.filter((k) => { const b = k.getBoundingClientRect(); return b.left + b.width / 2 < e.clientX; }).length } : null;
    if (!g.to || !(g.to.zone || g.from)) return g.gap.remove();
    const next = icons[g.to.at];
    g.to.next = next?.dataset.app;
    if (g.gap.parentNode !== group || g.gap.nextElementSibling !== (next ?? null)) group.insertBefore(g.gap, next ?? null);
  }
  function dropIcon(g, ok) {
    if (!g.moved) { if (ok) pressDock(g.el); return; }
    g.fly.remove();
    g.gap.remove();
    g.el.classList.remove('gap');
    if (!ok || !g.to) return;
    // The bar shows the running apps first, and maybe those alone: the place among all apps of the zone is before the icon that follows.
    if (g.to.zone) g.to.at = g.to.next ? appsOf(g.to.zone).filter((a) => a !== g.app).indexOf(g.to.next) : undefined;
    if (g.to.zone && g.to.zone === g.from) { reorder(g.from, g.app, g.to.at); render(); } else if (g.to.zone) putApp(g.app, g.to.zone, g.to.at, g.from); else if (g.from) dropApp(g.app, g.from);
  }
  // Two fingers and the wheel, with the keys held: the whole layout, or a zone's windows. In the layout's Mission Control they need no keys.
  let way = [0, 0], stepped = -1000, last = 0;
  view.addEventListener('wheel', (e) => {
    if (S.editing || !S.running || e.target.closest('.over, .launcher')) return;
    const strip = held('stripScroll', e) || (S.mc?.zone === null && !down(e).size), zoneKeys = held('windowScroll', e);
    if (!strip && !zoneKeys && !S.mc) return;
    e.preventDefault();
    // The glide after a step is not another step: it ends with a pause.
    const glide = e.timeStamp - last < 120 && e.timeStamp - stepped < 900;
    last = e.timeStamp;
    if (glide) return;
    way = [way[0] + e.deltaX, way[1] + e.deltaY];
    const side = Math.abs(way[0]) > Math.abs(way[1]), far = side ? way[0] : way[1];
    if (Math.abs(far) < 120 / S.set.speed) return;
    way = [0, 0];
    stepped = e.timeStamp;
    S.pointer = spot(e);
    const zone = zoneAt(S.pointer.d, S.pointer.at)?.id;
    if (strip && (side || S.mc)) return scroll(far > 0 ? 1 : -1, S.pointer.d);
    if (S.set.method) return;
    if (far < 0) { if (S.mc) closeMC(); } else if (strip) openMC(null, S.pointer.d); else if (!S.mc && zone) openMC(zone);
  }, { passive: false });

  return { M, T, t, E, dir, S: () => S, APPS, app, glyph, standardKeys, MODIFIERS, TOKEN, root, view, over, bar, tip, page, fresh, render, menu, dialog, notice, hideNotice, drawNotice, sortable, follow, scene, newScene, layoutOf, layoutTitle, sceneTitle, shown,
    win, zoneOf, part, local, frames, useLayout, saveLayout, removeLayout, useScene, removeScene, plug, takeOut, endEdges, endBig, closeMC, ACTIONS, still,
    // Set by the other files.
    record: () => false, editorKey: () => false, drawEdges() {}, drawControls() {} };
})();
