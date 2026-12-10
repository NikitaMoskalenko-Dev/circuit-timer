import Foundation
import UIKit
import Darwin

func monotonicNow() -> Double {
    var info = mach_timebase_info_data_t()
    mach_timebase_info(&info)
    return Double(mach_continuous_time()) * Double(info.numer) / Double(info.denom) / 1_000_000_000
}

@MainActor final class Diagnostics {
    let url: URL
    private(set) var recent: [String] = []
    var writeError: String?
    init() {
        let folder = URL.documentsDirectory.appendingPathComponent("Runs", isDirectory: true)
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        catch { writeError = error.localizedDescription }
        url = folder.appendingPathComponent("run-\(UUID().uuidString).jsonl")
    }
    func record(_ event: String, _ detail: String = "", session: Session? = nil, delay: Double? = nil) {
        let environment = UIApplication.shared.applicationState == .active ? "foreground" : "background"
        var entry: [String: Any] = ["date": Date().ISO8601Format(), "uptime": monotonicNow(), "event": event,
                                    "detail": detail, "environment": environment,
                                    "protectedDataAvailable": UIApplication.shared.isProtectedDataAvailable,
                                    "lowPower": ProcessInfo.processInfo.isLowPowerModeEnabled]
        if let s = session { entry["session"] = s.id.uuidString; entry["revision"] = s.revision; entry["index"] = s.index; entry["remaining"] = s.remaining }
        if let delay { entry["delaySeconds"] = delay }
        do {
            var data = try JSONSerialization.data(withJSONObject: entry, options: [.sortedKeys]); data.append(10)
            if !FileManager.default.fileExists(atPath: url.path) {
                try data.write(to: url, options: .completeFileProtectionUntilFirstUserAuthentication)
            } else {
                let file = try FileHandle(forWritingTo: url)
                defer { try? file.close() }
                try file.seekToEnd(); try file.write(contentsOf: data)
            }
        } catch { writeError = error.localizedDescription }
        recent.append("\(Date().formatted(date: .omitted, time: .standard)) · \(event) · \(detail)")
        if recent.count > 40 { recent.removeFirst() }
    }
}
