// A changed file's diff as GitHub's Files changed tab draws it, for the pull request's files (PullFilesScreen.swift).
import SwiftUI

/// The chosen file: `.file-header` with its path and diffstat, the wrap and GitHub buttons, then the patch's lines.
struct DiffBox: View {
    var file: PullFile
    var lines: [DiffLine]
    var wrap: Bool
    var toggleWrap: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            head
            let buttons = file.patch != nil || safeWebURL(file.url)
            if buttons {
                HStack(spacing: 6) {
                    if file.patch != nil {
                        GlyphButton(glyph: Glyph.symbol(wrap ? 0xE8E4 : 0xE8E3), title: wrap ? "Scroll long lines" : "Wrap long lines", kind: .plain, action: toggleWrap)
                    }
                    if safeWebURL(file.url) {
                        GlyphButton(glyph: Glyph.symbol(0xE8A7), title: "Open on GitHub", kind: .plain) { openWebURL(file.url) }
                    }
                }
                .padding(.horizontal, 8).padding(.vertical, 8)
            }
            if file.patch == nil {
                GlyphLabel(glyph: 0xE8A5, text: "No diff available", font: Theme.subheadlineSemibold).padding(.horizontal, 12)
                Text("GitHub returns no patch for binary files and very large changes.").font(Theme.footnote).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 8)
            }
            if !lines.isEmpty {
                if wrap {
                    LazyVStack(alignment: .leading, spacing: 0) { ForEach(lines, id: \.id) { DiffRow(line: $0, wrap: true) } }
                } else {
                    // Long lines scroll sideways: the rows grow to the widest line.
                    ScrollView(.horizontal) {
                        VStack(alignment: .leading, spacing: 0) { ForEach(lines, id: \.id) { DiffRow(line: $0, wrap: false) } }
                    }
                }
                Spacer().frame(height: 6)
            }
        }
        .background(RoundedRectangle(cornerRadius: BriareusRadius.lg).fill(Theme.raise))
        .overlay(RoundedRectangle(cornerRadius: BriareusRadius.lg).strokeBorder(Theme.line, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: BriareusRadius.lg))
    }

    private var head: some View {
        HStack(spacing: 0) {
            Image(systemName: Glyph.symbol(0xE8A5)).font(Theme.caption).foregroundStyle(Theme.muted).frame(width: 16).padding(.trailing, 6)
            VStack(alignment: .leading, spacing: 0) {
                Text(file.filename).font(Theme.monoSmall).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                if let from = file.previousFilename {
                    Text(verbatim: "renamed from \(from)").font(Theme.monoCaption2).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength: 12)
            Text(verbatim: "+\(file.additions ?? 0)").font(Theme.monoSmall).foregroundStyle(Theme.ok)
            Spacer().frame(width: 6)
            Text(verbatim: "\u{2212}\(file.deletions ?? 0)").font(Theme.monoSmall).foregroundStyle(Theme.danger)
        }
        .padding(.horizontal, 12).frame(height: 40)
        .background(UnevenRoundedRectangle(topLeadingRadius: BriareusRadius.lg - 1, topTrailingRadius: BriareusRadius.lg - 1).fill(Theme.accent.opacity(0.06)))
        .overlay(alignment: .bottom) { BoardRule() }
    }
}

/// One line of the patch: its number, its sign and its text on the added or removed tint; a hunk header on the accent's.
private struct DiffRow: View {
    var line: DiffLine
    var wrap: Bool

    private var text: String { line.text.replacingOccurrences(of: "\t", with: "        ") }

    var body: some View {
        if line.kind == .hunk || line.kind == .note {
            Text(text).font(Theme.monoCaption2).foregroundStyle(Theme.muted)
                .lineLimit(wrap ? nil : 1).fixedSize(horizontal: !wrap, vertical: true)
                .padding(.horizontal, 12).padding(.vertical, line.kind == .hunk ? 6 : 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(line.kind == .hunk ? Theme.accent.opacity(0.08) : Color.clear)
        } else {
            let tint: Color = line.kind == .added ? Theme.ok : line.kind == .removed ? Theme.danger : Theme.raise
            let n = line.newLine != 0 ? line.newLine : line.oldLine
            HStack(alignment: .top, spacing: 0) {
                Text(verbatim: n != 0 ? String(n) : "").font(Theme.monoCaption2).foregroundStyle(Theme.tertiary).frame(width: 40, alignment: .trailing)
                Spacer().frame(width: 8)
                Text(line.kind == .added ? "+" : line.kind == .removed ? "\u{2212}" : " ").font(Theme.monoSmall)
                    .foregroundStyle(line.kind == .context ? Theme.muted : tint).frame(width: 14, alignment: .leading)
                Text(text.isEmpty ? " " : text).font(Theme.monoSmall).foregroundStyle(Theme.ink)
                    .lineLimit(wrap ? nil : 1).fixedSize(horizontal: !wrap, vertical: true)
                    .textSelection(.enabled)
                    .padding(.trailing, 12)
                if !wrap { Spacer(minLength: 0) }
            }
            .padding(.vertical, 1.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(line.kind == .context ? Color.clear : tint.opacity(0.13))
        }
    }
}
