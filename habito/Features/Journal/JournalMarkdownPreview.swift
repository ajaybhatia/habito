import SwiftUI

struct JournalMarkdownPreview: View {
    let markdown: String

    var body: some View {
        Group {
            let trimmed = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                Text("Nothing to preview yet. Switch to Edit to start writing.")
                    .font(.subheadline)
                    .foregroundStyle(Color(.habitoTextSecondary))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, HabitoSpacing.md)
            } else {
                VStack(alignment: .leading, spacing: HabitoSpacing.sm) {
                    ForEach(Array(Self.parseBlocks(from: markdown).enumerated()), id: \.offset) { _, block in
                        blockView(for: block)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.openURL, OpenURLAction { url in
                    Self.isAllowedWebURL(url) ? .systemAction : .discarded
                })
            }
        }
        .privacySensitive()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("journal.preview.content")
    }

    @ViewBuilder
    private func blockView(for block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            Self.safeInlineText(text)
                .font(headingFont(for: level))
                .foregroundStyle(Color(.habitoTextPrimary))
                .padding(.top, level == 1 ? HabitoSpacing.sm : HabitoSpacing.xs)

        case .paragraph(let text):
            Self.safeInlineText(text)
                .font(.body)
                .foregroundStyle(Color(.habitoTextPrimary))

        case .blockquote(let text):
            HStack(alignment: .top, spacing: HabitoSpacing.sm) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.accentColor.opacity(0.6))
                    .frame(width: 3)
                Self.safeInlineText(text)
                    .font(.body)
                    .italic()
                    .foregroundStyle(Color(.habitoTextSecondary))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, HabitoSpacing.xs)

        case .bulletItem(let text):
            HStack(alignment: .firstTextBaseline, spacing: HabitoSpacing.sm) {
                Text("•")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                Self.safeInlineText(text)
                    .font(.body)
                    .foregroundStyle(Color(.habitoTextPrimary))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

        case .orderedItem(let marker, let text):
            HStack(alignment: .firstTextBaseline, spacing: HabitoSpacing.sm) {
                Text(verbatim: marker)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Color(.habitoTextSecondary))
                    .monospacedDigit()
                Self.safeInlineText(text)
                    .font(.body)
                    .foregroundStyle(Color(.habitoTextPrimary))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

        case .codeBlock(let code):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(verbatim: code)
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(Color(.habitoTextPrimary))
                    .padding(HabitoSpacing.sm)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color(.habitoBackground), in: .rect(cornerRadius: HabitoRadius.sm))

        case .rule:
            Divider()
                .padding(.vertical, HabitoSpacing.xs)
        }
    }

    private func headingFont(for level: Int) -> Font {
        switch level {
        case 1: .title2.weight(.bold)
        case 2: .title3.weight(.semibold)
        case 3: .headline
        default: .subheadline.weight(.semibold)
        }
    }

    static func isAllowedWebURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty
        else {
            return false
        }
        return true
    }

    static func safeInlineText(_ source: String) -> Text {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        guard var attributed = try? AttributedString(markdown: source, options: options) else {
            return Text(verbatim: source)
        }

        // Defense-in-depth: strip any links whose scheme is not http/https.
        for run in attributed.runs where run.link != nil {
            if let url = run.link, !isAllowedWebURL(url) {
                attributed[run.range].link = nil
                attributed[run.range].underlineStyle = nil
                attributed[run.range].foregroundColor = nil
            }
        }

        return Text(attributed)
    }

    private enum MarkdownBlock {
        case heading(level: Int, text: String)
        case paragraph(String)
        case blockquote(String)
        case bulletItem(String)
        case orderedItem(marker: String, text: String)
        case codeBlock(String)
        case rule
    }

    private static func parseBlocks(from markdown: String) -> [MarkdownBlock] {
        let normalized = markdown.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var blocks: [MarkdownBlock] = []
        var paragraphBuffer: [String] = []
        var codeBuffer: [String] = []
        var inCodeBlock = false

        func flushParagraph() {
            guard !paragraphBuffer.isEmpty else { return }
            let joined = paragraphBuffer.joined(separator: "\n")
            blocks.append(.paragraph(joined))
            paragraphBuffer.removeAll()
        }

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") {
                flushParagraph()
                if inCodeBlock {
                    blocks.append(.codeBlock(codeBuffer.joined(separator: "\n")))
                    codeBuffer.removeAll()
                    inCodeBlock = false
                } else {
                    inCodeBlock = true
                }
                continue
            }

            if inCodeBlock {
                codeBuffer.append(rawLine)
                continue
            }

            if trimmed.isEmpty {
                flushParagraph()
                continue
            }

            if isHorizontalRule(trimmed) {
                flushParagraph()
                blocks.append(.rule)
                continue
            }

            if let heading = parseHeading(trimmed) {
                flushParagraph()
                blocks.append(heading)
                continue
            }

            if trimmed.hasPrefix(">") {
                flushParagraph()
                let content = trimmed.dropFirst().trimmingCharacters(in: .whitespaces)
                blocks.append(.blockquote(content))
                continue
            }

            if let bullet = parseBullet(trimmed) {
                flushParagraph()
                blocks.append(bullet)
                continue
            }

            if let ordered = parseOrdered(trimmed) {
                flushParagraph()
                blocks.append(ordered)
                continue
            }

            paragraphBuffer.append(rawLine)
        }

        if inCodeBlock {
            blocks.append(.codeBlock(codeBuffer.joined(separator: "\n")))
        } else {
            flushParagraph()
        }

        return blocks
    }

    private static func isHorizontalRule(_ trimmed: String) -> Bool {
        let stripped = trimmed.replacingOccurrences(of: " ", with: "")
        guard stripped.count >= 3 else { return false }
        return stripped.allSatisfy { $0 == "-" }
            || stripped.allSatisfy { $0 == "*" }
            || stripped.allSatisfy { $0 == "_" }
    }

    private static func parseHeading(_ trimmed: String) -> MarkdownBlock? {
        let level = trimmed.prefix { $0 == "#" }.count
        guard (1...6).contains(level) else { return nil }
        let afterHashes = trimmed.dropFirst(level)
        guard afterHashes.first == " " else { return nil }
        let text = afterHashes.trimmingCharacters(in: .whitespaces)
        return .heading(level: level, text: text)
    }

    private static func parseBullet(_ trimmed: String) -> MarkdownBlock? {
        guard let first = trimmed.first, first == "-" || first == "*" || first == "+" else {
            return nil
        }
        let rest = trimmed.dropFirst()
        guard rest.first == " " else { return nil }
        return .bulletItem(rest.trimmingCharacters(in: .whitespaces))
    }

    private static func parseOrdered(_ trimmed: String) -> MarkdownBlock? {
        let digits = trimmed.prefix { $0.isNumber }
        guard !digits.isEmpty else { return nil }
        let afterDigits = trimmed.dropFirst(digits.count)
        guard afterDigits.hasPrefix(". ") else { return nil }
        let text = afterDigits.dropFirst(2).trimmingCharacters(in: .whitespaces)
        return .orderedItem(marker: "\(digits).", text: text)
    }
}
