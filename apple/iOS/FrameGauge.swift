#if DEBUG && targetEnvironment(simulator)
import UIKit

/// Opt-in XCUITest instrument. Only intervals, frame counts and the time of
/// reveal are collected. No note text, identity, or network metadata.
@MainActor
final class FrameGauge: NSObject {
    static let shared = FrameGauge()
    enum Event: String { case ready, edit, feedback, reveal, history }
    private var link: CADisplayLink?
    private var destination: URL?
    private var start: [Event: CFTimeInterval] = [:]
    private var waiting: [Event: CFTimeInterval] = [:]
    private var measurements: [String: Double] = [:]
    private var lastFrame: CFTimeInterval?
    private var scrolling = false
    private var intervals = [Double]()

    func boot() {
        guard let pass = ProcessInfo.processInfo.environment["TW_MEASURE_PASS"],
              ["1", "2", "3", "4"].contains(pass), link == nil else { return }
        destination = FileManager.default.temporaryDirectory.appending(path: "twogether-frames-\(pass).json")
        start[.ready] = CACurrentMediaTime()
        let monitor = CADisplayLink(target: self, selector: #selector(tick(_:)))
        monitor.isPaused = true
        monitor.preferredFramesPerSecond = 60
        monitor.add(to: .main, forMode: .common)
        link = monitor
    }

    func begin(_ event: Event) {
        guard link != nil, start[event] == nil else { return }
        start[event] = CACurrentMediaTime()
    }

    func observed(_ event: Event) {
        guard link != nil, waiting[event] == nil, measurements[event.rawValue] == nil,
              event == .reveal || start[event] != nil else { return }
        waiting[event] = CACurrentMediaTime()
        link?.isPaused = false
    }

    func scroll(_ active: Bool) {
        guard link != nil else { return }
        if !active { lastFrame = nil }
        scrolling = active
        link?.isPaused = !active && waiting.isEmpty
    }

    @objc private func tick(_ sender: CADisplayLink) {
        let t = sender.timestamp
        // First display-link timestamp after SwiftUI observed the change.
        // A proxy for visible response, not a scan-out or GPU measurement.
        for (event, seen) in waiting where t >= seen {
            if event == .reveal {
                measurements[event.rawValue] = (Date().timeIntervalSince1970 + t - CACurrentMediaTime()) * 1000
            } else if let initial = start[event] {
                measurements[event.rawValue] = (t - initial) * 1000
            }
            waiting.removeValue(forKey: event)
        }
        if scrolling {
            if let lastFrame, t > lastFrame { intervals.append((t - lastFrame) * 1000) }
            lastFrame = t
        } else if waiting.isEmpty {
            sender.isPaused = true
        }
    }

    func finish() {
        guard let destination, !intervals.isEmpty else { return }
        link?.invalidate()
        link = nil
        let sorted = intervals.sorted()
        measurements["frames"] = Double(sorted.count)
        measurements["over25ms"] = Double(sorted.filter { $0 > 25 }.count)
        measurements["medianMs"] = sorted[(sorted.count - 1) / 2]
        measurements["p95Ms"] = sorted[Int(ceil(Double(sorted.count) * 0.95)) - 1]
        let data = try? JSONEncoder().encode(measurements)
        try? data?.write(to: destination, options: .atomic)
    }
}
#endif
