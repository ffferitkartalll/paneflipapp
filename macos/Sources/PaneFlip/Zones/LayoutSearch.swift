import AppKit
import PaneFlipCore

/// The search of the layout's Mission Control, as the layout's grid had it: the cards that do not match are dimmed, the best match is marked (its
/// display turns to it), Tab to the next, Return chooses the marked one, Escape ends the search before it closes anything.
// shortcut: apps of the zones that are not open have no card in the system's Mission Control, so they are not matched.
final class LayoutSearch {
    private let layout: LayoutMissionControl
    private let source: () -> ZoneCardSource?
    private let screens: ScreenProviding
    private let cards: ZoneCardPointing
    private let dimmer: WindowDimming
    private let shown: LayoutSearchShowing
    private let appName: (String) -> String
    private let search = LayoutGridSearch()
    private var entries: [(window: CGWindowID, name: String, app: String)] = []
    private var applied = ""
    private var index = 0
    /// The marked window, and where the pointer was then: a pointer that moved since has taken the mark along.
    private var mark: (window: CGWindowID, pointer: CGPoint)?
    private var generation = 0
    /// The cards are read again twice a second, as the grid did (a window may go while it is open).
    private var reading: Timer?
    /// The cards the bar goes by (a turn may take one away, so the furthest in counts), and the heights learnt for windows as high as they were.
    private var leads: [CGWindowID: CardProgress] = [:]
    private var learnt: [CGWindowID: (home: CGFloat, card: CGFloat)] = [:]
    private var frames: Timer?
    private var followed: CGFloat?
    private let touching: () -> Bool
    private var barPoint: CGPoint?
    /// Once the cards stand where a turn takes them.
    var settle: (@escaping () -> Void) -> Void = { then in DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: then) }

    init(layout: LayoutMissionControl, source: @escaping () -> ZoneCardSource?, screens: ScreenProviding, cards: ZoneCardPointing, dimmer: WindowDimming,
         shown: LayoutSearchShowing, appName: @escaping (String) -> String, touching: @escaping () -> Bool = { false }) {
        self.touching = touching
        self.layout = layout
        self.source = source
        self.screens = screens
        self.cards = cards
        self.dimmer = dimmer
        self.shown = shown
        self.appName = appName
        search.onChange = { [weak self] in self?.searchChanged() }
        search.onClear = { [weak self] in self?.exit() }
    }

    /// The layout's Mission Control opened.
    func begin() {
        stopFollowing()
        reading?.invalidate()
        reset()
        refresh()
        reading = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.refresh() }
        guard let bar = layout.bar else { return }
        barPoint = CGPoint(x: bar.screen.axVisible.midX, y: bar.screen.axVisible.minY + bar.top + LayoutGridSearch.barHeight / 2)
        shown.show(search, on: bar.screen, top: bar.screen.axVisible.minY - screens.flip(bar.screen.cocoaFrame).minY + bar.top)
        follow()
        // shortcut: with no window in any zone there is no card to go by; the bar comes in by itself and leaves once Mission Control has closed.
        if leads.isEmpty { shown.arrive() }
    }

    private func stopFollowing() {
        frames?.invalidate()
        frames = nil
        leads = [:]
        followed = nil
    }

    private func follow() {
        for front in layout.fronts where leads[front.window] == nil {
            // shortcut: until a card has been seen at rest, its height is taken as its zone's less the 122 points of the icon and name.
            let guess = min(front.home.height, front.zone.height - 122, front.home.height * front.zone.width / max(front.home.width, 1))
            let card = learnt[front.window].flatMap { $0.home == front.home.height ? $0.card : nil } ?? guess
            if front.home.height - card > 20 { leads[front.window] = CardProgress(home: front.home.height, card: card) }
        }
        guard frames == nil, !leads.isEmpty else { return }
        frames = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            // A carried card changes its size under the pointer.
            if NSEvent.pressedMouseButtons == 0 { self?.tick(at: ProcessInfo.processInfo.systemUptime) }
        }
        frames.map { RunLoop.main.add($0, forMode: .common) }
    }

    /// One look at the cards.
    func tick(at time: TimeInterval) {
        let touching = touching()
        let sizes = cards.sizes(of: Array(leads.keys))
        let progress = leads.keys.compactMap { window -> CGFloat? in
            guard let height = sizes[window]?.height, var lead = leads[window] else { return nil }
            let progress = lead.progress(height: height, at: time, touching: touching)
            leads[window] = lead
            learnt[window] = (lead.home, lead.card)
            return progress
        }.max()
        // The bar is drawn again only when it moves.
        if let progress, progress != followed {
            followed = progress
            shown.follow(progress)
        }
    }

    /// The cards changed: the counts and what is dimmed follow.
    func refresh() {
        let zones = layout.zoneIDs
        entries = zones.flatMap { source()?.allCards(of: $0) ?? [] }.compactMap { card in card.windowID.map { ($0, card.name, appName(card.bundleID)) } }
        search.zones = zones.count
        search.windows = entries.count
        if !blank { dim(matches) }
        if frames != nil { follow() }
    }

    /// It closed.
    func end() {
        reading?.invalidate()
        stopFollowing()
        reset()
        shown.hide()
    }

    /// False: the key is not the search's.
    func take(_ event: NSEvent) -> Bool {
        guard layout.isOpen else { return false }
        let editing = shown.isEditing, searching = editing || !search.query.isEmpty
        if !event.modifierFlags.isDisjoint(with: [.command, .control]) {
            guard editing else { return false }   // the shortcuts stay what they are
            shown.edit(event)
            return true
        }
        switch event.keyCode {
        case 53:
            guard searching else { return false }
            exit()
        case 36, 76:
            guard searching else { return false }
            if shown.isComposing { shown.edit(event) } else { choose() }
        case 123, 124, 125, 126:
            guard searching else { return false }   // with no search they go from card to card (`ZoneCardKeys`)
            if editing { shown.edit(event) } else { search.focusToken += 1 }
        case 48:
            guard searching else { return false }
            step(event.modifierFlags.contains(.shift) ? -1 : 1)
        case 51:
            guard searching else { return false }
            if editing { shown.edit(event) } else { search.query.removeLast(); searchChanged() }
        default:
            // The function keys' characters are private ones.
            guard let text = event.characters, !text.isEmpty,
                  text.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value != 0x7F && !(0xE000...0xF8FF).contains($0.value) }) else { return false }
            if editing { shown.edit(event) } else { search.query += text; searchChanged(); search.focusToken += 1 }
        }
        return true
    }

    private var blank: Bool { search.query.trimmingCharacters(in: .whitespaces).isEmpty }

    private var matches: [CGWindowID] {
        WindowSearch.matches(search.query, in: entries.map(\.name), others: entries.map(\.app)).map { entries[$0].window }
    }

    private func dim(_ found: [CGWindowID]) {
        let found = Set(found), others = entries.map(\.window).filter { !found.contains($0) }
        // The system's icon and name under cards goes with them, unless one of its cards matches.
        let frames = cards.frames(of: entries.map(\.window))
        let labels = cards.labels().filter { label in
            let owners = frames.filter { $0.value.intersects(label.value) }.keys
            return !owners.isEmpty && !owners.contains(where: found.contains)
        }
        dimmer.dim(others + labels.keys.sorted())
    }

    private func reset() {
        search.query = ""
        applied = ""
        mark = nil
        barPoint = nil
        generation += 1
        dimmer.dim([])
    }

    /// The text goes, the field lets the keys go, and the displays show what they showed before.
    private func exit() {
        search.query = ""
        shown.blur()
        search.blurToken += 1
        searchChanged()
    }

    private func searchChanged() {
        guard search.query != applied else { return }   // the field tells of what was set by hand too
        applied = search.query
        generation += 1
        guard !blank else {
            dimmer.dim([])
            // A hover over the bar, where no card is, takes the mark away.
            if mark != nil, let barPoint { cards.hover(at: barPoint) }
            mark = nil
            layout.turnBack()
            return
        }
        let found = matches
        dim(found)
        index = 0
        if let first = found.first { frame(first) }
    }

    private func step(_ by: Int) {
        let found = matches
        guard !found.isEmpty else { return }
        index = (index + by + found.count) % found.count
        frame(found[index])
    }

    private func frame(_ window: CGWindowID) {
        mark = (window, screens.pointerAX)
        generation += 1
        let mine = generation
        let point = { [weak self] in
            guard let self, mine == generation, layout.isOpen else { return }
            dim(matches)   // a turn moved the cards
            guard let rect = cards.frames(of: [window])[window] else { return }
            cards.hover(at: CGPoint(x: rect.midX, y: rect.midY))
        }
        if layout.bring(window) { settle(point) } else { point() }
    }

    private func choose() {
        let frames = cards.frames(of: entries.map(\.window)), pointer = screens.pointerAX
        let under = frames.first { $0.value.contains(pointer) }?.key
        let chosen = mark.flatMap { $0.pointer == pointer ? $0.window : under ?? $0.window } ?? under
        guard let chosen, let rect = frames[chosen] else { return }
        cards.click(at: CGPoint(x: rect.midX, y: rect.midY))
    }
}
