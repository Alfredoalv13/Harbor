import SwiftUI
import HarborMobile

@main
struct HarborMobileApp: App {
    var body: some Scene {
        WindowGroup { MobileRoot() }.defaultSize(width: 1100, height: 820)
    }
}
