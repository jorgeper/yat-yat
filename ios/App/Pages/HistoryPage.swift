import SwiftUI
import UniformTypeIdentifiers
import YatCore

/// The last texts, by day. The keyboard writes them, and this page looks for new ones as long as it is open.
struct HistoryPage: View {
  let choices: Choices
  let history: History
  @State private var entries: [History.Entry] = []
  @State private var copied: UUID?
  @State private var asksToClear = false

  var body: some View {
    let days = Dictionary(grouping: entries) { Calendar.current.startOfDay(for: $0.date) }.sorted { $0.key > $1.key }
    Page {
      ForEach(days, id: \.key) { day, entries in
        Section {
          ForEach(entries) { entry in
            Button { copy(entry) } label: { HistoryRow(entry: entry, isCopied: entry.id == copied) }
          }
        } header: {
          Text(day.name)
        } footer: {
          if day == days.last?.key { Text("Tap to copy.") }
        }
      }
      if !entries.isEmpty {
        Section {
          Button("Clear history", systemImage: "trash") { asksToClear = true }
            .deletes()
            .confirmationDialog("Clear history?", isPresented: $asksToClear, titleVisibility: .visible) {
              Button("Clear", role: .destructive) {
                history.clear()
                read()
              }
            }
        }
      }
    }
    .overlay {
      if entries.isEmpty {
        Text(choices.keepsHistory ? "What you dictate shows up here." : "History is off.\nYou can turn it on in the preferences.")
          .foregroundStyle(Color.muted)
          .multilineTextAlignment(.center)
          .padding(.horizontal, 40)
      }
    }
    .task {
      while !Task.isCancelled {
        read()
        try? await Task.sleep(for: .seconds(1))
      }
    }
    .sensoryFeedback(.success, trigger: copied) { $1 != nil }
    .task(id: copied) {
      try? await Task.sleep(for: .seconds(1.2))
      if !Task.isCancelled { copied = nil }
    }
  }

  private func read() {
    let new = history.entries()
    if new != entries { entries = new }
  }

  private func copy(_ entry: History.Entry) {
    // Without this, iOS would offer it to the Mac, too.
    UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: entry.text]], options: [.localOnly: true])
    copied = entry.id
  }
}

private struct HistoryRow: View {
  let entry: History.Entry
  let isCopied: Bool
  @Environment(\.dynamicTypeSize) private var size

  var body: some View {
    // Beside very large words, the time would need two lines.
    let layout =
      size.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
    layout {
      Text(entry.text).lineLimit(2).foregroundStyle(Color.primary).frame(maxWidth: .infinity, alignment: .leading)
      Group { if isCopied { Text("Copied") } else { Text(entry.date, style: .time) } }
        .font(.footnote)
        .foregroundStyle(Color.muted)
    }
  }
}

extension Date {
  fileprivate var name: String {
    let calendar = Calendar.current
    return calendar.isDateInToday(self) ? "Today"
      : calendar.isDateInYesterday(self) ? "Yesterday" : formatted(.dateTime.weekday(.wide).month().day())
  }
}
