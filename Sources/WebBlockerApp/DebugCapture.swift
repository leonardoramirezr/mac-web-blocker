#if DEBUG
import AppKit

/// Debug builds only: when `WEBBLOCKER_CAPTURE_DIR` is set, sending SIGUSR1
/// to the app writes a PNG of every visible window into that directory, and
/// SIGUSR2 asks the app to quit (like ⌘Q). It renders the app's own views, so
/// no screen recording permission is needed.
@MainActor
enum DebugCapture {
    private static var signalSources: [DispatchSourceSignal] = []

    static func installIfRequested() {
        guard let directory = ProcessInfo.processInfo.environment["WEBBLOCKER_CAPTURE_DIR"] else { return }
        observe(SIGUSR1) { capture(to: directory) }
        observe(SIGUSR2) { NSApp.terminate(nil) }
    }

    private static func observe(_ signalNumber: Int32, _ handler: @escaping @MainActor () -> Void) {
        signal(signalNumber, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .main)
        source.setEventHandler {
            MainActor.assumeIsolated { handler() }
        }
        source.resume()
        signalSources.append(source)
    }

    private static func capture(to directory: String) {
        let stamp = Int(Date().timeIntervalSince1970 * 1000)
        for (index, window) in NSApp.windows.enumerated() where window.isVisible {
            guard let view = window.contentView,
                  let representation = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: representation)
            let name = "\(stamp)-\(index)-\(String(describing: type(of: window))).png"
            let url = URL(fileURLWithPath: directory).appendingPathComponent(name)
            try? representation.representation(using: .png, properties: [:])?.write(to: url)
        }
    }
}
#endif
