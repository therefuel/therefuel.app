import SwiftUI

@main
struct RefuelApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("didOfferHealthSetup") private var didOfferHealthSetup = false
    @State private var showHealthSetup = false
    @State private var pendingHealthSelection: Set<Metric>?

    var body: some Scene {
        WindowGroup {
            Group {
                if model.ready {
                    TabView {
                        NavigationStack { TodayView() }
                            .tabItem { Label("Today", systemImage: "house") }
                        NavigationStack { TrendsView() }
                            .tabItem { Label("Trends", systemImage: "chart.xyaxis.line") }
                        NavigationStack { JournalView() }
                            .tabItem { Label("Journal", systemImage: "book.closed") }
                        NavigationStack { SourcesView() }
                            .tabItem { Label("Sources", systemImage: "square.stack.3d.up") }
                    }
                } else {
                    VStack(spacing: 20) {
                        Image(systemName: "waveform.path.ecg")
                            .font(.system(size: 54, weight: .light))
                            .foregroundStyle(Brand.green)
                        Text("refuel").font(.system(size: 44, weight: .semibold, design: .rounded))
                        Text("Your personal health research lab")
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        if model.busy { ProgressView("Preparing your local database…") }
                        else { Button("Open Refuel") { Task { await model.start() } }.buttonStyle(.borderedProminent) }
                    }
                    .padding(32)
                }
            }
            .environmentObject(model)
            .tint(Brand.green)
            .task { await model.start() }
            .onChange(of: scenePhase, initial: true) { _, phase in
                guard phase == .active else { return }
                Task { await model.automaticHealthSyncIfNeeded() }
            }
            .onChange(of: model.ready, initial: true) { _, ready in
                if ready, scenePhase == .active {
                    Task { await model.automaticHealthSyncIfNeeded() }
                }
                guard ready, !didOfferHealthSetup, HealthKitImporter.available else { return }
                if model.healthEnabled {
                    didOfferHealthSetup = true
                } else {
                    showHealthSetup = true
                }
            }
            .sheet(isPresented: $showHealthSetup, onDismiss: {
                didOfferHealthSetup = true
                guard let selected = pendingHealthSelection else { return }
                pendingHealthSelection = nil
                model.healthMetrics = selected
                Task { await model.connectHealth() }
            }) {
                HealthPermissionView(isOnboarding: true) { selected in
                    pendingHealthSelection = selected
                }
                .environmentObject(model)
            }
            .alert("Refuel", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                Button("OK") { model.error = nil }
            } message: { Text(model.error ?? "") }
        }
    }
}
