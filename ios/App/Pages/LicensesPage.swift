import SwiftUI

/// Whose work is in Yat Yat for the iPhone.
struct LicensesPage: View {
  var body: some View {
    Page {
      ForEach(License.allCases, id: \.self) { license in
        Section {
          NavigationLink { LicenseText(license: license) } label: { LabeledContent(license.work, value: license.name) }
        } footer: {
          Text(license.credit)
        }
      }
    }
    .navigationTitle("Licenses")
  }
}

/// The files of the folder Licenses.
private enum License: String, CaseIterable {
  case yatYat = "Yat Yat", parakeet = "CC BY 4.0", emoji = "ISEmojiView"

  var work: String {
    switch self {
    case .yatYat: "Yat Yat"
    case .parakeet: "Parakeet"
    case .emoji: "ISEmojiView"
    }
  }

  var name: String {
    switch self {
    case .yatYat, .emoji: "MIT"
    case .parakeet: "CC BY 4.0"
    }
  }

  var credit: String {
    switch self {
    case .yatYat: "Look, icons and parts of the code. © 2026 Jorge Pereira."
    case .parakeet: "Speech models by NVIDIA. Ultra trained further by Moondream. Converted for Core ML by FluidInference."
    case .emoji: "Emoji picker. © 2015 isaced."
    }
  }

  /// Without the line breaks for a screen that is 80 letters wide, and without the lines drawn with "=".
  var paragraphs: [String] {
    let text = try? String(contentsOf: Bundle.main.url(forResource: rawValue, withExtension: "txt")!, encoding: .utf8)
    return (text ?? "").components(separatedBy: "\n\n").filter { !$0.hasPrefix("==") }.map { paragraph in
      paragraph.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
    }
  }
}

private struct LicenseText: View {
  let license: License

  var body: some View {
    ScrollView {
      Text(license.paragraphs.joined(separator: "\n\n"))
        .font(.footnote)
        .foregroundStyle(Color.muted)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
    }
    .background { Color.page.ignoresSafeArea() }
    .navigationTitle(license.work)
  }
}
