import SwiftUI

@main
struct PhilonetApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var articleStore = ArticleStore.shared

    // The currently-open reader's timer engine, if any. Kept at app level
    // so scenePhase changes can reach it regardless of navigation depth.
    @StateObject private var activeTimerHolder = ActiveTimerHolder()

    var body: some Scene {
        WindowGroup {
            ArticleListView()
                .environmentObject(articleStore)
                .environmentObject(activeTimerHolder)
                .onOpenURL { _ in
                    // Handles the case where the share extension hands off
                    // via a URL scheme instead of App Group + notification.
                    articleStore.reload()
                }
        }
        .onChange(of: scenePhase) { _, newPhase in
            switch newPhase {
            case .active:
                activeTimerHolder.engine?.reload(reason: "foreground")
                activeTimerHolder.engine?.startReading()
            case .inactive, .background:
                activeTimerHolder.engine?.pauseReading(reason: "backgrounded")
            @unknown default:
                break
            }
        }
    }
}

/// Small shared holder so the App struct and the reader view can both see
/// which ReadingTimerEngine (if any) is "live" right now, without forcing
/// a single global timer instance for the whole app's lifetime.
final class ActiveTimerHolder: ObservableObject {
    @Published var engine: ReadingTimerEngine?
}
