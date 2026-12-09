import AppKit

/// The keys typed while the layout's Mission Control is open. `takes` says whether one is the search's: only then does it not go on.
protocol SearchKeyListening: AnyObject {
    func start(takes: @escaping (NSEvent) -> Bool)
}
