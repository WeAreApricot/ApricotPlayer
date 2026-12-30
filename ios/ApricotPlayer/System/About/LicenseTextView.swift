import SwiftUI

/// A bundled licence. Every paragraph is its own element, so VoiceOver can move through the text.
struct LicenseTextView: View {
    let title: LocalizedStringResource
    let file: String
    @State private var paragraphs: [AttributedString] = []

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(paragraphs.indices, id: \.self) { index in
                    let isName = paragraphs[index].characters.starts(with: "Libraries:")
                    Text(paragraphs[index])
                        .font(isName ? .headline : .body)
                        .accessibilityAddTraits(isName ? .isHeader : [])
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle(Text(title))
        .task { if paragraphs.isEmpty { paragraphs = await Self.read(file) } }
    }

    @concurrent
    private static func read(_ file: String) async -> [AttributedString] {
        let name = file as NSString
        guard let url = Bundle.main.url(forResource: name.deletingPathExtension, withExtension: name.pathExtension.isEmpty ? nil : name.pathExtension),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: /\n\s*\n/).map { paragraph in
            // Lines were broken for a printed page.
            let line = paragraph.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            var result = AttributedString(line)
            // Licences are in English, also on a phone with a Slovenian voice.
            result.languageIdentifier = "en"
            return result
        }.filter { !$0.characters.isEmpty }
    }
}
