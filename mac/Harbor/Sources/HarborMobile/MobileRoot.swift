import SwiftUI

/// The whole iPhone app. The Xcode target only hosts this view.
public struct MobileRoot: View {
    @StateObject private var store = PhoneStore()
    @Environment(\.scenePhase) private var phase

    public init() {}

    public var body: some View {
        Group {
            if store.needsUpdate {
                UpdateNeeded()
            } else if !store.isPaired {
                OnboardingView(store: store)
            } else {
                TabView {
                    TodayView(store: store).tabItem { Label("Today", systemImage: "tray.full") }.badge(store.urgentCount)
                    ProjectsView(store: store).tabItem { Label("Apps", systemImage: "square.grid.2x2") }
                    MarketingMobileView(store: store).tabItem { Label("Marketing", systemImage: "megaphone") }
                    #if os(iOS)
                    LandscapeView(store: store).tabItem { Label("Landscape", systemImage: "water.waves") }
                    #endif
                    SettingsView(store: store).tabItem { Label("Settings", systemImage: "gearshape") }
                }.tint(Brand.accent)
            }
        }
        .task { await store.checkAccount(); await store.refresh() }
        .onChange(of: phase) { if phase == .active { Task { await store.refresh() } } }
    }
}

struct UpdateNeeded: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "arrow.down.app").font(.system(size: 44)).foregroundStyle(Brand.accent)
            Text("Update Harbor").font(.title2.weight(.bold)).foregroundStyle(Brand.fg)
            Text("Your Mac is sending newer data than this app understands. Update the iPhone app to continue.").multilineTextAlignment(.center).foregroundStyle(Brand.mute)
        }.padding(32).frame(maxWidth: .infinity, maxHeight: .infinity).background(Brand.bg)
    }
}
