import SwiftUI

struct OnboardingView: View {
    @ObservedObject var store: PhoneStore
    enum Step { case welcome, icloud, find }
    @State private var step: Step = .welcome
    @State private var polling: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Spacer(minLength: 0)
            switch step {
            case .welcome: welcome
            case .icloud: icloud
            case .find: find
            }
            Spacer(minLength: 0)
        }
        .padding(24).frame(maxWidth: 520).frame(maxWidth: .infinity)
        .background(Brand.bg)
        .onDisappear { polling?.cancel() }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "shippingbox.fill").font(.system(size: 40)).foregroundStyle(Brand.accent)
            Text("Your projects, in your pocket.").font(.system(size: 34, weight: .bold)).foregroundStyle(Brand.fg)
            Text("Harbor on your Mac does the reading. This app shows you the result: what is waiting on you, and how each project is doing.").foregroundStyle(Brand.mute)
            primary("Get started") { step = .icloud; Task { await store.checkAccount() } }
            Button("Try it with sample data") { store.useSampleData() }.foregroundStyle(Brand.accentText)
        }
    }

    private var icloud: some View {
        VStack(alignment: .leading, spacing: 16) {
            title("Sign in to iCloud", "Your Mac and this phone share data through your private iCloud. Use the same Apple ID on both.")
            switch store.account {
            case .available:
                Label("Signed in to iCloud", systemImage: "checkmark.circle.fill").foregroundStyle(Brand.dirty)
                primary("Continue") { step = .find; startPolling() }
            case .noAccount, .restricted:
                Label(store.account == .noAccount ? "This phone is not signed in to iCloud." : "iCloud is restricted on this phone.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Brand.waiting)
                #if canImport(UIKit)
                if let url = URL(string: UIApplication.openSettingsURLString) { Link("Open Settings", destination: url).foregroundStyle(Brand.accentText) }
                #endif
                primary("Check again") { Task { await store.checkAccount() } }
            case .unknown:
                ProgressView().tint(Brand.accent)
                primary("Check again") { Task { await store.checkAccount() } }
            }
            Button("Use sample data instead") { store.useSampleData() }.foregroundStyle(Brand.mute)
        }
    }

    private var find: some View {
        VStack(alignment: .leading, spacing: 16) {
            title("Looking for your Mac", "Open Harbor on your Mac. In Settings, choose iPhone and turn on Sync through iCloud.")
            HStack(spacing: 10) { ProgressView().tint(Brand.accent); Text(statusText).foregroundStyle(Brand.mute) }
            Card {
                SectionLabel("If it does not show up")
                Text("Check that the Mac is awake, signed in with the same Apple ID, and running the signed Harbor build.").foregroundStyle(Brand.fg)
            }
            Button("Use sample data instead") { store.useSampleData() }.foregroundStyle(Brand.mute)
        }
    }

    private var statusText: String {
        if case .failed = store.syncState { return "Could not reach iCloud. Trying again…" }
        return "Waiting for your Mac…"
    }

    private func startPolling() {
        polling?.cancel()
        polling = Task { @MainActor in
            while !Task.isCancelled && !store.isPaired {
                await store.refresh()
                if store.isPaired { break }
                try? await Task.sleep(nanoseconds: 4_000_000_000)
            }
        }
    }

    private func title(_ t: String, _ s: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t).font(.system(size: 28, weight: .bold)).foregroundStyle(Brand.fg)
            Text(s).foregroundStyle(Brand.mute)
        }
    }
    private func primary(_ t: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) { Text(t).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14).background(Brand.accent, in: RoundedRectangle(cornerRadius: 12)).foregroundStyle(Brand.onAccent) }
    }
}
