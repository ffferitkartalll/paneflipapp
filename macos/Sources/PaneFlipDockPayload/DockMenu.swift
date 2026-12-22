import AppKit
import Darwin
import Foundation

/// The Swift runtime's allocator, looked up at run time: a Swift dylib may not name it directly (the toolchain warns that it is reserved).
private let allocObject: (@convention(c) (UnsafeRawPointer, Int, Int) -> AnyObject)? = {
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "swift_allocObject") else { return nil }
    return unsafeBitCast(symbol, to: (@convention(c) (UnsafeRawPointer, Int, Int) -> AnyObject).self)
}()

private func allocate(_ metadata: UnsafeRawPointer, _ size: Int) -> AnyObject? {
    allocObject?(metadata, size, 7)
}

/// The objects of the menus made so far, kept for the Dock's life: a menu is rebuilt only when the app's list changes, and nothing the Dock may still
/// release is ever let go (a rebuild leaks the menu before it, once, which is what a submenu's copied action closure and template fields need).
private var kept: [AnyObject] = []
// shortcut: a rebuild keeps the old menu's objects for the Dock's life (one menu per change of the app's list); upgrade if that ever grows.
private var keptCodes: Set<Int> = []
private var cachedGroup: AnyObject?
private var cachedText = ""

/// Whether an identifier the menu helper sends back is one of our items (the Dock sends the chosen item's identifier, or its command).
@_cdecl("PaneFlipDockMenuHandles")
public func PaneFlipDockMenuHandles(_ identifier: UInt32) -> UInt32 {
    keptCodes.contains(Int(Int32(bitPattern: identifier))) ? 1 : 0
}

// MARK: Zone items of an app's tile menu

/// The zone items of an app's tile menu, by the code they carry: the action line the app reads ("add bundle zone", "remove bundle zone", "send bundle from to").
/// One code per action, kept for the Dock's life (a menu the Dock still holds may send an old one).
private var zoneActions: [Int: String] = [:]
private var zoneCodes: [String: Int] = [:]
private var nextZoneCode = -10000

private func zoneCode(for action: String) -> Int {
    if let code = zoneCodes[action] { return code }
    let code = nextZoneCode
    nextZoneCode -= 1
    zoneCodes[action] = code
    zoneActions[code] = action
    return code
}

/// Writes the action of a chosen zone item for the app: 1 when it is written (the caller posts the notification), 2 when it is ours but could not be
/// written (nothing is posted), 0 when the identifier is not one of them.
@_cdecl("PaneFlipZoneMenuAction")
public func PaneFlipZoneMenuAction(_ identifier: UInt32) -> UInt32 {
    guard let action = zoneActions[Int(Int32(bitPattern: identifier))] else { return 0 }
    let path = NSHomeDirectory() + "/Library/Application Support/PaneFlip/Dock/zone-action"
    return (try? action.write(toFile: path, atomically: true, encoding: .utf8)) != nil ? 1 : 2
}

/// A MenuGroup's items are a Swift Array of a tagged enum: an item case holds the MenuItem, a group case a MenuGroup, the tag in the top bit of the word.
/// They are never read as object references (that would retain a tagged group word); the array is opened as its own type, and only the item case is touched:
/// its payload word is swapped for another MenuItem, with the retain and release the enum would do.
private protocol ZoneItemList {
    func hasZoneItems() -> Bool
    func zoneInsertionIndex() -> Int
    mutating func insertZoneItems(_ objects: [AnyObject], separator: AnyObject?, at index: Int)
}

extension Array: ZoneItemList {
    func hasZoneItems() -> Bool {
        contains { element in
            isMenuItem(element) && zoneActions[Int(menuCommand(of: element))] != nil
        }
    }

    /// Before Quit (1003) or Force Quit (1024), as an app's own items are; after the last one when neither is there.
    func zoneInsertionIndex() -> Int {
        for (index, element) in enumerated() where isMenuItem(element) {
            let command = menuCommand(of: element)
            if command == 1003 || command == 1024 { return index }
        }
        return count
    }

