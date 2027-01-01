import SwiftUI

@main
struct RefuelApp: App {
    @StateObject private var model = AppModel()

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
            .alert("Refuel", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                Button("OK") { model.error = nil }
            } message: { Text(model.error ?? "") }
        }
    }
}
