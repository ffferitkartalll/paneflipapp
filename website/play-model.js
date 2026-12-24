// The rules of the "try it" desktop, with no page in them: layout trees, strips, scenes' moves, the window search. Each follows the app's own type of that name.
// A node is a zone { id } or a split { id, side, ratio, a, b }; a rectangle is [x, y, width, height] in points.
const PFModel = (() => {
  // Not crypto.randomUUID: it is missing on a page that is not served securely.
  const uuid = () => '10000000-1000-4000-8000-100000000000'.replace(/[018]/g, (c) => (c ^ (crypto.getRandomValues(new Uint8Array(1))[0] & (15 >> (c / 4)))).toString(16)).toUpperCase();
  const leaf = (id = uuid()) => ({ id });
  const split = (side, ratio, a, b, id = uuid()) => ({ id, side, ratio, a, b });
  const isLeaf = (n) => !n.a;
  const leaves = (n) => (isLeaf(n) ? [n.id] : [...leaves(n.a), ...leaves(n.b)]);
  const inset = ([x, y, w, h], d) => [x + d, y + d, w - 2 * d, h - 2 * d];
  const contains = ([x, y, w, h], [px, py]) => px >= x && px < x + w && py >= y && py < y + h;
  const middle = ([x, y, w, h]) => [x + w / 2, y + h / 2];
  const union = (r, s) => { const x = Math.min(r[0], s[0]), y = Math.min(r[1], s[1]); return [x, y, Math.max(r[0] + r[2], s[0] + s[2]) - x, Math.max(r[1] + r[3], s[1] + s[3]) - y]; };

  // LayoutNode
  const halves = ([x, y, w, h], side, r) => (side ? [[x, y, w * r, h], [x + w * r, y, w - w * r, h]] : [[x, y, w, h * r], [x, y + h * r, w, h - h * r]]);
  const plain = (n, rect) => { if (isLeaf(n)) return [{ id: n.id, rect }]; const [p, q] = halves(rect, n.side, n.ratio); return [...plain(n.a, p), ...plain(n.b, q)]; };
  const lineArea = (rect, gap) => inset(rect, -gap / 2);
  const zones = (n, rect, gap = 0) => plain(n, lineArea(rect, gap)).map((z) => ({ id: z.id, rect: inset(z.rect, gap / 2) }));
  const dividers = (n, rect) => {
    if (isLeaf(n)) return [];
    const [p, q] = halves(rect, n.side, n.ratio);
    return [{ id: n.id, side: n.side, ratio: n.ratio, parent: rect, at: n.side ? rect[0] + rect[2] * n.ratio : rect[1] + rect[3] * n.ratio, extent: n.side ? rect[2] : rect[3] }, ...dividers(n.a, p), ...dividers(n.b, q)];
  };
  const find = (n, id) => (n.id === id ? n : isLeaf(n) ? null : find(n.a, id) || find(n.b, id));
  const replace = (n, id, make) => (n.id === id ? make(n) : isLeaf(n) ? n : { ...n, a: replace(n.a, id, make), b: replace(n.b, id, make) });
  const splitting = (n, zone, side, ratio) => replace(n, zone, (z) => split(side, ratio, z, leaf()));
  const collapsing = (n, line) => replace(n, line, (s) => leaf(leaves(s)[0]));
  // Only the line `id` moves: a line inside the zones beside it keeps its place. Null when a zone would get shorter than `least`.
  function rebuilt(n, old, now, id, ratio, least) {
    if (isLeaf(n)) return n;
    const k = n.side ? 0 : 1, [oa, ob] = halves(old, n.side, n.ratio);
    const r = n.id === id ? ratio : Math.abs(old[k] - now[k]) > 1e-9 || Math.abs(old[k + 2] - now[k + 2]) > 1e-9 ? (old[k] + old[k + 2] * n.ratio - now[k]) / now[k + 2] : n.ratio;
    const [na, nb] = halves(now, n.side, r);
    if (na[k + 2] < least - 1e-6 || nb[k + 2] < least - 1e-6) return null;
    const a = rebuilt(n.a, oa, na, id, ratio, least), b = a && rebuilt(n.b, ob, nb, id, ratio, least);
    return b ? { ...n, ratio: r, a, b } : null;
  }
  // The furthest place between where the line is and where it is asked to go that `attempt` accepts.
  function closest(current, wanted, attempt) {
    const node = attempt(wanted);
    if (node) return node;
    let good = current, bad = wanted;
    for (let i = 0; i < 30; i++) { const mid = (good + bad) / 2; if (attempt(mid)) good = mid; else bad = mid; }
    return attempt(good);
  }
  const moving = (n, id, ratio, rect, least) => closest(find(n, id).ratio, ratio, (r) => rebuilt(n, rect, rect, id, r, least));

  // Zones that keep a width-to-height ratio (LayoutNode+Aspect). `laid` measures the zones as they are drawn, with the gap.
  function stretching(n, zone, delta, tall, avoid, rect, least) {
    const r = plain(n, rect).find((z) => z.id === zone)?.rect;
    if (!r) return null;
    const k = tall ? 1 : 0, o = 1 - k;
    const borders = (d, edge) => d.id !== avoid && d.side !== tall && Math.abs(d.at - edge) < 0.5 && d.parent[o] <= r[o] + 0.5 && d.parent[o] + d.parent[o + 2] >= r[o] + r[o + 2] - 0.5;
    const lines = dividers(n, rect), far = lines.find((d) => borders(d, r[k] + r[k + 2])), near = lines.find((d) => borders(d, r[k])), d = far || near;
    return d ? moving(n, d.id, (d.at + (far ? delta : -delta) - d.parent[k]) / d.extent, rect, least) : null;
  }
  function fitted(n, aspects, heightFirst, avoid, rect, least, laid) {
    const order = leaves(n).filter((z) => aspects[z]);
    const size = (node, z) => laid(node).find((l) => l.id === z).rect, off = (node, z) => { const r = size(node, z); return Math.abs(r[2] / r[3] / (aspects[z][0] / aspects[z][1]) - 1) > 0.001; };
    let node = n;
    for (let i = 0; i <= order.length; i++) {
      const z = order.find((o) => off(node, o));
      if (!z) return node;
      const r = size(node, z), k = aspects[z][0] / aspects[z][1];
      const next = (heightFirst ? [true, false] : [false, true]).reduce((done, tall) => done || stretching(node, z, tall ? r[2] / k - r[3] : r[3] * k - r[2], tall, avoid, rect, least), null);
      if (!next) return null;
      node = next;
    }
    return order.some((z) => off(node, z)) ? null : node;
  }
  function movingLine(n, id, ratio, rect, least, aspects, laid) {
    const line = find(n, id);
    if (!leaves(n).some((z) => aspects[z])) return moving(n, id, ratio, rect, least);
    return closest(line.ratio, ratio, (r) => { const node = rebuilt(n, rect, rect, id, r, least); return node && fitted(node, aspects, line.side, id, rect, least, laid); });
  }

  function build(rects, area) {
    if (rects.length === 1) return leaf(rects[0].id);
    for (const side of [true, false]) {
      const k = side ? 0 : 1, end = area[k] + area[k + 2];
      for (const c of [...new Set(rects.map((z) => z.rect[k] + z.rect[k + 2]))].sort((p, q) => p - q)) {
        if (c <= area[k] + 0.5 || c >= end - 0.5) continue;
        const first = rects.filter((z) => z.rect[k] + z.rect[k + 2] <= c + 0.5), second = rects.filter((z) => z.rect[k] >= c - 0.5);
        if (first.length + second.length !== rects.length || !first.length || !second.length) continue;
        const ratio = (c - area[k]) / area[k + 2], [p, q] = halves(area, side, ratio), a = build(first, p), b = a && build(second, q);
        if (b) return split(side, ratio, a, b);
      }
    }
    return null;
  }
  const UNIT = [0, 0, 1000, 1000];
  // Two zones become one when they form a rectangle and the rest can still be cut edge to edge.
  function merging(n, a, b) {
    const all = zones(n, UNIT), p = all.find((z) => z.id === a), q = all.find((z) => z.id === b);
    if (!p || !q || a === b) return null;
    const u = union(p.rect, q.rect);
    if (Math.abs(u[2] * u[3] - p.rect[2] * p.rect[3] - q.rect[2] * q.rect[3]) >= 1) return null;
    return build([...all.filter((z) => z !== p && z !== q), { id: a, rect: u }], UNIT);
  }
  function reusing(n, ids) {
    const rest = [...ids], walk = (m) => { if (isLeaf(m)) return leaf(rest.shift() ?? m.id); const a = walk(m.a); return { ...m, a, b: walk(m.b) }; };
    return walk(n);
  }
  const renewed = (n, map) => (isLeaf(n) ? leaf((map[n.id] = uuid())) : split(n.side, n.ratio, renewed(n.a, map), renewed(n.b, map)));

  // LayoutPreset
  const beside = (r, a, b) => split(true, r, a, b), above = (r, a, b) => split(false, r, a, b);
  const columns = (n) => (n === 1 ? leaf() : beside(1 / n, leaf(), columns(n - 1))), rows = (n) => (n === 1 ? leaf() : above(1 / n, leaf(), rows(n - 1)));
  const grid = (r, c) => (r === 1 ? columns(c) : above(1 / r, columns(c), grid(r - 1, c)));
  const PRESETS = {
    columns2: () => columns(2), columns3: () => columns(3), columns4: () => columns(4), rows2: () => rows(2), grid2x2: () => grid(2, 2), grid2x3: () => grid(2, 3),
    mainLeft: () => beside(0.7, leaf(), leaf()), mainRight: () => beside(0.3, leaf(), leaf()), mainTop: () => above(0.7, leaf(), leaf()), centre: () => beside(0.25, leaf(), beside(2 / 3, leaf(), leaf())),
    mainLeftTwoColumns: () => beside(0.5, leaf(), columns(2)), mainLeftStackedRight: () => beside(0.65, leaf(), above(0.5, leaf(), leaf())),
    stackedLeftMainRight: () => beside(0.35, above(0.5, leaf(), leaf()), leaf()), mainLeftThreeRight: () => beside(0.6, leaf(), rows(3)),
    mainTopThreeBelow: () => above(0.6, leaf(), columns(3)), bannerTop: () => above(0.3, leaf(), columns(2)),
  };
  // The two shapes of display the demo has: very wide and wide.
  const suggested = (w, h) => (w / h >= 2
    ? ['columns3', 'centre', 'columns2', 'columns4', 'mainLeft', 'mainRight', 'mainLeftTwoColumns', 'grid2x2', 'grid2x3', 'mainLeftStackedRight', 'stackedLeftMainRight']
    : ['columns2', 'grid2x2', 'columns3', 'mainLeft', 'mainRight', 'mainLeftTwoColumns', 'mainLeftStackedRight', 'stackedLeftMainRight', 'mainLeftThreeRight', 'centre', 'rows2', 'mainTop', 'bannerTop', 'grid2x3', 'mainTopThreeBelow']).map((id) => PRESETS[id]);

  // SplitSnap and ZoneAspect
  const SHARES = [[1, 4], [1, 3], [1, 2], [2, 3], [3, 4]];
  const shareOf = (r) => SHARES.find(([p, q]) => Math.abs(p / q - r) < 1e-4);
  const stepNear = (r, extent, distance) => { const s = SHARES.map(([p, q]) => p / q).reduce((x, y) => (Math.abs(x - r) <= Math.abs(y - r) ? x : y)); return Math.abs(s - r) * extent < distance ? s : null; };
  const ASPECTS = [[1, 1], [4, 3], [3, 2], [16, 10], [16, 9], [21, 9], [3, 4], [2, 3], [10, 16], [9, 16], [9, 21]];

  // NamedLayout and StripLayout: `lead` and `trail` are the screens beyond the edges, the nearest first, each as wide as the screen.
  const layout = (root = leaf(), over = {}) => ({ id: uuid(), name: '', root, lead: [], trail: [], gap: 0, margin: 0, least: 240, home: null, aspects: {}, launch: {}, ...over });
  const added = (root) => layout(root, { gap: 20, margin: 20 });
  const screens = (l) => [...l.lead.map((root, i) => ({ at: -1 - i, root })).reverse(), { at: 0, root: l.root }, ...l.trail.map((root, i) => ({ at: i + 1, root }))];
  const rootAt = (l, at) => (at < 0 ? l.lead[-at - 1] : at > 0 ? l.trail[at - 1] : l.root);
  const withRoot = (l, at, root) => {
    const swap = (list, i) => list.map((r, j) => (j === i ? root : r));
    return at < 0 ? { ...l, lead: swap(l.lead, -at - 1) } : at > 0 ? { ...l, trail: swap(l.trail, at - 1) } : { ...l, root };
  };
  const zoneIDs = (l) => screens(l).flatMap((s) => leaves(s.root));
  const homeOf = (l) => (zoneIDs(l).includes(l.home) ? l.home : leaves(l.root)[0]);
  const screenOf = (l, zone) => screens(l).find((s) => leaves(s.root).includes(zone))?.at;
  // 1, 2, 3 on the screen; -1, +1 on the nearest one beyond an edge, --1, ++1 on the next.
  function label(l, zone) {
    const at = screenOf(l, zone), ids = leaves(rootAt(l, at)), i = ids.indexOf(zone);
    return at < 0 ? '-'.repeat(-at) + (ids.length - i) : '+'.repeat(at) + (i + 1);
  }
  // Every zone of the strip with its place in points, the screens beyond the edges beside the screen.
  const laid = (l, w, h) => screens(l).flatMap((s) => zones(s.root, inset([s.at * w, 0, w, h], l.margin), l.gap).map((z) => ({ ...z, at: s.at })));
  // Where a layout can come to rest: at each screen and, when asked, at the lines between zones.
  function rests(l, lines) {
    const all = screens(l).map((s) => s.at), last = all.at(-1);
    if (lines) for (const s of screens(l)) for (const d of dividers(s.root, [s.at, 0, 1, 1])) if (d.side && d.at < last) all.push(d.at);
    return [...new Set(all.map((x) => +x.toFixed(6)))].sort((p, q) => p - q);
  }
  function copy(l, name = '') {
    const map = {}, again = (o) => Object.fromEntries(Object.entries(o).filter(([k]) => map[k]).map(([k, v]) => [map[k], v]));
    const c = { ...l, id: uuid(), name, root: renewed(l.root, map), lead: l.lead.map((r) => renewed(r, map)), trail: l.trail.map((r) => renewed(r, map)) };
    return { ...c, home: map[l.home] ?? null, aspects: again(l.aspects), launch: again(l.launch) };
  }

  // The file of a layout, as the app writes and reads it.
  const encode = (n) => (isLeaf(n) ? { leaf: { _0: n.id } } : { split: { id: n.id, sideBySide: n.side, ratio: n.ratio, first: encode(n.a), second: encode(n.b) } });
  function toFile(l) {
    const areas = (list) => list.map((r) => ({ id: uuid(), width: 1, root: encode(r) }));
    return JSON.stringify({ id: l.id, name: l.name, root: encode(l.root), ...(l.home ? { defaultZoneID: l.home } : {}), leading: areas(l.lead), trailing: areas(l.trail), gap: l.gap, edgeMargin: l.margin, minZoneSize: l.least,
      zoneNames: [], zoneAspects: Object.entries(l.aspects).flatMap(([zone, [width, height]]) => [zone, { width, height }]), launcherZones: Object.keys(l.launch) }, null, 2);
  }
  function fromFile(text) {
    const f = JSON.parse(text);
    const number = (v, low, high, otherwise) => { if (v == null && otherwise !== undefined) return otherwise; if (typeof v !== 'number' || !(v >= low && v <= high)) throw new Error('A number is out of range'); return v; };
    const id = (v) => { if (!/^[0-9a-f-]{36}$/i.test(v)) throw new Error('Not an identifier'); return v; };
    const decode = (n) => (n.leaf ? leaf(id(n.leaf._0)) : split(!!n.split.sideBySide, number(n.split.ratio, 0.001, 0.999), decode(n.split.first), decode(n.split.second)));
    const aspects = {}, list = f.zoneAspects ?? [];
    for (let i = 0; i + 1 < list.length; i += 2) aspects[id(list[i])] = [number(list[i + 1].width, 1, 100), number(list[i + 1].height, 1, 100)];
    return copy(layout(decode(f.root), {
      lead: (f.leading ?? []).map((a) => decode(a.root)), trail: (f.trailing ?? []).map((a) => decode(a.root)), gap: number(f.gap, 0, 80, 20), margin: number(f.edgeMargin, 0, 80, 20), least: number(f.minZoneSize, 240, 320, 240),
      home: f.defaultZoneID ?? null, aspects, launch: Object.fromEntries((f.launcherZones ?? []).map((z) => [id(z), true])),
    }), String(f.name ?? '').slice(0, 80));
  }

  // SceneMoves.automatic: the default zone goes to the default zone, every other to the nearest other one, else beyond an edge on the side it lay on.
  function moves(from, to) {
    const home = homeOf(to), others = zones(to.root, UNIT).filter((z) => z.id !== home), here = zones(from.root, UNIT), order = zoneIDs(from), mine = homeOf(from);
    const far = (p, q) => { const [a, b] = [middle(p), middle(q)]; return Math.hypot(a[0] - b[0], a[1] - b[1]); };
    const left = to.lead.flatMap(leaves), right = to.trail.flatMap(leaves), map = {};
    order.forEach((zone, i) => {
      const r = here.find((z) => z.id === zone)?.rect;
      if (zone === mine) map[zone] = home;
      else if (r && others.length) map[zone] = others.reduce((p, q) => (far(p.rect, r) <= far(q.rect, r) ? p : q)).id;
      else map[zone] = (i < order.indexOf(mine) ? left[0] ?? right[0] : right[0] ?? left[0]) ?? home;
    });
    return map;
  }

  // ZoneNeighbour: zones that face this one first, then the nearer, then the number closest to this zone's (the later on a tie). `list` holds { id, rect, number }.
  function neighbour(from, dir, list) {
    const a = from.rect, c = dir === 'left' || dir === 'right' ? 1 : 0;
    const gap = (b) => ({ right: b[0] - a[0] - a[2], left: a[0] - b[0] - b[2], down: b[1] - a[1] - a[3], up: a[1] - b[1] - b[3] })[dir];
    const score = ({ rect: b, number }) => {
      const faces = Math.min(a[c] + a[c + 2], b[c] + b[c + 2]) > Math.max(a[c], b[c]);
      return [faces ? 0 : 1, Math.round(Math.max(gap(b), 0)), faces ? Math.abs(number - from.number) : 0, faces ? -number : 0, Math.abs(a[c] + a[c + 2] / 2 - b[c] - b[c + 2] / 2)];
    };
    return ranked(list.filter((z) => z.id !== from.id && gap(z.rect) >= -2).map((z) => ({ id: z.id, s: score(z) })))[0];
  }
  // The identifiers by their scores, compared place by place, the smallest first.
  const ranked = (list) => list.sort((p, q) => { const k = p.s.findIndex((v, i) => v !== q.s[i]); return k < 0 ? 0 : p.s[k] - q.s[k]; }).map((m) => m.id);

  // WindowSearch: every word is found in the title or, less well, in the app's name; the best match first.
  const fold = (s) => s.toLowerCase().replace(/ı/g, 'i').normalize('NFD').replace(/\p{M}/gu, '');
  function search(query, items) {
    const words = fold(query).split(/\s+/).filter(Boolean);
    if (!words.length) return [];
    const rank = (word, text, whole) => {
      if (whole && text === word) return [0, 0];
      if (text.startsWith(word)) return [1, 0];
      const starts = [...text.matchAll(/(?<![\p{L}\p{N}])[\p{L}\p{N}]/gu)].find((m) => text.startsWith(word, m.index)), inside = text.indexOf(word);
      return starts ? [2, starts.index] : inside >= 0 ? [3, inside] : null;
    };
    return ranked(items.map((it, place) => {
      const title = fold(it.title), other = fold(it.app);
      let tier = 0, position = Infinity;
      for (const [i, word] of words.entries()) {
        const own = rank(word, title, words.length === 1), hit = own ?? rank(word, other, false);
        if (!hit) return null;
        tier += hit[0] + (own ? 0 : 4);
        if (own && i === 0) position = own[1];
      }
      return { id: it.id, s: [tier, position, title.length, place] };
    }).filter(Boolean));
  }

  return { leaf, leaves, inset, contains, middle, union, zones, dividers, lineArea, find, splitting, collapsing, movingLine, fitted, merging, reusing, grid, suggested, shareOf, stepNear, ASPECTS,
    layout, added, screens, rootAt, withRoot, zoneIDs, homeOf, label, laid, rests, copy, toFile, fromFile, moves, neighbour, search };
})();