    mutating func insertZoneItems(_ objects: [AnyObject], separator: AnyObject?, at index: Int) {
        guard let template = first(where: isMenuItem) else { return }
        func element(for object: AnyObject) -> Element {
            var element = template
            Swift.withUnsafeMutableBytes(of: &element) { raw in
                // The copy holds the template's item: let it go, then hold the new one as the enum holds it.
                let old = raw.load(as: UInt.self)
                Unmanaged<AnyObject>.fromOpaque(UnsafeMutableRawPointer(bitPattern: old)!).release()
                raw.storeBytes(of: UInt(bitPattern: Unmanaged.passRetained(object).toOpaque()), as: UInt.self)
            }
            return element
        }
        var made = objects.map(element(for:))
        if let separator, index == 0 || !isSeparator(self[index - 1]) { made.insert(element(for: separator), at: 0) }
        insert(contentsOf: made, at: index)
    }
}

/// Whether an element is the item case (not a group), as the runtime's own Mirror says.
private func isMenuItem<E>(_ element: E) -> Bool {
    Mirror(reflecting: element).children.first?.label == "item"
}

/// An item's command, from its payload word (Int32 at +44 of the MenuItem).
private func menuCommand<E>(of element: E) -> Int32 {
    var value = element
    let word = Swift.withUnsafeBytes(of: &value) { $0.load(as: UInt.self) }
    return command(ofWord: word)
}

private func command(ofWord word: UInt) -> Int32 {
    guard word != 0, word & (1 << 63) == 0 else { return 0 }
    // The top bits of a stored reference are its signature: the address is the low 47.
    guard let pointer = UnsafeRawPointer(bitPattern: word & 0x7FFFFFFFFFFF) else { return 0 }
    return pointer.advanced(by: 44).load(as: Int32.self)
}

private func isSeparator<E>(_ element: E) -> Bool {
    isMenuItem(element) && menuCommand(of: element) == 2000
}

/// The items of a MenuGroup as the Dock stores them: a Swift Array at +16, its storage's count at +16 and its elements from +32, one word each.
private func menuStorage(of group: AnyObject) -> (storage: UnsafeMutableRawPointer, count: Int)? {
    let buffer = Unmanaged.passUnretained(group).toOpaque().advanced(by: 16).load(as: UInt.self)
    guard buffer != 0, let storage = UnsafeMutableRawPointer(bitPattern: buffer) else { return nil }
    return (storage, Int(storage.advanced(by: 16).load(as: UInt.self)))
}

private func menuWord(_ storage: UnsafeMutableRawPointer, _ index: Int) -> UInt {
    storage.advanced(by: 32 + index * 8).load(as: UInt.self)
}

/// The MenuItem of a menu with `command`, or the one a submenu can be hung on: a plain item (Open, 1000) when there is one, else the first item that is not
/// a separator. Group words are skipped: only the item case is ever turned into an object.
private func menuObject(in group: AnyObject, command wanted: Int32? = nil, template: Bool = false) -> AnyObject? {
    guard let (storage, count) = menuStorage(of: group) else { return nil }
    var fallback: UInt = 0, open: UInt = 0
    for index in 0..<count {
        let word = menuWord(storage, index)
        guard word != 0, word & (1 << 63) == 0 else { continue }
        let command = command(ofWord: word)
        if let wanted {
            if command == wanted { return Unmanaged<AnyObject>.fromOpaque(UnsafeMutableRawPointer(bitPattern: word)!).takeUnretainedValue() }
            continue
        }
        guard template, command != 2000 else { continue }
        // A submenu can only be hung on an item that has none (the field is copied, not cleared).
        let submenu = UnsafeRawPointer(bitPattern: word & 0x7FFFFFFFFFFF)!.advanced(by: 72).load(as: UInt.self)
        guard submenu == 0 else { continue }
        if command == 1000 { open = word }
        if fallback == 0 { fallback = word }
    }
    let word = open != 0 ? open : fallback
    return word != 0 ? Unmanaged<AnyObject>.fromOpaque(UnsafeMutableRawPointer(bitPattern: word)!).takeUnretainedValue() : nil
}

