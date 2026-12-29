// How the "try it" desktop begins: PaneFlip is opened for the first time, asks for what it needs, and starts. Also the pretend System Settings, the Terminal,
// quitting and starting again, and the row of buttons under the desktop for what a visitor has no key or button for.
(() => {
  const { T, t, E, dir, root, view, over, bar, tip, page, still } = PF;
  const wait = (ms) => new Promise((done) => setTimeout(done, still ? 0 : ms));
  let perm = null, system = null, terminal = null, busy = false;
  const ready = () => Object.values(PF.S().granted).every(Boolean);
  view.setAttribute('aria-label', 'PaneFlip');

  // MARK: Start and quit
  // The Dock slides out, the other one takes its place and slides in, as in the app.
  async function docks(change) {
    const boxes = PF.shown().map((d) => page(d).box);
    boxes.forEach((b) => b.classList.add('away'));
    await wait(450);
    change();
    PF.render();
    boxes.forEach((b) => b.classList.remove('away'));
    await wait(450);
  }
  async function start() {
    if (busy || PF.S().running) return;
    busy = true;
    perm?.el.remove();
    perm = null;
    await docks(() => { const S = PF.S(); S.running = true; S.fold = { all: S.set.hideClosed, but: new Set() }; });
    busy = false;
    PF.render();
    view.focus({ preventScroll: true });
  }
  // Opened from its icon: straight to work when nothing is missing, else the window that says what is.
  function launch() {
    if (busy) return;
    if (PF.S().running) return PF.settings(true);
    if (ready()) return start();
    perm ??= PF.panel('perm', 'PaneFlip', closePerm);
    PF.render();
  }
  function closePerm() { perm?.el.remove(); perm = null; PF.render(); view.focus({ preventScroll: true }); }
  PF.quit = async (then) => {
    const S = PF.S();
    if (busy || !S.running) return;
    busy = true;
    PF.closeEditor();
    PF.settings(false);
    S.mc = S.launcher = null;
    S.sticky.clear();
    PF.endEdges();
    PF.endBig();
    PF.hideNotice();
    await docks(() => { S.running = false; });
    busy = false;
    then?.();
    PF.render();
  };
  PF.restart = (then) => PF.quit(async () => { then?.(); await wait(600); start(); });

  // MARK: What PaneFlip needs
  const ROWS = [
    ['sip', 'System Integrity Protection', 'PaneFlip does not run while System Integrity Protection is on. Restart in macOS Recovery, run “csrutil disable” in Terminal and restart.', 'M12 3l7 3v5c0 5-3 8-7 10-4-2-7-5-7-10V6zM9.5 11h5v4h-5zM10.5 11V9.6a1.5 1.5 0 0 1 3 0V11'],
    ['boot', 'Boot Argument', 'Run “sudo nvram boot-args=-arm64e_preview_abi” in Terminal with System Integrity Protection off, then restart.', 'M3 5h18v14H3zM7 9l3 3-3 3M12 15h5'],
    ['access', 'Accessibility', 'Lets PaneFlip see the windows of other apps and move them into zones.', 'M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM12 7.5v.1M7.5 10l4.5 1 4.5-1M12 11v3l-2 4M12 14l2 4'],
  ];
  function drawPerm() {
    if (!perm) return;
    const { granted } = PF.S(), had = perm.el.contains(document.activeElement);
    perm.title('PaneFlip');
    perm.body.replaceChildren(E('h3', {}, T('PaneFlip cannot start yet')), E('p.note', {}, T('PaneFlip needs everything below. This window updates as soon as a permission is granted.')), ...ROWS.map(([id, title, text, path]) => E('div.prow', {},
      h(`<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><path d="${path}"/></svg>`),
      E('span.grow', {}, E('b', {}, T(title)), E('small', {}, T(text)), id === 'access' && !granted[id] && E('button.link', { type: 'button', onclick: () => PF.system(true) }, T('Open System Settings'))),
      granted[id] ? E('em', {}, '✓ ', T('Granted')) : id === 'access' && E('button.btn2', { type: 'button', onclick: ask }, T('Grant Access')))),
    E('div.row', {}, E('button.btn2', { type: 'button', onclick: closePerm }, T('Quit')), E('button.btn2.accent', { type: 'button', disabled: !ready(), onclick: start }, T('Continue'))));
    if (had) (perm.body.querySelector('.accent:not(:disabled)') ?? perm.el).focus({ preventScroll: true });
  }
  const ask = () => PF.dialog(t('play.ask', '“PaneFlip” would like to control this computer using accessibility features.'), [[T('Open System Settings'), () => PF.system(true), 'accent'], [t('play.deny', 'Deny')]]);

  // MARK: The pretend system
  PF.system = (on) => {
    const S = PF.S();
    S.systemOpen = on;
    if (!on) { system?.el.remove(); system = null; } else if (!system) system = PF.panel('system', '', () => PF.system(false)); else over.append(system.el);
    PF.render();
    if (!on) view.focus({ preventScroll: true });
  };
  function drawSystem() {
    if (!system) return;
    const S = PF.S(), side = S.displays[1], id = document.activeElement?.dataset?.sys;
    const row = (key, name, on, act, icon) => E('label.srow', {}, icon, E('span.grow', {}, name), E('input.switch', { type: 'checkbox', role: 'switch', checked: on, 'data-sys': key, onchange: act }));
    system.title(t('play.sysset', 'System Settings'));
    system.body.replaceChildren(E('div.group', {}, E('h4', {}, T('Accessibility')), E('p.note', {}, t('play.sys.access', 'Allow the apps below to control your computer.')), E('div.card2', {}, row('access', 'PaneFlip', S.granted.access, async (e) => {
      S.granted.access = e.target.checked;
      // Taken away while the app runs: it stops and shows what is missing.
      if (S.running && !S.granted.access) PF.quit(launch); else PF.render();
    }, E('img', { src: 'app-icon-light.png', alt: '' })))),
    E('div.group', {}, E('h4', {}, T('Displays')), E('div.card2', {}, row('side', `${side.name()} · ${side.w}×${side.full}`, side.on, () => PF.plug(side, !side.on)))));
    if (id) system.body.querySelector(`[data-sys="${id}"]`)?.focus({ preventScroll: true });
  }
  // The Mac goes black, then `during` fills the time until the desktop comes back.
  async function reboot(during) {
    busy = true;
    closePerm();
    PF.system(false);
    const black = E('div.black', {}, E('i'));
    over.append(black);
    await wait(1500);
    if (during) { black.replaceChildren(); await during(black); black.replaceChildren(E('i')); await wait(1500); }
    black.remove();
    busy = false;
    PF.render();
    view.focus({ preventScroll: true });
  }
  // A Terminal with the command written out: Return runs it and shows the answer, the button after it restarts. Resolves with the restart.
  const command = (box, title, line, answer, onclose) => new Promise((done) => {
    const out = E('pre', { dir: 'ltr' }, '$ ', E('b', {}, line), E('i', {}, ' '));
    const run = E('button.btn2.accent', { type: 'button', onclick: () => {
      out.append('\n' + answer);
      const again = E('button.btn2.accent', { type: 'button', onclick: () => { el.remove(); done(); } }, t('play.reboot', 'Restart the Mac'));
      run.replaceWith(again);
      again.focus({ preventScroll: true });
    } }, `${T('Return')} ↩`);
    const el = E('section.pwin.term', { role: 'dialog', 'aria-label': title, dir: dir() }, E('div.ptitle', {}, onclose && E('button.shut', { type: 'button', 'aria-label': T('Close'), onclick: onclose }), E('b', {}, title)), E('div.pbody', {}, out, E('div.row', {}, run)));
    box.append(el);
    run.focus({ preventScroll: true });
  });
  const shell = () => PF.app('shell').name();
  const recovery = () => reboot(async (black) => {
    await command(black, `macOS Recovery · ${shell()}`, 'csrutil disable', 'System Integrity Protection is off.');
    PF.S().granted.sip = true;
  });
  async function bootArgument() {
    if (terminal) return;
    terminal = true;
    const close = () => { over.querySelector(':scope > .term')?.remove(); terminal = null; };
    await command(over, shell(), 'sudo nvram boot-args=-arm64e_preview_abi', 'boot-args\t-arm64e_preview_abi', close);
    terminal = null;
    PF.S().granted.boot = true;
    reboot();
  }

  // MARK: Under the desktop
  // The step that comes next: what the line says, and the button for what happens outside the desktop.
  function stage() {
    const S = PF.S(), { sip, boot, access } = S.granted;
    if (S.editing) return [t('play.tip.editor', 'Click a zone to split it, drag a line to move it. The buttons are at the top edge of the display. Apply brings the layout to the desktop.')];
    if (S.running) return [Object.values(PF.scene().stacks).some((z) => z.length)
      ? t('play.tip.use', 'Click a zone’s number in the Dock for its windows, the 0 for every zone. Right-click an app’s icon to send it to another zone.')
      : PF.shown().some((d) => PF.layoutOf(d).lead.length + PF.layoutOf(d).trail.length || PF.M.zoneIDs(PF.layoutOf(d)).length > 1)
        ? t('play.tip.drag', 'Hold the keys and drag a window into a zone, or drag an app’s icon to a zone’s number in the Dock.')
        : t('play.tip.first', 'PaneFlip runs, and every window is still in no zone. Right-click the first button of the Dock and choose Edit Layout to draw your zones.')];
    if (!perm && !sip) return [t('play.tip.open', 'A Mac that has never seen PaneFlip. Open it from its icon on the desktop.'), t('play.open', 'Open PaneFlip'), launch];
    if (!perm) return [t('play.tip.again', 'PaneFlip is not running. Open it from its icon on the desktop.'), t('play.open', 'Open PaneFlip'), launch];
    if (!sip) return [t('play.tip.sip', 'First, System Integrity Protection is turned off in macOS Recovery.'), t('play.recovery', 'Restart in macOS Recovery'), recovery];
    if (!boot) return [t('play.tip.boot', 'Next, one command in the Terminal and a restart.'), t('play.terminal', 'Open the Terminal'), bootArgument];
    if (!access) return [t('play.tip.access', 'Last, press Grant Access and turn PaneFlip on in System Settings.')];
    return [t('play.tip.go', 'Everything is granted. Press Continue.')];
  }
  const signs = (name) => E('span.combo', {}, PF.signs(PF.S().keys[name]).map((k) => E('kbd', {}, k)));
  let drawn;
  PF.drawControls = () => {
    const S = PF.S(), [text, next, act] = stage(), side = S.displays[1], off = !!S.editing;
    if (tip.textContent !== text) tip.textContent = text;
    drawIcon();
    drawPerm();
    drawSystem();
    const sign = JSON.stringify([text, next, off, S.running, S.keys, [...S.sticky], side.on, S.edges && 1, S.mc && (S.mc.zone ?? 0), !!S.big, S.set.navigation, document.documentElement.lang, !!document.fullscreenElement]);
    if (drawn === sign) return;
    drawn = sign;
    // Pressed without taking the keyboard from the desktop.
    const button = (title, run, { keys, on, dim, look } = {}) => E(`button${look ? '.' + look : ''}`, { type: 'button', 'aria-pressed': on === undefined ? null : String(on), disabled: !!dim, onpointerdown: (e) => e.preventDefault(), onclick: run }, keys && signs(keys), title);
    const action = (name, title, more) => button(T(title), PF.ACTIONS[name], { keys: name, dim: off, ...more }), way = { dim: off || !S.set.navigation };
    const at = [...bar.querySelectorAll('button')].indexOf(document.activeElement);
    bar.replaceChildren(...(S.running ? [
      button(T('Hold while dragging a window'), () => { if (!S.sticky.size) S.keys.snap.forEach((k) => S.sticky.add(k)); else S.sticky.clear(); PF.render(); }, { keys: 'snap', on: S.sticky.size > 0, dim: off }),
      action('zoneWindows', 'Zone windows', { on: !!S.mc?.zone }), action('grid', 'Layout grid', { on: S.mc?.zone === null }), action('enlarge', 'Enlarge window', { on: !!S.big }), button(T('Edit the zone edges'), () => PF.edges(!S.edges), { keys: 'edges', on: !!S.edges, dim: off }),
      action('up', 'Zone above', way), action('left', 'Zone on the left', way), action('down', 'Zone below', way), action('right', 'Zone on the right', way), action('scrollLeft', 'Scroll to the left'), action('scrollRight', 'Scroll to the right'), action('undo', 'Undo the last window action'),
    ] : [next && button(next, act, { look: 'accent' }), !ready() && button(t('play.skip', 'Skip the setup'), skip)].filter(Boolean)),
    button(side.on ? t('play.unplug', 'Unplug the small display') : t('play.plug', 'Connect a small display'), () => PF.plug(side, !side.on), { dim: off }),
    ...(document.fullscreenEnabled ? [button(document.fullscreenElement ? t('play.window', 'Leave full screen') : t('play.full', 'Full screen'), () => { if (document.fullscreenElement) document.exitFullscreen(); else root.requestFullscreen(); })] : []),
    button(t('play.reset', 'Start over'), again));
    if (at >= 0) bar.querySelectorAll('button')[at]?.focus({ preventScroll: true });
  };
  function skip() { if (busy) return; Object.keys(PF.S().granted).forEach((k) => { PF.S().granted[k] = true; }); PF.system(false); over.querySelector(':scope > .term')?.remove(); terminal = null; start(); }
  function again() {
    if (busy) return;
    PF.closeEditor();
    PF.endBig();
    PF.settings(false);
    PF.hideNotice();
    perm = system = terminal = null;
    over.replaceChildren();
    PF.fresh();
    PF.render();
  }
  // The app's icon on the desktop.
  let icon;
  function drawIcon() {
    icon ??= E('button.dicon', { type: 'button', onclick: launch }, E('img', { src: 'app-icon-light.png', alt: '' }), E('span', {}, 'PaneFlip'));
    const { screen } = page(PF.S().displays[0]);
    if (icon.parentNode !== screen) screen.prepend(icon);
  }

  document.addEventListener('i18n', () => { PF.S().mc = null; PF.hideNotice(); PF.drawSettings(); PF.drawEditor(); PF.render(); });
  document.addEventListener('fullscreenchange', () => PF.render());
  PF.render();
})();
