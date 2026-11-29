/*
 * Event log (imports, server tests, game starts), newest at the bottom.
 *
 * SPDX-License-Identifier: MIT
 */
import SwiftUI

struct LogView: View {
    @Environment(\.palette) var p
    let lines: [LogLine]
    let onClear: () -> Void
    let shareText: () -> String

    var body: some View {
        VStack(spacing: 0) {
            LogoHeader()
            HStack {
                Text("Log").font(.title2).foregroundColor(p.onBackground)
                Spacer()
                ShareLink(item: shareText(), subject: Text("PhantomKingdom log")) {
                    Image(systemName: "square.and.arrow.up")
                        .frame(width: 44, height: 44)
                }
                .disabled(lines.isEmpty)
                .accessibilityLabel("Share log")
                Button(action: onClear) {
                    Image(systemName: "trash")
                        .frame(width: 44, height: 44)
                }
                .disabled(lines.isEmpty)
                .accessibilityLabel("Clear log")
            }
            .padding(.leading, 24)
            .padding(.trailing, 12)
            .padding(.top, 8)
            if lines.isEmpty {
                Spacer()
                Text("Nothing logged yet").foregroundColor(p.onSurfaceVariant)
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            ForEach(lines) { l in
                                HStack(alignment: .top, spacing: 10) {
                                    Text(l.time).foregroundColor(p.outline)
                                    Text(l.text)
                                        .foregroundColor(color(l.level))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .font(.system(size: 12, design: .monospaced))
                                .textSelection(.enabled)
                                .id(l.id)
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 16)
                    }
                    .onAppear {
                        if let id = lines.last?.id { proxy.scrollTo(id, anchor: .bottom) }
                    }
                    .onChange(of: lines.last?.id) { id in
                        if let id = id { withAnimation { proxy.scrollTo(id, anchor: .bottom) } }
                    }
                }
            }
        }
        // a readable width on iPad, centred
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
        .background(p.background.ignoresSafeArea())
    }

    private func color(_ level: Int) -> Color {
        switch level {
        case 0: return p.bad
        case 1: return p.busy
        case 3: return p.onSurfaceVariant
        default: return p.onSurface
        }
    }
}
