/*
 * In-memory event log shown on the Log tab, newest at the bottom.
 *
 * SPDX-License-Identifier: MIT
 */
import Foundation
import os

/** level: 0 error, 1 warning, 2 info, 3 debug */
struct LogLine: Identifiable, Equatable {
    let id: Int
    let time: String
    let level: Int
    let text: String
}

final class AppLog: ObservableObject {
    static let shared = AppLog()
    private static let maxLines = 1000
    private static let logger = Logger(subsystem: "de.ngagesdk.phantomkingdom", category: "PhantomKingdom")

    @Published private(set) var lines: [LogLine] = []
    private var nextId = 0
    private let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    static func e(_ text: String) { shared.add(0, text) }
    static func w(_ text: String) { shared.add(1, text) }
    static func i(_ text: String) { shared.add(2, text) }
    static func d(_ text: String) { shared.add(3, text) }

    private func add(_ level: Int, _ text: String) {
        switch level {
        case 0: AppLog.logger.error("\(text, privacy: .public)")
        case 1: AppLog.logger.warning("\(text, privacy: .public)")
        default: AppLog.logger.info("\(text, privacy: .public)")
        }
        let time = formatter.string(from: Date())
        let append = {
            self.lines.append(LogLine(id: self.nextId, time: time, level: level, text: text))
            self.nextId += 1
            if self.lines.count > AppLog.maxLines {
                self.lines.removeFirst(self.lines.count - AppLog.maxLines)
            }
        }
        if Thread.isMainThread { append() } else { DispatchQueue.main.async(execute: append) }
    }

    func clear() { lines = [] }

    func text() -> String { lines.map { "\($0.time) \($0.text)" }.joined(separator: "\n") }
}