/// What the insertion below needs while the array is open (menus are built one at a time, on the Dock's main thread).
private var zoneField: UnsafeMutableRawPointer?
private var zoneObjects: [AnyObject] = []
private var zoneSeparator: AnyObject?
private var zoneInserted = false

private func insertZoneMenu<A: ZoneItemList>(_ list: A) {
    guard let field = zoneField else { return }
    var result = list
    guard !result.hasZoneItems() else { return }
    result.insertZoneItems(zoneObjects, separator: zoneSeparator, at: result.zoneInsertionIndex())
    field.assumingMemoryBound(to: A.self).pointee = result
    zoneInserted = true
}

/// Adds the zone items to an app tile's own menu, read from `groups`: Remove From Zone and Send To Another Zone (a submenu of the display's zones, the app's own left out)
/// for an app in a zone, Add To Zone (all of them) otherwise. `zones` is "place<TAB>label" per zone of the tile's display, `zone` the app's place there (0: no zone).
/// The words are the app's, from the Dock folder. Returns 0 (the menu left as it is) on any doubt.
@_cdecl("PaneFlipAddZoneMenuItems")
public func PaneFlipAddZoneMenuItems(_ groupPointer: UnsafeMutableRawPointer, _ bundlePointer: UnsafePointer<CChar>, _ zone: Int, _ zonesPointer: UnsafePointer<CChar>) -> UInt32 {
    let bundle = String(cString: bundlePointer)
    let folder = NSHomeDirectory() + "/Library/Application Support/PaneFlip/Dock/"
    func word(_ name: String) -> String? {
        guard let text = try? String(contentsOfFile: folder + name, encoding: .utf8) else { return nil }
        let trimmed = text.trimmingCharacters(in: .newlines)
        return trimmed.isEmpty ? nil : trimmed
    }
    guard let removeTitle = word("label-remove"), let sendTitle = word("label-send"), let addTitle = word("label-add") else { return 0 }
    let zones = String(cString: zonesPointer).split(separator: "\n").compactMap { line -> (place: Int, label: String)? in
        let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
        guard parts.count == 2, let place = Int(parts[0]) else { return nil }
        return (place, parts[1])
    }
    guard !zones.isEmpty else { return 0 }
    let group = Unmanaged<AnyObject>.fromOpaque(groupPointer).takeUnretainedValue()
    guard let groupClass = NSClassFromString("DockCore.MenuGroup"), object_getClass(group) == groupClass else { return 0 }
    guard let itemClass = NSClassFromString("DockCore.MenuItem") else { return 0 }
    guard offset(groupClass, "items") == 16,
          offset(itemClass, "identifier") == 16, offset(itemClass, "title") == 24, offset(itemClass, "command") == 44,
          offset(itemClass, "subMenu") == 72, offset(itemClass, "mark") == 85 else { return 0 }
    guard let template = menuObject(in: group, template: true) else { return 0 }
    let separator = menuObject(in: group, command: 2000)
    func item(_ title: String, code: Int, children: [DockMenuEntry] = []) -> DockMenuEntry {
        DockMenuEntry(title: title, code: code, marked: false, isSeparator: false, children: children)
    }
    var entries: [DockMenuEntry] = []
    if zone != 0 {
        entries.append(item(removeTitle, code: zoneCode(for: "remove \(bundle) \(zone)")))
        let others = zones.filter { $0.place != zone }.map { item($0.label, code: zoneCode(for: "send \(bundle) \(zone) \($0.place)")) }
        if !others.isEmpty { entries.append(item(sendTitle, code: 0, children: others)) }
    } else {
        entries.append(item(addTitle, code: 0, children: zones.map { item($0.label, code: zoneCode(for: "add \(bundle) \($0.place)")) }))
    }
    guard !entries.isEmpty else { return 0 }
    var codes: Set<Int> = []
    let made = entries.compactMap { make($0, template: template, separator: separator, itemClass: itemClass, group: group, codes: &codes) }
    guard made.count == entries.count, made.allSatisfy(plausibleTitle) else { return 0 }
    var separatorItem: AnyObject?
    if let separator {
        var ignored: Set<Int> = []
        let line = DockMenuEntry(title: "", code: 0, marked: false, isSeparator: true, children: [])
        separatorItem = make(line, template: template, separator: separator, itemClass: itemClass, group: group, codes: &ignored)
    }
    zoneField = groupPointer.advanced(by: 16)
    zoneObjects = made
    zoneSeparator = separatorItem
    zoneInserted = false
    if let list = Mirror(reflecting: group).children.first?.value as? any ZoneItemList { _openExistential(list, do: insertZoneMenu) }
    zoneField = nil
    zoneObjects = []
    zoneSeparator = nil
    guard zoneInserted else { return 0 }
    // Copied fields are aliased, not retained: the template, its separator and the group the submenus copy their action closure from must outlive the menu.
    // shortcut: each right-click's menu stays for the Dock's life, as the PaneFlip button's does; upgrade if a long session's memory matters.
    kept.append(template)
    if let separator { kept.append(separator) }
    kept.append(group)
    return 1
}

