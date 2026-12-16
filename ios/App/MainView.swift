import SwiftUI
import YatCore

/// The last texts, and the preferences. On the iPhone Duo, iOS shows both as icons beside the page. On the other iPhones,
/// a bar with them would lie on the page, so there, the app opens with the texts, and one icon above them leads on.
struct MainView: View {
  let models: ModelStore
  let choices: Choices
  let history: History
  /// What has stopped working, in a few words.
  let missing: LocalizedStringKey?
  let fixSetup: () -> Void
  let rerunSetup: () -> Void
  let endSetup: () -> Void
  @State private var page = PageID.history
  @State private var path: [PageID] = []

  var body: some View {
    Group {
      if Device.isDuo {
        TabView(selection: $page) {
          ForEach([PageID.history, .preferences], id: \.self) { page in
            Tab(value: page) {
              NavigationStack(path: page == .preferences ? $path : .constant([])) { start(page) }
            } label: {
              Label(page.name, systemImage: page.icon)
            }
          }
        }
      } else {
        NavigationStack(path: $path) {
          start(.history).toolbar {
            ToolbarItem(placement: .topBarTrailing) {
              NavigationLink(value: PageID.preferences) { Label(PageID.preferences.name, systemImage: PageID.preferences.icon) }
                .tint(.primary)
            }
          }
        }
      }
    }
    .tint(.accent)
    .onOpenURL { _ in  // a key of the keyboard leads here
      endSetup()
      page = .preferences
      path = Device.isDuo ? [] : [.preferences]
    }
    #if DEBUG
      .onAppear {  // -page cleanup, for tests and pictures
        guard let asked = UserDefaults.standard.string(forKey: "page").flatMap(PageID.init), asked != .history else { return }
        page = .preferences
        path = (Device.isDuo ? [] : [.preferences]) + (asked == .preferences ? [] : [asked])
      }
    #endif
  }

  private func start(_ page: PageID) -> some View {
    content(page)
      .safeAreaInset(edge: .top) { if let missing { Banner(text: missing, fix: fixSetup) } }
      .navigationDestination(for: PageID.self) { content($0) }
  }

  private func content(_ page: PageID) -> some View {
    Group {
      switch page {
      case .history: HistoryPage(choices: choices, history: history)
      case .preferences: PreferencesPage(choices: choices, models: models)
      case .appearance: AppearancePage(choices: choices)
      case .models: ModelsPage(store: models)
      case .cleanup: CleanupPage(choices: choices)
      case .general: GeneralPage(choices: choices, history: history, rerunSetup: rerunSetup)
      }
    }
    .navigationTitle(page.name)
    .navigationBarTitleDisplayMode(.inline)
  }
}

enum PageID: String {
  case history, preferences, appearance, models, cleanup, general

  var name: String { rawValue.capitalized }

  var icon: String { self == .history ? "clock.arrow.circlepath" : "slider.horizontal.3" }
}

/// Says that something does not work any more, and leads to where it can be repaired.
private struct Banner: View {
  let text: LocalizedStringKey
  let fix: () -> Void

  var body: some View {
    Button(action: fix) {
      HStack {
        Label(text, systemImage: "exclamationmark.triangle.fill").symbolRenderingMode(.multicolor).foregroundStyle(Color.primary)
        Spacer()
        Text("Fix").foregroundStyle(Color.accent)
      }
      .padding(.horizontal, 20)
      .frame(minHeight: 54)
      .background { CardShape() }
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .padding(.horizontal, 16)
  }
}
