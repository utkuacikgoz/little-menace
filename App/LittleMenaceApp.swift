import SwiftUI
import MenaceCore

@main
struct LittleMenaceApp: App {
    @State private var model = GameModel()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Core text (names, lines, moods) is translated from here on. GameModel.init also does this,
        // since the property above is initialised before this body runs.
        L10n.install()
    }

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environment(model)
                .task { await model.start() }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                    model.refreshClock()
                }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            model.scenePhaseChanged(phase)
        }
    }
}

extension ActivityKind: Identifiable {
    public var id: String { rawValue }
}
