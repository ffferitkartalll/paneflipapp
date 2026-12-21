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
