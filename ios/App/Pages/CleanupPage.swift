import SwiftUI
import YatCore

/// What the keyboard changes in a text before it writes it.
struct CleanupPage: View {
  @Bindable var choices: Choices

  var body: some View {
    Page {
      Section {
        Toggle("Collapse repeated words", isOn: $choices.collapsesRepeats)
      } footer: {
        Text("“the the store” becomes “the store”.")
      }
      Section {
        NavigationLink { FillersPage(choices: choices) } label: { LabeledContent("Filler words", value: "\(choices.fillers.count)") }
      } footer: {
        Text("Left out of every text.")
      }
      Section {
        NavigationLink { DictionaryPage(choices: choices) } label: { LabeledContent("Dictionary", value: "\(choices.dictionary.count)") }
      } footer: {
        Text("Fixes names and words the model gets wrong.")
      }
    }
  }
}

private struct FillersPage: View {
  @Bindable var choices: Choices
  @State private var isAdding = false
  @State private var new = ""

  var body: some View {
    Page {
      Section {
        if !choices.fillers.isEmpty {
          Flow(gap: 8) {
            ForEach(choices.fillers, id: \.self) { word in
              Button { choices.fillers.removeAll { $0 == word } } label: { Chip(word: word) }.accessibilityLabel("Remove \(word)")
            }
          }
          .buttonStyle(.plain)
          .padding(.vertical, 8)
        }
        Button("Add word", systemImage: "plus") { isAdding = true }
          .alert("Add filler word", isPresented: $isAdding) {
            TextField("Word", text: $new).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Add") {
              choices.fillers.add(filler: new)
              new = ""
            }
            Button("Cancel", role: .cancel) { new = "" }
          }
      } footer: {
        Text("“um” stays in German texts.")
      }
      if choices.fillers != Cleanup.fillers {
        Section { Button("Reset to defaults", systemImage: "arrow.counterclockwise") { choices.fillers = Cleanup.fillers } }
      }
    }
    .navigationTitle("Filler words")
  }
}

/// A word that a tap takes away.
private struct Chip: View {
  let word: String

  var body: some View {
    HStack(spacing: 6) {
      Text(word).font(.callout)
      Image(systemName: "xmark").font(.caption2.bold()).foregroundStyle(Color.heading)
    }
    .padding(.horizontal, 12)
    .frame(minHeight: 34)
    .background(.fill.tertiary, in: .capsule)
    .padding(.vertical, 5)  // a finger needs 44 points
    .contentShape(.rect)
  }
}

private struct DictionaryPage: View {
  @Bindable var choices: Choices
  @State private var isOpen = false
  /// The place of the entry that is open. Nil for a new one.
  @State private var place: Int?
  @State private var entry = Cleanup.Entry(heard: "", written: "")

  var body: some View {
    Page {
      Section {
        ForEach(choices.dictionary.indices, id: \.self) { i in
          let old = choices.dictionary[i]
          Button { open(old, at: i) } label: { LabeledContent(old.heard, value: old.written).foregroundStyle(Color.primary) }
        }
        Button("Add word", systemImage: "plus") { open(Cleanup.Entry(heard: "", written: ""), at: nil) }
      } footer: {
        Text("Replaced in every text. Whole words only, any capitalization.")
      }
    }
    .navigationTitle("Dictionary")
    .alert(place == nil ? "Add word" : "Change word", isPresented: $isOpen) {
      TextField("Heard", text: $entry.heard)
      TextField("Write instead", text: $entry.written)
      Button("Save") { choices.dictionary.set(entry, at: place) }
      if let place { Button("Delete", role: .destructive) { choices.dictionary.remove(at: place) } }
      Button("Cancel", role: .cancel) {}
    }
  }

  private func open(_ entry: Cleanup.Entry, at place: Int?) {
    (self.entry, self.place) = (entry, place)
    isOpen = true
  }
}

/// One thing after the other, in as many lines as it takes.
private struct Flow: Layout {
  let gap: Double

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    arrange(subviews, width: proposal.width ?? .infinity).size
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    for (view, place) in zip(subviews, arrange(subviews, width: bounds.width).places) {
      view.place(at: CGPoint(x: bounds.minX + place.x, y: bounds.minY + place.y), proposal: .unspecified)
    }
  }

  private func arrange(_ views: Subviews, width: Double) -> (size: CGSize, places: [CGPoint]) {
    var size = CGSize.zero, places: [CGPoint] = [], x = 0.0, y = 0.0
    for view in views.map({ $0.sizeThatFits(.unspecified) }) {
      if x > 0, x + view.width > width { (x, y) = (0, size.height) }
      places.append(CGPoint(x: x, y: y))
      size = CGSize(width: max(size.width, x + view.width), height: max(size.height, y + view.height))
      x += view.width + gap
    }
    return (size, places)
  }
}