// MARK: The PaneFlip button's menu

/// Fills the Dock's own menu of the PaneFlip button with the app's items, read from the `menu` file: the Dock draws and runs it, as any tile's menu.
/// Returns nil (the Dock's menu left as it is) when anything is not as this Dock build has it.

/// A field's offset in a class, as the Dock has it: the layout is checked, never assumed.
private func offset(_ cls: AnyClass, _ name: String) -> Int? {
    class_getInstanceVariable(cls, name).map { ivar_getOffset($0) }
}

@_cdecl("PaneFlipFillDockMenu")
public func PaneFlipFillDockMenu(_ groupPointer: UnsafeMutableRawPointer, _ templatePointer: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer? {
    let group = Unmanaged<AnyObject>.fromOpaque(groupPointer).takeUnretainedValue()
    let templateGroup = Unmanaged<AnyObject>.fromOpaque(templatePointer).takeUnretainedValue()
    guard let groupClass = NSClassFromString("DockCore.MenuGroup") else { return nil }
    guard object_getClass(group) == groupClass else { return nil }
    guard let itemClass = NSClassFromString("DockCore.MenuItem") else { return nil }
    guard offset(groupClass, "items") == 16,
          offset(itemClass, "identifier") == 16, offset(itemClass, "title") == 24, offset(itemClass, "command") == 44,
          offset(itemClass, "subMenu") == 72, offset(itemClass, "mark") == 85 else { return nil }
    let path = NSHomeDirectory() + "/Library/Application Support/PaneFlip/Dock/menu"
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
    if text == cachedText, let cachedGroup {
        return Unmanaged.passUnretained(cachedGroup).toOpaque()
    }
    let entries = DockMenuEntry.items(text)
    guard !entries.isEmpty else { return nil }
    guard let template = firstItem(of: group) ?? firstItem(of: templateGroup) else { return nil }
    let separator = separatorItem(in: templateGroup)
    kept.append(template)
    // Copied fields are aliased, not retained: the template they come from must outlive the menu.
    if let separator { kept.append(separator) }
    var codes: Set<Int> = []
    let items = entries.compactMap { make($0, template: template, separator: separator, itemClass: itemClass, group: group, codes: &codes) }
    guard !items.isEmpty else { return nil }
    guard items.allSatisfy(plausibleTitle) else { return nil }
    Unmanaged.passUnretained(group).toOpaque().advanced(by: 16).assumingMemoryBound(to: [AnyObject].self).pointee = items
    kept.append(contentsOf: items)
    kept.append(group)
    keptCodes = codes
    cachedText = text
    cachedGroup = group
    return groupPointer
}

/// The first item of a MenuGroup's items (a Swift Array at +16).
private func firstItem(of group: AnyObject) -> AnyObject? {
    Unmanaged.passUnretained(group).toOpaque().advanced(by: 16).assumingMemoryBound(to: [AnyObject].self).pointee.first
}

/// The Dock's own separator item (its command is 2000, as DockMenus.plist writes it), copied for each line.
private func separatorItem(in group: AnyObject) -> AnyObject? {
    let items = Unmanaged.passUnretained(group).toOpaque().advanced(by: 16).assumingMemoryBound(to: [AnyObject].self).pointee
    return items.first { Unmanaged.passUnretained($0).toOpaque().advanced(by: 44).load(as: Int32.self) == 2000 }
}

/// A copy of a template item: its fields, with an empty title to set and no submenu.
private func clone(_ template: AnyObject, of itemClass: AnyObject, size: Int) -> AnyObject? {
    guard let object = allocate(Unmanaged.passUnretained(itemClass as AnyObject).toOpaque(), size) else { return nil }
    let from = Unmanaged.passUnretained(template).toOpaque(), to = Unmanaged.passUnretained(object).toOpaque()
    memcpy(to.advanced(by: 16), from.advanced(by: 16), size - 16)
    // The title (a Swift String of 16 bytes) is the only 16-byte field: it starts empty, then takes the real one.
    memset(to.advanced(by: 24), 0, 16)
    return object
}

/// Whether an item's title is a String that can be encoded: a small string is inline bytes (the top byte of the second word 0xE0-0xEF),
/// a large one must at least hold a non-null object.
private func plausibleTitle(_ item: AnyObject) -> Bool {
    let title = Unmanaged.passUnretained(item).toOpaque().advanced(by: 24)
    let object = title.load(fromByteOffset: 0, as: UInt64.self), flags = title.load(fromByteOffset: 8, as: UInt64.self)
    return flags >> 56 >= 0xE0 || object != 0
}

/// One item of the file, as a Dock MenuItem: its title, its identifier and command (both the code), its tick, and its submenu.
/// The mark is 1 for the ticked scene and 4 for none (the helper draws 1 as the checkmark and takes 4 as no mark at all; 0 is a dash).
private func make(_ entry: DockMenuEntry, template: AnyObject, separator: AnyObject?, itemClass: AnyObject, group: AnyObject, codes: inout Set<Int>) -> AnyObject? {
    if entry.isSeparator {
        guard let separator else { return nil }
        guard let object = clone(separator, of: itemClass, size: 105) else { return nil }
        // clone emptied the title; a separator has a real empty String, not the empty memory.
        Unmanaged.passUnretained(object).toOpaque().advanced(by: 24).assumingMemoryBound(to: String.self).pointee = ""
        return object
    }
    guard let object = clone(template, of: itemClass, size: 105) else { return nil }
    let fields = Unmanaged.passUnretained(object).toOpaque()
    fields.advanced(by: 24).assumingMemoryBound(to: String.self).pointee = entry.title
    fields.advanced(by: 16).assumingMemoryBound(to: Int32.self).pointee = Int32(truncatingIfNeeded: entry.code)
    fields.advanced(by: 44).assumingMemoryBound(to: Int32.self).pointee = Int32(truncatingIfNeeded: entry.code)
    fields.advanced(by: 85).assumingMemoryBound(to: UInt8.self).pointee = entry.marked ? 1 : 4
    if !entry.children.isEmpty {
        var childCodes: Set<Int> = []
        let children = entry.children.compactMap { make($0, template: template, separator: separator, itemClass: itemClass, group: group, codes: &childCodes) }
        if let submenu = submenuGroup(with: children, like: group), fields.advanced(by: 72).load(as: UInt.self) == 0 {
            fields.advanced(by: 72).assumingMemoryBound(to: AnyObject?.self).pointee = submenu
            kept.append(submenu)
        }
        codes.formUnion(childCodes)
    }
    codes.insert(entry.code)
    return object
}

/// A MenuGroup of our items: no dynamic submenu, and the tile group's action closure, so a chosen item is handled as the Dock handles it.
private func submenuGroup(with items: [AnyObject], like group: AnyObject) -> AnyObject? {
    guard let groupClass = NSClassFromString("DockCore.MenuGroup") else { return nil }
    guard let object = allocate(Unmanaged.passUnretained(groupClass as AnyObject).toOpaque(), 56) else { return nil }
    let fields = Unmanaged.passUnretained(object).toOpaque()
    memset(fields.advanced(by: 16), 0, 40)
    memcpy(fields.advanced(by: 24), Unmanaged.passUnretained(group).toOpaque().advanced(by: 24), 16)
    fields.advanced(by: 16).assumingMemoryBound(to: [AnyObject].self).pointee = items
    return object
}
