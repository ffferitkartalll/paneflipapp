// The Settings window of the "try it" desktop, tab by tab as in the app, and its sheets.
(() => {
  const { M, T, E, dir, view, over, MODIFIERS, TOKEN } = PF;
  const picker = document.getElementById('lang');
  let S, win = null, tab = 'general', recording = null;

  // MARK: Windows, sheets and rows
  // A window of the pretend Mac, readable at any size of the desktop; it is moved by its title bar.
  PF.panel = (cls, title, onclose) => {
    const body = E('div.pbody'), bar = E('div.ptitle', {}, E('button.shut', { type: 'button', 'aria-label': T('Close'), onclick: onclose }), E('b', {}, title));
    const el = E(`section.pwin.${cls}`, { role: 'dialog', 'aria-label': title, dir: dir(), tabIndex: -1 }, bar, body);
    let at = [0, 0];
    bar.addEventListener('pointerdown', (e) => {
      if (e.button || e.target.closest('button')) return;
      const from = at, r = el.getBoundingClientRect(), v = view.getBoundingClientRect(), hold = (x, low, high) => Math.min(Math.max(x, low), high);
      PF.follow(e, (_, x, y) => { at = [from[0] + hold(x, v.left - r.right + 80, v.right - r.left - 80), from[1] + hold(y, v.top - r.top, v.bottom - r.top - 40)]; el.style.translate = `${at[0]}px ${at[1]}px`; }, () => {});
    });
    over.append(el);
    el.focus({ preventScroll: true });
    return { el, body, title: (text) => { bar.lastChild.textContent = text; el.setAttribute('aria-label', text); el.dir = dir(); } };
  };
  // A sheet over the window; `make` builds what is in it and runs again after each change. Its buttons: [title, action, look], each closes it.
  let sheets = [];
  function sheet(name, make, buttons = [[T('Done')]]) {
    const body = E('div.sbody'), close = () => { el.remove(); sheets = sheets.filter((s) => s !== me); draw(); win?.el.focus({ preventScroll: true }); };
    const el = E('div.veil', { onkeydown: (e) => { if (e.key === 'Escape' && !e.defaultPrevented) { e.preventDefault(); e.stopPropagation(); close(); } } }, E('div.sheet', { role: 'dialog', 'aria-label': name, tabIndex: -1, dir: dir() }, body,
      E('div.row', {}, buttons.map(([title, act, look]) => E(`button.btn2${look ? '.' + look : ''}`, { type: 'button', onclick: () => { if (act?.() !== false) close(); } }, title)))));
    const me = { el, close, draw: () => refill(body, make()) };
    sheets.push(me);
    over.append(el);
    me.draw();
    el.firstChild.focus({ preventScroll: true });
    return me;
  }
  // New content in the same place: the scrolling and the focus stay where they were.
  function refill(box, kids) {
    const all = () => [...box.querySelectorAll('button, input, select, [tabindex]')], at = all().indexOf(document.activeElement), top = box.scrollTop;
    box.replaceChildren(...kids.flat().filter(Boolean));
    box.scrollTop = top;
    if (at >= 0) all()[at]?.focus({ preventScroll: true });
  }
  const changed = () => { PF.render(); draw(); };
  const group = (title, ...rows) => E('div.group', {}, title && E('h4', {}, title), E('div.card2', {}, ...rows));
  const row = (title, detail, control) => E('div.srow', {}, E('span', {}, E('b', {}, title), detail && E('small', {}, detail)), control);
  const button = (title, act, { off, look } = {}) => E(`button.btn2${look ? '.' + look : ''}`, { type: 'button', disabled: !!off, onclick: act }, title);
  const toggle = (key, title, detail, after) => row(T(title), detail && T(detail), E('input.switch', { type: 'checkbox', role: 'switch', checked: S.set[key], 'aria-label': T(title), onchange: (e) => { S.set[key] = e.target.checked; after?.(); changed(); } }));

  // The picture of a layout, the screens beyond the edges beside the screen. With pick(zone) its zones are buttons and `lit` is the chosen one.
  function picture(l, d, { pick, lit } = {}) {
    const all = M.screens(l), first = all[0].at, n = all.length;
    const el = E('span.picto', {}, ...all.map((s) => { const e = E(`i.screen1${s.at ? '' : '.home'}`); css(e, { left: ((s.at - first) / n) * 100 + '%', width: 100 / n + '%' }); return e; }),
      ...M.laid(l, d.w, d.h).map((z) => {
        const label = M.label(l, z.id), e = pick ? E('button.pz', { type: 'button', 'aria-pressed': String(lit === z.id), 'aria-label': T('Zone %@', label), onclick: () => pick(z.id) }, label) : E('span.pz', {}, label);
        css(e, { left: ((z.rect[0] / d.w - first) / n) * 100 + '%', top: (z.rect[1] / d.h) * 100 + '%', width: (z.rect[2] / d.w / n) * 100 + '%', height: (z.rect[3] / d.h) * 100 + '%' });
        return e;
      }));
    el.style.aspectRatio = `${n * d.w} / ${d.h}`;
    el.style.setProperty('--shape', (n * d.w) / d.h);
    return el;
  }
  PF.miniature = picture;

  // MARK: General
  const system = () => S.language ?? '';
  const general = () => [
    group(T('Startup'), toggle('login', 'Launch at login', 'Open PaneFlip automatically when you log in to your Mac.')),
    group(T('Language'), row(T('Language'), T('The language of the app. The change applies the next time PaneFlip starts.'),
      E('select', { 'aria-label': T('Language'), onchange: (e) => { S.wanted = e.target.value; draw(); } }, E('option', { value: '' }, T('System language')), ...[...picker.options].map((o) => E('option', { value: o.value, selected: o.value === (S.wanted ?? system()) }, o.textContent)))),
    S.wanted != null && S.wanted !== system() && row(T('You changed the app language, so you need to restart PaneFlip for the change to take effect.'), null, button(T('Restart now'), restart, { look: 'accent' }))),
  ];
  // The app and the page speak one language: the one chosen here becomes the page's, and "System language" puts back the page's own.
  let own = null;
  function restart() {
    const to = S.wanted;
    own ??= document.documentElement.lang;
    S.language = to || null;
    S.wanted = null;
    PF.settings(false);
    PF.restart(() => { picker.value = to || own; if (!to) own = null; picker.dispatchEvent(new Event('change')); });
  }
  picker.addEventListener('change', (e) => { if (e.isTrusted) { own = null; PF.S().language = PF.S().wanted = null; draw(); } });

  // MARK: Displays
  const span = (frames) => { const all = Object.values(frames), x = Math.min(...all.map((f) => f[0])), y = Math.min(...all.map((f) => f[1])); return [x, y, Math.max(...all.map((f) => f[0] + f[2])) - x, Math.max(...all.map((f) => f[1] + f[3])) - y]; };
  function desk(frames, moved) {
    const [x, y, w, height] = span(frames), el = E('div.desk-map');
    el.style.aspectRatio = `${w} / ${height}`;
    el.style.maxWidth = `min(100%, ${(200 * w) / height}px)`;
    for (const d of PF.shown()) {
      const f = frames[d.id], one = E('div.dm', {}, d.name());
      css(one, { left: ((f[0] - x) / w) * 100 + '%', top: ((f[1] - y) / height) * 100 + '%', width: (f[2] / w) * 100 + '%', height: (f[3] / height) * 100 + '%' });
      if (moved) {
        const put = (dx, dy) => { S.desk = Object.fromEntries(Object.entries(frames).map(([id, k]) => [id, k.slice(0, 2)])); S.desk[d.id] = settle([f[0] + dx, f[1] + dy, f[2], f[3]], Object.entries(frames).find(([id]) => id !== d.id)[1]); changed(); };
        one.tabIndex = 0;
        one.setAttribute('role', 'group');
        one.addEventListener('pointerdown', (e) => { e.preventDefault(); one.focus({ preventScroll: true }); const k = w / el.clientWidth; let far = null; PF.follow(e, (_, a, b) => { far = [a * k, b * k]; one.style.translate = `${a}px ${b}px`; }, (ok) => { one.style.translate = ''; if (ok && far) put(...far); }); });
        one.addEventListener('keydown', (e) => { const by = { ArrowLeft: [-200, 0], ArrowRight: [200, 0], ArrowUp: [0, -200], ArrowDown: [0, 200] }[e.key]; if (by && !e.ctrlKey && !e.altKey) { e.preventDefault(); e.stopPropagation(); put(...by); } });
      }
      el.append(one);
    }
    return el;
  }
  // A display let go on the desk touches the other one at the nearest side and lines up with it when it is close to that.
  function settle([x, y, w, height], [a, b, c, d]) {
    const near = (v, list) => list.reduce((p, q) => (Math.abs(q - v) < Math.abs(p - v) ? q : p)), hold = (v, low, high) => Math.min(Math.max(v, low), high);
    const line = (v, list) => (Math.abs(near(v, list) - v) < 150 ? near(v, list) : v);
    const across = [a - w, a + c].map((k) => [k, hold(line(y, [b, b + d - height, b + (d - height) / 2]), b - height + 200, b + d - 200)]);
    const along = [b - height, b + d].map((k) => [hold(line(x, [a, a + c - w, a + (c - w) / 2]), a - w + 200, a + c - 200), k]);
    return [...across, ...along].reduce((p, q) => (Math.hypot(q[0] - x, q[1] - y) < Math.hypot(p[0] - x, p[1] - y) ? q : p));
  }
  const displays = () => {
    const list = PF.shown(), several = list.length > 1;
    // The second display always stands up to the right of the first, which is the staircase the app asks for.
    return [group(T('Arrangement in macOS'), desk(Object.fromEntries(list.map((d) => [d.id, [d.x, d.y, d.w, d.full]]))), row(several ? T('The displays form a staircase going up to the right.') : T('There is only one display, so there is nothing to arrange.'), null, button(T('Open Displays settings'), () => PF.system(true)))),
      several && group(T('Arrangement on your desk'), E('p.note', {}, T('Drag the displays to where they stand on your desk. PaneFlip uses this arrangement for the moves from one display to the next.')), desk(PF.frames(), true),
        S.desk ? row('', null, button(T('Reset'), () => { S.desk = null; changed(); })) : E('p.note', {}, T('Not set yet. Until you move a display, PaneFlip uses the arrangement in macOS.')))];
  };

  // MARK: Layouts
  const layouts = () => PF.shown().map((d) => E('div.group', {}, E('div.head2', {}, E('h4', {}, d.name(), E('small', {}, `${d.w}×${d.full}`)), button(T('Import'), () => load(d)), button(T('Add'), () => addLayout(d))),
    E('div.pictures', {}, d.layouts.map((l, i) => {
      const title = PF.layoutTitle(d, l), corner = (name, sign, act) => E('button.corner1', { type: 'button', title: name, 'aria-label': `${name}: ${title}`, onclick: act }, sign);
      return E('div.pcard', {}, E('div.around', {}, E('button.plain', { type: 'button', 'aria-label': `${T('Preview')}: ${title}`, onclick: () => sheet(T('Preview'), () => [E('h3', {}, title), picture(l, d)]) }, picture(l, d)),
        corner(T('Duplicate'), '⧉', () => { d.layouts.splice(i + 1, 0, M.copy(l, l.name)); changed(); }), corner(T('Remove'), '−', () => removeLayout(d, l)), corner(T('Edit'), '✎', () => PF.edit(d, l.id)), corner(T('Export…'), '↥', () => save(l, title))),
      E('span.pname', {}, title, i > 0 && E('button.plain', { type: 'button', title: T('Rename'), 'aria-label': `${T('Rename')}: ${title}`, onclick: () => rename(d, l) }, '✎')));
    }))));
  function removeLayout(d, l) {
    if (l === d.layouts[0]) return PF.dialog(T('The default layout cannot be removed. Reset it instead?'), [[T('Reset'), () => { PF.saveLayout(d, { ...M.layout(M.leaf(M.leaves(l.root)[0])), id: l.id }); changed(); }, 'accent'], [T('Cancel')]]);
    PF.dialog(T('Remove this layout?'), [[T('Remove'), () => { PF.removeLayout(d, l.id); changed(); }, 'red'], [T('Cancel')]]);
  }
  function rename(d, l) {
    const set = (name) => { d.layouts = d.layouts.map((k) => (k.id === l.id ? { ...k, name } : k)); changed(); }, usual = T('Layout %lld', d.layouts.indexOf(l) + 1);
    PF.dialog(T('Rename Layout'), [[T('Done'), (name) => set(name === usual ? '' : name), 'accent'], [T('Back to the default name (%@)', usual), () => set('')], [T('Cancel')]], { value: l.name || usual, placeholder: usual });
  }
  function save(l, title) {
    const a = E('a', { href: URL.createObjectURL(new Blob([M.toFile(l)], { type: 'application/json' })), download: title.replace(/[/\\:]/g, '-') + '.json' });
    a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 1000);
  }
  function load(d) {
    E('input', { type: 'file', accept: '.json,application/json', onchange: async (e) => {
      const file = e.target.files[0];
      if (!file) return;
      try { d.layouts.push(M.fromFile(await file.text())); changed(); } catch (error) { PF.dialog(T('This file is not a layout.'), [[T('Done'), null, 'accent']]); }
    } }).click();
  }
  function addLayout(d) {
    const me = sheet(T('Add layout'), () => [E('h3', {}, T('Add layout')), E('div.pictures', {},
      E('button.plain.pcard', { type: 'button', onclick: () => { me.close(); PF.edit(d, M.added()); } }, E('span.picto.blank', {}, '+'), E('span.pname', {}, T('Blank layout'))),
      ...M.suggested(d.w, d.h).map((make, i) => { const l = M.added(make()); return E('button.plain.pcard', { type: 'button', 'aria-label': `${T('Add')} ${i + 1}`, onclick: () => { d.layouts.push(l); me.close(); PF.render(); } }, picture(l, d)); }))], [[T('Cancel')]]);
  }

  // MARK: Scenes
  // Does something to a scene that may not be the one in use, with the functions that work on the one in use.
  function within(sc, act) { const active = S.active; S.active = sc.id; act(); S.active = active; }
  const scenes = () => [E('p.note', {}, T('A scene sets the layout of each display and where the windows of a display go when it is unplugged.')),
    ...S.scenes.map((sc, i) => E('div.group', {}, E('div.head2', {}, E('h4', {}, PF.sceneTitle(sc)), sc.id === S.active ? E('span.badge2', {}, T('Active')) : button(T('Activate'), () => { PF.useScene(sc.id); changed(); }), button(T('Edit'), () => editScene(sc)),
      button(T('Remove'), () => PF.dialog(T(i ? 'Remove this scene?' : 'The default scene cannot be removed. Reset it instead?'), [[T(i ? 'Remove' : 'Reset'), () => { if (i) PF.removeScene(sc.id); else resetScene(sc); changed(); }, i ? 'red' : 'accent'], [T('Cancel')]]))),
    E('div.pictures.few', {}, PF.shown().map((d) => { const l = PF.layoutOf(d, sc); return E('button.plain.pcard', { type: 'button', 'aria-label': `${d.name()}: ${PF.layoutTitle(d, l)}`, onclick: () => chooseLayout(sc, d) }, E('span.pname', {}, d.name()), picture(l, d), E('span.pname.dim', {}, PF.layoutTitle(d, l))); })))),
    E('button.plus', { type: 'button', onclick: () => { S.scenes.push(PF.newScene()); changed(); } }, '+ ', T('Add scene'))];
  function resetScene(sc) { within(sc, () => S.displays.forEach((d) => PF.useLayout(d, d.layouts[0].id))); sc.moves = {}; }
  function chooseLayout(sc, d) {
    const used = () => PF.layoutOf(d, sc).id;
    const me = sheet(d.name(), () => [E('h3', {}, d.name()), E('p.note', {}, T('Right-click a layout to see the apps in its zones, change their order, move them to another zone or take them out. Not for the layout in use: its apps are changed in the Dock and the grid view.')),
      E('div.pictures', {}, d.layouts.map((l) => {
        const other = l.id !== used(), apps = (e) => { e.preventDefault(); e.stopPropagation(); if (other) layoutApps(sc, d, l); };
        return E('div.pcard', { oncontextmenu: apps }, E('button.plain', { type: 'button', 'aria-pressed': String(!other), 'aria-label': PF.layoutTitle(d, l), onclick: () => { within(sc, () => PF.useLayout(d, l.id)); me.close(); PF.render(); } }, picture(l, d)),
          E('span.pname', {}, PF.layoutTitle(d, l), other && E('button.plain.more1', { type: 'button', 'aria-label': `${T('Apps')}: ${PF.layoutTitle(d, l)}`, onclick: apps }, '⋯')));
      }))], [[T('Cancel')]]);
  }
  // The apps a layout not in use keeps for its zones: the windows that come back to them when it is used again.
  function layoutApps(sc, d, l) {
    const kept = () => (sc.back[l.id] ??= {}), before = { ...kept() }, open = new Set();
    const me = sheet(PF.layoutTitle(d, l), () => {
      const zones = M.zoneIDs(l), name = (z) => T('Zone %@', M.label(l, z)), list = (z) => Object.keys(kept()).filter((w) => kept()[w] === z), apps = (z) => [...new Set(list(z).map((w) => PF.win(w).app))];
      const put = (z, order) => { const mine = list(z), rest = Object.entries(kept()).filter(([w]) => !mine.includes(w)); sc.back[l.id] = Object.fromEntries([...rest, ...order.flatMap((a) => mine.filter((w) => PF.win(w).app === a)).map((w) => [w, z])]); };
      return [E('h3', {}, PF.layoutTitle(d, l)), E('p.note', {}, T('The apps placed in the zones of this layout, in the order they are shown. Drag an app by its handle to change the order, or move it to another zone.')), ...zones.map((z) => {
        const mine = apps(z), rows = mine.map((a) => {
          const own = list(z).filter((w) => PF.win(w).app === a), key = z + a, title = PF.app(a).name(), move = (to) => { own.forEach((w) => { delete kept()[w]; if (to) kept()[w] = to; }); me.draw(); };
          return E('div.arow', {}, E('span.grip', { title: T('Drag to change the order') }, '≡'), PF.glyph(a), E('span.grow', {}, title, E('small', {}, open.has(key) ? own.map((w) => PF.win(w).title()).join(', ') : T('%lld windows', own.length))),
            E('button.btn2', { type: 'button', 'aria-expanded': String(open.has(key)), 'aria-label': `${T('Show the windows')}: ${title}`, title: T('Show the windows'), onclick: () => { if (!open.delete(key)) open.add(key); me.draw(); } }, '⌄'),
            zones.length > 1 && button(T('Move to another zone'), (e) => { const r = e.currentTarget.getBoundingClientRect(); PF.menu(zones.filter((k) => k !== z).map((k) => ({ title: name(k), do: () => move(k) })), r.left, r.bottom); }), button(T('Remove'), () => move(null)));
        });
        return group(name(z), PF.sortable(E('div', {}, rows), (from, to) => { const order = [...mine]; order.splice(to, 0, ...order.splice(from, 1)); put(z, order); me.draw(); }));
      })];
    }, [[T('Reset'), () => { sc.back[l.id] = { ...before }; me.draw(); return false; }], [T('Done'), null, 'accent']]);
  }
  function editScene(sc) {
    const i = S.scenes.indexOf(sc), list = PF.shown(), usual = T('Scene %lld', i + 1), panels = (all, pick, lit) => all.map((d) => { const l = PF.layoutOf(d, sc); return E('div.panel1', {}, d.name(), picture(l, d, { pick, lit: lit(d, l) })); });
    let source = M.leaves(PF.layoutOf(list[0], sc).root)[0], name = sc.name;
    const me = sheet(T('Edit'), () => {
      const from = list.find((d) => M.zoneIDs(PF.layoutOf(d, sc)).includes(source)), others = list.filter((d) => d !== from), automatic = (l) => M.moves(PF.layoutOf(from, sc), l)[source];
      return [i > 0 && E('label.srow', {}, T('Rename Scene'), E('input', { type: 'text', value: name, placeholder: usual, maxLength: 60, oninput: (e) => { name = e.target.value; } })),
        group(T('Select the zone whose windows move when its display is unplugged'), ...panels(list, (z) => { source = z; me.draw(); }, () => source)), others.length > 0 && E('div.arrow', {}, '↓'),
        others.length > 0 && group(T('Select the zone the windows of the chosen zone move to'), ...panels(others, (z) => { if (sc.moves[source] === z) delete sc.moves[source]; else sc.moves[source] = z; me.draw(); }, (_, l) => (M.zoneIDs(l).includes(sc.moves[source]) ? sc.moves[source] : automatic(l))))];
    }, [[T('Automatic'), () => { delete sc.moves[source]; me.draw(); return false; }], [T('Done'), () => { if (i) sc.name = name.trim(); }, 'accent']]);
  }

  // MARK: Zones, Dock, Moving
  const zones = () => [group(null, toggle('restoreSize', 'Restore window size', 'A window you drag out of its zone returns to the size it had before the zone took it in.')),
    group(null, toggle('navigation', 'Move between zones with the keyboard', 'The shortcuts in the Shortcuts tab move the focus to the zone above, to the left, below or to the right.')),
    group(null, toggle('stopAtZones', 'Stop at the lines between zones', 'Scrolling between the screens of a layout also stops at the edges of zones, not only at each screen.', () => { if (!S.set.stopAtZones) S.displays.forEach((d) => { d.offset = Math.round(d.offset); }); }))];
  const dockTab = () => [group(null, toggle('focusLight', 'Focused zone in the Dock', "The band over the zone in focus in the Dock, in the app's colour. The zones in view keep their band."),
    toggle('hideClosed', 'At startup, hide closed apps', "Each zone's button in the Dock still shows and hides them. If the Dock has no room for all of them, they are hidden even when this is off."))];
  const METHODS = [['Keys and two fingers', 'Hold the scroll keys (set in the Shortcuts tab) and scroll with two fingers.'], ['Three and four fingers', "Swipe up with three fingers to see a zone's windows. With four fingers, swipe sideways to slide to the screens beyond the screen, and up for the grid of the layout. No keys are needed."]];
  const moving = () => [group(T('Trackpad'), row(T('Trackpad speed'), T("How far the content goes for the same stroke of the fingers. It also follows the tracking speed set for the system's trackpad."),
    E('span.slide', {}, E('input', { type: 'range', min: 1, max: 8, step: 1, value: S.set.speed, 'aria-label': T('Trackpad speed'), oninput: (e) => { S.set.speed = +e.target.value; e.target.nextElementSibling.textContent = S.set.speed + '×'; } }), E('output', {}, S.set.speed + '×'))),
  row(T('Move with'), T(METHODS[S.set.method][1]), E('span.segments', { role: 'group', 'aria-label': T('Move with') }, METHODS.map(([title], i) => E('button', { type: 'button', 'aria-pressed': String(S.set.method === i), onclick: () => { S.set.method = i; draw(); } }, T(title))))))];

  // MARK: Shortcuts
  const MARK = { CapsLock: '⇪', Control: '⌃', Alt: '⌥', Shift: '⇧', Meta: '⌘', Tab: '⇥', Enter: '↩', Escape: '⎋', Backspace: '⌫', Space: '␣', ArrowLeft: '←', ArrowRight: '→', ArrowUp: '↑', ArrowDown: '↓' };
  const NAME = { CapsLock: 'Caps Lock', Control: 'Control', Alt: 'Option', Shift: 'Shift', Meta: 'Command', Tab: 'Tab', Enter: 'Return', Escape: 'Escape', Backspace: 'Delete', Space: 'Space' };
  const bare = (k) => MARK[k] ?? k.replace(/^(Key|Digit)/, '');
  PF.signs = (keys) => keys.map(bare);
  const spoken = (keys) => keys.map((k) => (NAME[k] ? `${T(NAME[k])} (${MARK[k]})` : bare(k))).join(' + ');
  // Those that are only held; the others are one key with modifier keys.
  const HOLDS = ['edges', 'snap', 'windowScroll', 'stripScroll'];
  const same = (a, b) => a.length === b.length && a.every((k) => b.includes(k));
  const shortcut = (name, title, detail) => {
    const standard = PF.standardKeys(S.set.capsLock)[name], on = recording?.name === name, off = !S.set.navigation && ['up', 'left', 'down', 'right'].includes(name);
    return E('div.srow.keyrow', {}, E('span', {}, E('b', {}, T(title))), E('span.pair', {}, E(`button.btn2.rec${on ? '.on' : ''}`, { type: 'button', disabled: off, 'aria-label': `${T(title)}: ${spoken(S.keys[name])}`, onclick: () => { recording = on ? null : { name, keys: [] }; draw(); } }, on ? spoken(recording.keys) || T('Press keys') : spoken(S.keys[name])),
      button(T('Reset'), () => { S.keys[name] = standard; changed(); }, { off: off || same(S.keys[name], standard) })), detail && E('small', {}, T(detail)));
  };
  const shortcuts = () => [
    group(T('Caps Lock'), toggle('capsLock', 'Use Caps Lock as a modifier key', 'Caps Lock (⇪) can be one of the keys of a shortcut below. The capital letters are then turned on and off with Command (⌘) and Caps Lock (⇪) together.', () => {
      const old = PF.standardKeys(!S.set.capsLock), now = PF.standardKeys(S.set.capsLock);
      for (const k of Object.keys(now)) if (same(S.keys[k], old[k]) || (!S.set.capsLock && S.keys[k].includes('CapsLock'))) S.keys[k] = now[k];
      S.sticky.clear();
    })),
    group(T('Zone edges'), shortcut('edges', 'Edit the zone edges', 'Press these keys twice quickly to show a handle on each line between the zones. A line moves by its handle. Done or Escape ends it.')),
    group(T('Window snapping'), shortcut('snap', 'Hold while dragging a window', 'Zones light up while the keys are held during the drag; release the mouse over a zone to add the window.')),
    group(T('Windows in a zone'), shortcut('enlarge', 'Enlarge window', 'Enlarges the focused window to fill its screen for fifteen seconds. It goes back to its zone when the time is up or when the keys are pressed again.'),
      shortcut('zoneWindows', 'Zone windows', 'Opens Mission Control with only the windows of the zone in focus, laid out inside that zone.'),
      shortcut('windowScroll', "Hold for a zone's windows", 'Hold these keys and click the wheel button of the mouse over a zone to see its windows. Two fingers up and down open and close them too when Keys and two fingers is chosen in the Trackpad tab.')),
    group(T('Undo'), shortcut('undo', 'Undo the last window action'), shortcut('closeNotice', 'Close the window undo message')),
    group(T('Moving between zones'), shortcut('up', 'Zone above', 'Moves the focus to the neighbouring zone. Turn this on or off with Move between zones with the keyboard in the Zones tab.'), shortcut('left', 'Zone on the left'), shortcut('down', 'Zone below'), shortcut('right', 'Zone on the right')),
    group(T('Layout grid'), shortcut('grid', 'Layout grid', 'Opens Mission Control with the windows of every zone of every display laid out inside their own zones. Clicking the wheel button or swiping two fingers up with the keys of Hold while scrolling held opens it too.')),
    group(T('Screens beyond the screen'), shortcut('scrollRight', 'Scroll to the right'), shortcut('scrollLeft', 'Scroll to the left'),
      shortcut('stripScroll', 'Hold while scrolling', 'Hold these keys and scroll over the screen with the mouse wheel to slide to the screens beyond its edges. Two fingers do it too when Keys and two fingers is chosen in the Trackpad tab.')),
  ];
  // Takes the keys while one is recorded: a chord with its last key, keys to hold when the first of them is let go. Escape alone stops it.
  PF.record = (e) => {
    if (!recording) return false;
    const key = TOKEN[e.code] ?? e.code, { name, keys } = recording;
    if (key === 'Escape' && !keys.length) recording = null;
    else if (e.repeat || keys.includes(key) || (key === 'CapsLock' && !S.set.capsLock)) return true;
    else {
      keys.push(key);
      keys.sort((a, b) => (MODIFIERS.indexOf(a) + 9) % 9 - ((MODIFIERS.indexOf(b) + 9) % 9));
      if (!HOLDS.includes(name) && !MODIFIERS.includes(key)) {
        // A key with a modifier key, and not the combination of another shortcut here.
        const taken = Object.entries(S.keys).some(([k, v]) => k !== name && !HOLDS.includes(k) && same(v, keys));
        if (keys.length > 1 && !taken) S.keys[name] = keys;
        recording = null;
        PF.render();
      }
    }
    draw();
    return true;
  };
  addEventListener('keyup', (e) => {
    if (!recording?.keys.length) return;
    if (HOLDS.includes(recording.name)) { S.keys[recording.name] = recording.keys; recording = null; PF.render(); } else recording.keys = recording.keys.filter((k) => k !== (TOKEN[e.code] ?? e.code));
    draw();
  });

  // MARK: Apps
  const apps = () => [group(T('Ignored apps'), E('p.note', {}, T('PaneFlip leaves the windows of these apps alone: they are never placed in a zone.')), ...S.set.ignored.map((id) => E('div.arow', {}, PF.glyph(id), E('span.grow', {}, PF.app(id).name()), button(T('Remove'), () => { S.set.ignored = S.set.ignored.filter((k) => k !== id); changed(); }))),
    row('', null, button(T('Add app'), (e) => { const r = e.currentTarget.getBoundingClientRect(); PF.menu([...PF.APPS.filter((a) => !S.set.ignored.includes(a.id)).map((a) => ({ title: a.name(), do: () => ignore(a.id) })), null, { title: T('Other…'), off: true, do() {} }], r.left, r.bottom); })))];
  function ignore(id) {
    S.wins.filter((w) => w.app === id && PF.zoneOf(w.id)).forEach((w) => PF.takeOut(w.id));
    S.set.ignored.push(id);
    PF.hideNotice();
    changed();
  }

  // MARK: Updates
  const NEWEST = '2.2';
  const updates = () => {
    const text = { checking: T('Checking…'), latest: T('PaneFlip is up to date.'), found: T('Version %@ is available.', NEWEST), installing: T('Version %@ is available.', NEWEST) }[S.updating];
    const later = (next, ms, then) => { const mine = S; S.updating = next; draw(); setTimeout(() => { if (mine === PF.S()) then(); }, ms); };
    return [group(T('Version'), row(T('Installed version'), null, E('span', {}, S.version)), row(T('Check for updates'), T('Looks for a newer release on GitHub. Nothing is sent but the request itself.'),
      button(T('Check now'), () => later('checking', 1200, () => { S.updating = S.version === NEWEST ? 'latest' : 'found'; draw(); }), { off: S.updating === 'checking' || S.updating === 'installing' })), text && E('p.note', { role: 'status' }, text)),
    (S.updating === 'found' || S.updating === 'installing') && group(T('Update'), row(T('Install the update'), T('PaneFlip downloads the new version, replaces itself with it and starts again.'),
      button(S.updating === 'found' ? T('Install') : T('Installing…'), () => later('installing', 1800, () => { S.updating = 'idle'; S.version = NEWEST; PF.settings(false); PF.restart(); }), { off: S.updating !== 'found', look: 'accent' })))];
  };

  // MARK: The window
  const TABS = { general: ['General', general], displays: ['Displays', displays], layouts: ['Layouts', layouts], scenes: ['Scenes', scenes], zones: ['Zones', zones], dock: ['Dock', dockTab], moving: ['Moving', moving], shortcuts: ['Shortcuts', shortcuts], apps: ['Apps', apps], updates: ['Updates', updates] };
  function draw() {
    S = PF.S();
    if (!win) return;
    win.title(T('Settings'));
    const tabs = win.body.firstChild, focus = tabs.contains(document.activeElement);
    tabs.replaceChildren(...Object.entries(TABS).map(([id, [title]]) => E('button', { type: 'button', role: 'tab', 'aria-selected': String(id === tab), onclick: () => { tab = id; recording = null; win.body.lastChild.scrollTop = 0; draw(); } }, T(title))));
    if (focus) tabs.querySelector('[aria-selected=true]').focus({ preventScroll: true });
    refill(win.body.lastChild, TABS[tab][1]());
    sheets.forEach((s) => s.draw());
  }
  PF.settings = (on) => {
    S = PF.S();
    if (on && !S.running) return;
    if (on && S.mc) PF.closeMC();
    recording = null;
    if (!on) { sheets.forEach((s) => s.el.remove()); sheets = []; win?.el.remove(); win = null; } else if (!win) {
      win = PF.panel('settings', T('Settings'), () => PF.settings(false));
      win.body.append(E('div.tabs', { role: 'tablist' }), E('div.tab', { role: 'tabpanel' }));
      draw();
    } else win.el.focus({ preventScroll: true });
    S.settingsOpen = on;
    PF.render();
    if (!on) view.focus({ preventScroll: true });
  };
  PF.editorClosed = PF.drawSettings = draw;
})();
