import PictorCore
import SwiftUI

@main
struct PictorApp: App {
    var body: some Scene {
        WindowGroup {
            HomeView()
                .onOpenURL { url in
                    if let link = PictorLink(url) { IntentRouter.shared.request = .link(link) }
                }
        }
    }
}
