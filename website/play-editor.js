// The layout editor of the "try it" desktop, over the usable area of one display, and the lines between zones that move on the desktop itself (zone edge editing).
(() => {
  const { M, T, E, dir, part, local, view, over, page, follow } = PF;
  const area = (l, d) => M.lineArea(M.inset([0, 0, d.w, d.h], l.margin), l.gap);
  const laidNode = (l, d) => (node) => M.zones(node, M.inset([0, 0, d.w, d.h], l.margin), l.gap);
  const icon = (paths) => h(`<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${paths}</svg>`);
  // The app's snap distance in points, but never so near that a scaled-down desktop hides it.
  const reach = (d, points) => Math.max(points, (6 * d.w) / page(d).screen.clientWidth);

  // The lines of one screen with their handles. move(line, ratio) puts a line somewhere; `start` comes before the first move of a drag, `drop` takes a line away.
  function lines(l, d, at, { near, move, start, end, drop }) {
    return M.dividers(M.rootAt(l, at), area(l, d)).map((line) => {
      const k = line.side ? 0 : 1, rect = line.side ? [line.at + at * d.w, line.parent[1], 0, line.parent[3]] : [line.parent[0] + at * d.w, line.at, line.parent[2], 0];
      const el = E(`div.line.${line.side ? 'v' : 'a'}`, { 'data-line': line.id, tabIndex: 0, role: 'separator', 'aria-orientation': line.side ? 'vertical' : 'horizontal', 'aria-valuenow': Math.round(line.ratio * 100), 'aria-label': T('Edit the zone edges') }, E('i.knob'));
      el.classList.toggle('step', !!M.shareOf(line.ratio));
      const screen = page(d).screen;
      el.addEventListener('pointerdown', (e) => {
        if (e.button) return;
        e.preventDefault();
        e.stopPropagation();
        el.focus({ preventScroll: true });
        let moving = false;
        const size = line.side ? screen.clientWidth / d.w : screen.clientHeight / d.h;
        follow(e, (_, x, y) => {
          const far = line.side ? x : y;
          if (!moving && Math.abs(far) < 3) return;
          if (!moving) { moving = true; start(); }
          const r = Math.min(Math.max(line.ratio + far / size / line.extent, 0.001), 0.999);
          move(line.id, M.stepNear(r, line.extent, reach(d, near)) ?? r);
        }, () => { if (moving) end?.(); });
      });
      if (drop) el.addEventListener('dblclick', () => drop(line.id));
      el.addEventListener('keydown', (e) => {
        const step = { ArrowLeft: [0, -1], ArrowRight: [0, 1], ArrowUp: [1, -1], ArrowDown: [1, 1] }[e.key];
        if (e.ctrlKey || e.altKey || e.metaKey) return;
        if (step?.[0] === k) { start(); move(line.id, line.ratio + (step[1] * 40) / line.extent); end?.(); } else if (drop && (e.key === 'Delete' || e.key === 'Backspace')) drop(line.id); else return;
        e.preventDefault();
        e.stopPropagation();
      });
      css(el, part(d, rect));
      return el;
    });
  }
  // Draws again without losing the line that has the keyboard.
  function redraw(box, kids) {
    const line = document.activeElement?.dataset?.line;
    box.replaceChildren(...kids);
    if (line) box.querySelector(`[data-line="${line}"]`)?.focus({ preventScroll: true });
  }

  // MARK: Zone edge editing on the desktop
  PF.edges = (on) => {
    const S = PF.S();
    if (!on) return PF.endEdges();
    if (!S.running || S.mc || S.editing) return;
    S.edges = { past: [] };
    S.launcher = null;
    PF.endBig();
    PF.notice({ kind: 'edges', d: S.pointer?.d.on ? S.pointer.d : S.displays[0] });
    PF.render();
  };
  const keep = (d, l) => { d.layouts = d.layouts.map((k) => (k.id === l.id ? l : k)); };
  PF.undoEdge = () => { const last = PF.S().edges?.past.pop(); if (last) keep(last.d, last.l); PF.drawNotice(); PF.render(); };
  PF.drawEdges = () => {
    const S = PF.S();
    for (const d of PF.shown()) {
      const { screen } = page(d), l = PF.layoutOf(d);
      let box = screen.querySelector('.edges');
      if (!S.edges || S.editing || !Number.isInteger(d.offset)) { box?.remove(); continue; }
      if (!box) screen.append((box = E('div.edges')));
      redraw(box, lines(l, d, d.offset, {
        near: 12,
        start: () => { S.edges.past.push({ d, l: PF.layoutOf(d) }); view.classList.add('resizing'); },
        move: (id, ratio) => { const now = PF.layoutOf(d), root = M.movingLine(M.rootAt(now, d.offset), id, ratio, area(now, d), now.least, now.aspects, laidNode(now, d)); if (root) keep(d, M.withRoot(now, d.offset, root)); PF.render(); },
        end: () => { view.classList.remove('resizing'); PF.drawNotice(); },
      }));
      box.style.transform = `translateX(${-d.offset * 100}%)`;
    }
  };

  // MARK: The layout editor
  let ed = null, tools = null;
  const state = () => PF.S().editing;
  const root = () => M.rootAt(state().l, state().at);
  // `layout`: one of the display's, by its identifier, or a new one that is added to it with Apply.
  PF.edit = (d, layout) => {
    const S = PF.S();
    if (!S.running) return;
    if (S.editing) return close();   // Edit Layout of the Dock's menu again
    S.mc = null;
    PF.endEdges();
    PF.endBig();
    PF.hideNotice();
    S.launcher = null;
    S.editing = { d, l: typeof layout === 'string' ? d.layouts.find((k) => k.id === layout) : layout, at: 0, past: [], future: [], pop: null, base: null, top: true };
    if (typeof layout === 'string' && layout === PF.layoutOf(d).id) S.editing.at = Math.round(d.offset);
    ed = E('div.ed', {}, E('div.stage', {}, E('div.track'), E('div.ghost')));
    ed.addEventListener('pointermove', hover);
    ed.addEventListener('pointerleave', () => preview(null));
    ed.addEventListener('pointerdown', press);
    ed.addEventListener('wheel', wheel, { passive: false });
    tools = E('div.etool', { dir: dir(), role: 'toolbar', 'aria-label': T('Edit Layout') });
    page(d).el.append(ed);
    over.append(tools);
    view.classList.add('editing');
    draw();
    PF.render();
    view.focus({ preventScroll: true });
  };
  function close() {
    const S = PF.S();
    if (!S.editing) return;
    ed.remove();
    tools.remove();
    ed = tools = S.editing = null;
    view.classList.remove('editing');
    PF.editorClosed?.();
    PF.render();
    view.focus({ preventScroll: true });
  }
  PF.closeEditor = close;
  PF.drawEditor = () => { if (state()) { tools.dir = dir(); draw(); } };
  function apply() {
    const { d, l } = state();
    if (d.layouts.some((k) => k.id === l.id)) PF.saveLayout(d, l); else d.layouts.push(l);
    close();
  }
  // Every change of the draft goes through here, so that it can be undone.
  function change(l, at = state().at) { const s = state(); s.past.push({ l: s.l, at: s.at }); s.future = []; s.l = l; s.at = at; draw(); }
  const without = (o, ids) => Object.fromEntries(Object.entries(o).filter(([k]) => !ids.includes(k)));
  const withRoot = (node, drop = M.leaves(root())) => { const { l, at } = state(); return { ...M.withRoot(l, at, node), aspects: without(l.aspects, drop) }; };
  function step(from, to) { const s = state(), last = s[from].pop(); if (!last) return; s[to].push({ l: s.l, at: s.at }); s.l = last.l; s.at = last.at; draw(); }
  function turn(by) { const s = state(), all = M.screens(s.l).map((k) => k.at); s.at = Math.min(Math.max(s.at + by, all[0]), all.at(-1)); draw(); }
  function add(side) { const { l, at } = state(); change({ ...l, [side]: [...l[side], M.leaf()] }, at + (side === 'lead' ? -1 : 1)); }
  function removeScreen() {
    const { l, at } = state(), side = at < 0 ? 'lead' : 'trail', gone = M.leaves(root());
    change({ ...l, [side]: l[side].filter((_, i) => i !== Math.abs(at) - 1), aspects: without(l.aspects, gone), launch: without(l.launch, gone) }, at - Math.sign(at));
  }

  // `buttons`: false while a slider is dragged, which must not be replaced under the finger.
  function draw(buttons = true) {
    const { d, l, at } = state(), track = ed.querySelector('.track'), home = M.homeOf(l);
    const corner = (cls, name, on, paths, act) => E(`button.${cls}`, { type: 'button', title: name, 'aria-label': name, 'aria-pressed': String(!!on), onclick: act }, icon(paths));
    const zones = M.laid(l, d.w, d.h).map((z) => {
      const el = E('div.ez', { 'data-zone': z.id }, E('b', {}, M.label(l, z.id)), E('span', {}, `${Math.round(z.rect[2])} × ${Math.round(z.rect[3])}`), E('div.corner', {},
        corner('star', T('Default zone'), home === z.id, '<path d="M12 3.5l2.6 5.4 5.9.8-4.3 4.1 1 5.9-5.2-2.8-5.2 2.8 1-5.9-4.3-4.1 5.9-.8z"/>', () => { if (home !== z.id) change({ ...l, home: z.id }); }),
        corner('aspect', T('Aspect ratio'), l.aspects[z.id], '<path d="M3 5h18v14H3zM7 12V9h3M17 12v3h-3"/>', (e) => aspects(z.id, e.currentTarget)),
        corner('launch', T('App launcher'), l.launch[z.id], '<path d="M5 5h4v4H5zM15 5h4v4h-4zM5 15h4v4H5zM15 15h4v4h-4z"/>', () => change({ ...l, launch: l.launch[z.id] ? without(l.launch, [z.id]) : { ...l.launch, [z.id]: true } }))));
      el.inert = z.at !== at;
      css(el, part(d, z.rect));
      return el;
    });
    let started = null;
    redraw(track, [...zones, ...lines(l, d, at, {
      near: 20,
      start: () => { started = { l: state().l, at }; preview(null); view.classList.add('resizing'); },
      move: (id, ratio) => {
        const s = state(), next = M.movingLine(root(), id, ratio, area(s.l, d), s.l.least, s.l.aspects, laidNode(s.l, d));
        if (started) { s.past.push(started); s.future = []; started = null; }
        if (next) s.l = M.withRoot(s.l, at, next);
        draw();
      },
      end: () => view.classList.remove('resizing'),
      drop: (id) => { const gone = M.leaves(M.find(root(), id)); preview(null); change(withRoot(M.collapsing(root(), id), gone)); },
    })]);
    track.style.transform = `translateX(${-at * 100}%)`;
    if (buttons) drawTools();
  }

  // MARK: The buttons at the top
  // They show while the pointer is up there or one of their boxes is open; a touch screen has no pointer to bring there, so there they stay.
  const showTools = () => { const s = state(); tools.classList.toggle('show', s.top || !!s.pop || matchMedia('(hover: none)').matches); };
  function drawTools() {
    const { d, l, at, past, future, pop } = state(), all = M.screens(l).map((k) => k.at), focus = document.activeElement?.dataset?.tool;
    const tool = (id, name, paths, act, off) => E('button', { type: 'button', 'data-tool': id, title: T(name), 'aria-label': T(name), disabled: !!off, 'aria-expanded': ['shapes', 'grid', 'spacing', 'info'].includes(id) ? String(pop === id) : null, onclick: act }, icon(paths));
    const popper = (id) => () => open(pop === id ? null : id);
    const row = E('div.row', {},
      tool('close', 'Close', '<path d="M6 6l12 12M18 6L6 18"/>', close), E('hr'),
      tool('undo', 'Undo', '<path d="M8 5L4 9l4 4M4 9h10a5 5 0 0 1 0 10h-3"/>', () => step('past', 'future'), !past.length),
      tool('redo', 'Redo', '<path d="M16 5l4 4-4 4M20 9H10a5 5 0 0 0 0 10h3"/>', () => step('future', 'past'), !future.length), E('hr'),
      tool('shapes', 'Layouts', '<path d="M4 4h7v7H4zM13 4h7v7h-7zM4 13h7v7H4zM13 13h7v7h-7z"/>', popper('shapes')),
      tool('grid', 'Grid', '<path d="M4 4h16v16H4zM4 9.3h16M4 14.6h16M9.3 4v16M14.6 4v16"/>', popper('grid')),
      tool('spacing', 'Spacing', '<path d="M4 7h9M17 7h3M4 12h3M11 12h9M4 17h9M17 17h3M15 5v4M9 10v4M15 15v4"/>', popper('spacing')),
      tool('reset', 'Reset', '<path d="M5 12a7 7 0 1 0 2.5-5.4M5 4v4h4"/>', () => change(withRoot(M.leaf(M.leaves(root())[0])))),
      tool('info', 'Info', '<path d="M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM12 11v5M12 7.6v.1"/>', popper('info')), E('hr'),
      tool('lead', 'Add a screen on the left', '<path d="M4 5v14M20 12H8M12 8l-4 4 4 4"/>', () => add('lead'), at !== all[0]),
      tool('trail', 'Add a screen on the right', '<path d="M20 5v14M4 12h12M12 8l4 4-4 4"/>', () => add('trail'), at !== all.at(-1)),
      at !== 0 && tool('drop', 'Remove screen', '<path d="M5 7h14M10 4h4M7 7l1 13h8l1-13"/>', removeScreen), E('hr'),
      E('button.prominent', { type: 'button', 'data-tool': 'apply', onclick: apply }, T('Apply')));
    tools.replaceChildren(row, ...(pop ? [box(pop, d, l)] : []));
    tools.style.top = ed.getBoundingClientRect().top - view.getBoundingClientRect().top + 'px';
    if (focus) tools.querySelector(`[data-tool="${focus}"]`)?.focus({ preventScroll: true });
    showTools();
  }
  // Opens one of the boxes under the buttons. The grid is only tried on until its own Apply: closing the box puts the layout back.
  function open(pop) {
    const s = state();
    if (s.base) { s.l = s.base; s.base = null; }
    s.pop = pop;
    if (pop === 'grid') { s.base = s.l; s.grid = [1, 1]; tryGrid(true); } else draw();
  }
  function tryGrid(buttons = false) { const s = state(); s.l = s.base; s.l = withRoot(M.reusing(M.grid(...s.grid), M.leaves(root()))); draw(buttons); }
  function box(pop, d, l) {
    const s = state();
    const slider = (id, title, detail, value, [low, high, by], unit, act) => E('label.srow', {}, E('span', {}, E('b', {}, T(title)), E('small', {}, T(detail))),
      E('input', { type: 'range', 'data-tool': id, min: low, max: high, step: by, value, oninput: (e) => { act(+e.target.value); e.target.nextElementSibling.textContent = e.target.value + unit; } }), E('output', {}, value + unit));
    if (pop === 'info') return E('div.pop', {}, ...T('Click to split  ·  Hold ⇧ for a horizontal split\nDrag a line to resize  ·  Double-click a handle to remove it\nDrag a zone onto its neighbour to merge them').split('\n').map((line) => E('p', {}, line)),
      M.screens(l).length > 1 && E('p', {}, T('Scroll with two fingers or the mouse wheel to move between screens.')));
    if (pop === 'shapes') return E('div.pop.shapes', {}, M.suggested(d.w, d.h).map((make, i) => { const node = make(); return E('button', { type: 'button', 'aria-label': `${T('Layouts')} ${i + 1}`, onclick: () => { s.pop = null; change(withRoot(M.reusing(node, M.leaves(root())))); } }, PF.miniature(M.layout(node), d)); }));
    if (pop === 'grid') return E('div.pop', {}, slider('rows', 'Rows', 'How many zones are stacked from top to bottom.', s.grid[0], [1, 8, 1], '', (v) => { s.grid[0] = v; tryGrid(); }),
      slider('columns', 'Columns', 'How many zones stand side by side.', s.grid[1], [1, 8, 1], '', (v) => { s.grid[1] = v; tryGrid(); }),
      E('button.btn2.accent', { type: 'button', onclick: () => { s.past.push({ l: s.base, at: s.at }); s.future = []; s.base = s.pop = null; draw(); } }, T('Apply')));
    // Not a step of Undo, as in the app: these three are values of the layout, not its zones.
    const set = (key) => (v) => { s.l = { ...s.l, [key]: v }; draw(false); };
    return E('div.pop', {}, slider('gap', 'Gap between zones', 'Applies between zones only, never at screen edges.', l.gap, [0, 80, 4], ' px', set('gap')),
      slider('margin', 'Margin at screen edges', 'Space between the zones and the edges of the screen.', l.margin, [0, 80, 4], ' px', set('margin')),
      slider('least', 'Minimum zone size', "The layout editor won't split or resize a zone below this.", l.least, [240, 320, 4], ' px', set('least')));
  }
  function aspects(zone, button) {
    const { d, l } = state(), r = button.getBoundingClientRect(), now = l.aspects[zone]?.join(':');
    const fit = (a) => M.fitted(root(), { ...l.aspects, [zone]: a }, true, null, area(l, d), l.least, laidNode(l, d));
    PF.menu([{ title: T('Free'), tick: !now, do: () => { if (now) change({ ...l, aspects: without(l.aspects, [zone]) }); } }, ...M.ASPECTS.map((a) => ({
      title: a.join(':'), tick: now === a.join(':'), off: !fit(a), do: () => change({ ...M.withRoot(l, state().at, fit(a)), aspects: { ...l.aspects, [zone]: a } }),
    }))], r.left, r.top, { up: true });
  }

  // MARK: Splitting and merging
  let split = null, pointer = null;
  function place(e) { const { d, at } = state(), r = ed.querySelector('.stage').getBoundingClientRect(); return [((e.clientX - r.left) / r.width + at) * d.w, ((e.clientY - r.top) / r.height) * d.h]; }
  const zoneUnder = (p) => { const { d, l, at } = state(); return M.laid(l, d.w, d.h).find((z) => z.at === at && M.contains(z.rect, p)); };
  function hover(e) {
    const s = state();
    s.top = e.clientY - ed.getBoundingClientRect().top < 64;
    showTools();
    pointer = e;
    preview(e.pointerType !== 'mouse' || s.top || s.pop || e.buttons || e.target.closest('button, .line') ? null : place(e), e.shiftKey);
  }
  // Where a click would split the zone under the pointer: a line of its own colour, white on a half, a third and the like, red when the halves would be too small.
  function target(p, shift) {
    const z = p && zoneUnder(p);
    if (!z) return null;
    const { d, l } = state(), side = !shift, k = side ? 0 : 1, whole = M.inset(z.rect, -l.gap / 2), extent = whole[k + 2], valid = z.rect[k + 2] - l.gap >= 2 * l.least, low = (l.least + l.gap) / extent;
    let ratio = (p[k] - whole[k]) / extent, snapped = null;
    if (valid) { ratio = Math.min(Math.max(ratio, low), 1 - low); snapped = M.stepNear(ratio, extent, reach(d, 20)); if (snapped != null && snapped >= low && snapped <= 1 - low) ratio = snapped; else snapped = null; }
    return { z, side, ratio, valid, snapped, at: whole[k] + extent * ratio };
  }
  function preview(p, shift) {
    const ghost = ed.querySelector('.ghost'), { d } = state();
    split = target(p, shift);
    ghost.className = 'ghost';
    if (!split) return;
    const { z, side, at, valid, snapped } = split, r = local({ ...d, offset: state().at }, z.rect);
    ghost.classList.add('on', side ? 'v' : 'a', ...(valid ? (snapped != null ? ['step'] : []) : ['bad']));
    ghost.dataset.share = snapped != null ? M.shareOf(snapped).join('/') : '';
    css(ghost, part(d, side ? [at - state().at * d.w, r[1], 0, r[3]] : [r[0], at, r[2], 0]));
  }
  function press(e) {
    const s = state(), el = e.target.closest('.ez');
    if (e.button || e.target.closest('button') || !el) return;
    e.preventDefault();
    view.focus({ preventScroll: true });
    if (s.pop) return open(null);
    const { d, l } = s, from = el.dataset.zone, mine = M.laid(l, d.w, d.h).find((z) => z.id === from);
    let moved = false, onto = null, merged = null, note = null;
    follow(e, (m, x, y) => {
      if (!moved && Math.hypot(x, y) < 6) return;
      moved = true;
      preview(null);
      el.classList.add('taken');
      const z = zoneUnder(place(m));
      if (onto === z?.id) return;
      onto = z?.id;
      note?.remove();
      merged = note = null;
      if (!z || z.id === from) return;
      merged = M.merging(root(), from, z.id);
      note = E(`div.merge${merged ? '' : '.bad'}`, {}, merged && E('span', {}, T('Merge')));
      css(note, part(d, local({ ...d, offset: s.at }, merged ? M.union(mine.rect, z.rect) : z.rect)));
      ed.querySelector('.stage').append(note);
    }, (ok, m) => {
      el.classList.remove('taken');
      note?.remove();
      if (!ok || PF.S().editing !== s) return;
      if (merged) change(withRoot(merged, [from, onto]));
      if (moved) return;
      const cut = target(place(m), m.shiftKey);
      if (cut?.valid) { change(withRoot(M.splitting(root(), cut.z.id, cut.side, cut.ratio), [cut.z.id])); preview(null); }
    });
  }
  let last = 0;
  function wheel(e) {
    e.preventDefault();
    const by = Math.abs(e.deltaX) > Math.abs(e.deltaY) ? e.deltaX : e.deltaY, glide = e.timeStamp - last < 250;
    if (Math.abs(by) < 4) return;
    last = e.timeStamp;
    if (!glide) { preview(null); turn(Math.sign(by)); }
  }
  PF.editorKey = (e) => {
    const s = state(), command = e.metaKey || e.ctrlKey;
    if (e.target.closest?.('.veil')) return false;
    if (e.key === 'Shift' && pointer && !e.repeat && split) { preview(place(pointer), true); return true; }
    if (command && e.key.toLowerCase() === 'z') { if (e.shiftKey) step('future', 'past'); else step('past', 'future'); return true; }
    if (e.key === 'Escape') { if (s.pop) open(null); else close(); return true; }
    if (e.key === 'Enter' && !e.target.closest('button')) { apply(); return true; }
    if ((e.key === 'ArrowLeft' || e.key === 'ArrowRight') && !e.target.closest('.line, input')) { turn(e.key === 'ArrowLeft' ? -1 : 1); return true; }
    return false;
  };
  addEventListener('keyup', (e) => { if (e.key === 'Shift' && ed && pointer && split) preview(place(pointer), false); });
  addEventListener('resize', () => { if (state()) drawTools(); });
})();
