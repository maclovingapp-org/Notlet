import AppKit
import os

/// Launch and panel timing. Signposts (subsystem com.macloving.Notlet, category Launch) are
/// visible in Instruments; with NOTLET_MEASURE=1 the numbers are also printed for
/// Scripts/verify.sh, measured from the kernel's process start time.
@MainActor
enum LaunchMetrics {
    enum Point: String { case statusItemVisible, modelReady, panelPrewarmed }

    static let log = OSLog(subsystem: "com.macloving.Notlet", category: "Launch")
    static let signposter = OSSignposter(logHandle: log)
    private static var interval: OSSignpostIntervalState?
    private static var measuring: Bool { ProcessInfo.processInfo.environment["NOTLET_MEASURE"] == "1" }

    static func begin() {
        interval = signposter.beginInterval("Launch")
    }

    static func mark(_ point: Point) {
        signposter.emitEvent("Launch", "\(point.rawValue)")
        if point == .statusItemVisible, let interval { signposter.endInterval("Launch", interval) }
        guard measuring else { return }
        report(point.rawValue, milliseconds: sinceProcessStart())
    }

    static func report(_ name: String, milliseconds: Double) {
        let line = String(format: "NOTLET_METRIC %@ %.1f\n", name, milliseconds)
        FileHandle.standardError.write(Data(line.utf8))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("notlet-metrics.txt")
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile(); handle.write(Data(line.utf8)); try? handle.close()
        } else {
            try? line.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    /// Milliseconds since the kernel started this process.
    static func sinceProcessStart() -> Double {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return -1 }
        let start = info.kp_proc.p_un.__p_starttime
        let startSeconds = Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000
        return (Date().timeIntervalSince1970 - startSeconds) * 1000
    }

    /// Opens and closes the panel a few times and reports first / subsequent open latency
    /// (time from `show()` until the panel's content has been displayed).
    static func measurePanelOpens(panel: PanelController) {
        let watchdog = HangWatchdog()
        watchdog.start()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            var results: [Double] = []
            for i in 0..<6 {
                let t0 = CACurrentMediaTime()
                report("t.show\(i)", milliseconds: (t0 - watchdog.origin) * 1000)
                panel.show()
                panel.panel.displayIfNeeded()
                CATransaction.flush()
                let ms = (CACurrentMediaTime() - t0) * 1000
                results.append(ms)
                report(i == 0 ? "panelFirstOpen" : "panelOpen", milliseconds: ms)
                try? await Task.sleep(for: .milliseconds(400))
                report("t.hide\(i)", milliseconds: (CACurrentMediaTime() - watchdog.origin) * 1000)
                panel.hide()
                try? await Task.sleep(for: .milliseconds(400))
            }
            let rss = residentMemoryMB()
            report("residentMB", milliseconds: rss)
            // Let the benchmark (if any) finish, then report main-thread stalls for the whole run.
            try? await Task.sleep(for: .seconds(3))
            let result = watchdog.stop()
            report("mainThreadSamples", milliseconds: Double(result.samples))
            report("mainThreadHangsOver50ms", milliseconds: Double(result.hangs))
            report("mainThreadWorstStall", milliseconds: result.worstMs)
            for stall in result.stalls { report("stallAt\(Int(stall.at))ms", milliseconds: stall.ms) }
            report("done", milliseconds: 0)
        }
    }

    static func residentMemoryMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        guard result == KERN_SUCCESS else { return -1 }
        return Double(info.phys_footprint) / 1_048_576
    }
}

// MARK: - Text engine benchmark (NOTLET_BENCH=1)

extension LaunchMetrics {
    /// Measures the text engine on a 20,000-word note in an offscreen TextKit 2 text view:
    /// load (Markdown → rich text), per-keystroke cost with smart bullets, layout of the visible
    /// viewport, save encoding (RTF + Markdown) and word counting. Nothing is persisted.
    static func runTextBenchmark(style: TextStyle) {
        func ms(_ block: () -> Void) -> Double {
            let t0 = CACurrentMediaTime(); block(); return (CACurrentMediaTime() - t0) * 1000
        }
        let words = ["Notlet", "keeps", "a", "tiny", "scratchpad", "in", "your", "menu", "bar", "with", "colored", "dots"]
        var md = "# Benchmark\n"
        var count = 0
        var line = 0
        while count < 20_000 {
            var l = line % 20 == 0 ? "- " : (line % 33 == 0 ? "- [ ] " : "")
            for _ in 0..<14 { l += words[count % words.count] + (count % 50 == 0 ? " **bold**" : "") + " "; count += 1 }
            md += l + "\n"
            line += 1
        }
        var attributed = NSMutableAttributedString()
        report("bench.loadMarkdown20k", milliseconds: ms { attributed = AttributedMarkdown.attributedString(fromMarkdown: md, style: style) })

        let tv = NotletTextView.make()
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 380, height: 480))
        scroll.documentView = tv
        tv.frame = NSRect(x: 0, y: 0, width: 380, height: 480)
        let window = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: 380, height: 480), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = scroll
        report("bench.setText20k", milliseconds: ms { tv.textStorage?.setAttributedString(attributed) })
        report("bench.viewportLayout", milliseconds: ms {
            tv.textLayoutManager?.textViewportLayoutController.layoutViewport()
        })
        let mid = (tv.string as NSString).length / 2
        tv.setSelectedRange(NSRange(location: mid, length: 0))
        var perKey: [Double] = []
        for i in 0..<300 {
            let ch = i % 17 == 16 ? " " : String(Character(UnicodeScalar(97 + i % 26)!))
            perKey.append(ms {
                tv.insertText(ch, replacementRange: NSRange(location: NSNotFound, length: 0))
                tv.textLayoutManager?.textViewportLayoutController.layoutViewport()
            })
        }
        perKey.sort()
        report("bench.keystrokeMedian", milliseconds: perKey[perKey.count / 2])
        report("bench.keystrokeP95", milliseconds: perKey[Int(Double(perKey.count) * 0.95)])
        report("bench.keystrokeMax", milliseconds: perKey.last ?? 0)
        report("bench.returnInList", milliseconds: ms { tv.insertNewline(nil) })
        let snapshot = NSAttributedString(attributedString: tv.textStorage!)
        report("bench.encodeRTF", milliseconds: ms { _ = RichTextCodec.encode(snapshot) })
        report("bench.serializeMarkdown", milliseconds: ms { _ = AttributedMarkdown.markdown(from: snapshot) })
        let rtf = RichTextCodec.encode(snapshot)
        report("bench.decodeRTF20k", milliseconds: ms { _ = RichTextCodec.decode(rtf, style: style) })
        let string = tv.string
        report("bench.wordCount", milliseconds: ms { _ = TextCounter.counts(for: string, selection: nil) })
        report("bench.residentMBWithLargeNote", milliseconds: residentMemoryMB())
        withExtendedLifetime(window) {}
        report("bench.done", milliseconds: 0)
    }
}

// MARK: - Main-thread hang watchdog (NOTLET_MEASURE=1 only)

/// Pings the main thread every 16 ms from a background thread and records how long each ping
/// waited. Stalls over 50 ms are "hangs" (the same threshold Instruments' Hangs track uses for
/// micro-hangs is 100 ms; we use the stricter 50 ms budget).
final class HangWatchdog: @unchecked Sendable {
    private let lock = NSLock()
    private var worst: Double = 0
    private var hangs = 0
    private var samples = 0
    private var running = true
    private(set) var stalls: [(at: Double, ms: Double)] = []
    let origin = CACurrentMediaTime()

    func start() {
        let thread = Thread { [self] in
            while lock.withLock({ running }) {
                let sent = CACurrentMediaTime()
                let sem = DispatchSemaphore(value: 0)
                DispatchQueue.main.async { sem.signal() }
                sem.wait()
                let waited = (CACurrentMediaTime() - sent) * 1000
                lock.withLock {
                    samples += 1
                    worst = max(worst, waited)
                    if waited > 50 { hangs += 1; stalls.append(((sent - origin) * 1000, waited)) }
                }
                Thread.sleep(forTimeInterval: 0.016)
            }
        }
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    func stop() -> (samples: Int, hangs: Int, worstMs: Double, stalls: [(at: Double, ms: Double)]) {
        lock.withLock {
            running = false
            return (samples, hangs, worst, stalls)
        }
    }
}

// MARK: - Image-heavy dot benchmark (NOTLET_BENCH_IMAGES=1, use with -NotletStoreName <scratch>)

extension LaunchMetrics {
    /// Opens a dot holding 20 display-sized screenshots and reports how long the main thread is
    /// busy and the memory afterwards. Seeds the (scratch) store on first run.
    static func runImageBenchmark(model: AppModel) {
        guard model.dots.count > 3 else { return }
        let dotID = model.dots[3].id
        if (model.dotModel(dotID)?.note?.attachments ?? []).count < 20, let dot = model.dotModel(dotID) {
            var md = "# Screenshots\n"
            for i in 0..<20 {
                guard let ctx = CGContext(data: nil, width: 3840, height: 2160, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
                for y in stride(from: 0, to: 2160, by: 120) {
                    for x in stride(from: 0, to: 3840, by: 160) {
                        ctx.setFillColor(CGColor(red: CGFloat((x * 7 + i * 13) % 255) / 255, green: CGFloat((y * 3 + i * 29) % 255) / 255,
                                                 blue: CGFloat((x + y + i * 5) % 255) / 255, alpha: 1))
                        ctx.fill(CGRect(x: x, y: y, width: 160, height: 120))
                    }
                }
                guard let image = ctx.makeImage(), let png = ImageEncoder.data(image, type: .png) else { continue }
                let id = model.store.addAttachment(to: dot, data: png, utType: "public.png", filename: "Bench \(i).png")
                md += "Shot \(i + 1)\n![](\(NotletLinkScheme.attachmentURL(id)))\n"
            }
            model.setText(md, of: dotID)
            model.editor.flushAll()
            model.editor.discardPage(dotID)
        }
        let before = residentMemoryMB()
        let t0 = CACurrentMediaTime()
        if ProcessInfo.processInfo.environment["NOTLET_BENCH_SHOW"] == "1" {
            // Visual check: open the panel on the dot while thumbnails are still loading.
            model.activeDotID = dotID
            model.panel?.show()
        } else {
            model.editor.show(dotID: dotID, animated: false, focus: false)
        }
        model.editor.activeTextView?.textLayoutManager?.textViewportLayoutController.layoutViewport()
        report("benchImages.openDotMainThreadMs", milliseconds: (CACurrentMediaTime() - t0) * 1000)
        Task { @MainActor in
            while model.attachments.pendingThumbnailCount > 0 { try? await Task.sleep(for: .milliseconds(5)) }
            report("benchImages.thumbnailsReadyMs", milliseconds: (CACurrentMediaTime() - t0) * 1000)
            try? await Task.sleep(for: .seconds(3))   // let any asynchronous thumbnail work finish
            report("benchImages.residentMBBefore", milliseconds: before)
            report("benchImages.residentMBAfter", milliseconds: residentMemoryMB())
            report("benchImages.done", milliseconds: 0)
        }
    }

    /// Draw cost of one region-selection drag event on a 5K frozen frame: the whole view (what every
    /// drag redrew) versus the area a drag now invalidates.
    static func runRegionBenchmark() {
        let pixels = CGSize(width: 5120, height: 2880)
        guard let ctx = CGContext(data: nil, width: Int(pixels.width), height: Int(pixels.height), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue) else { return }
        ctx.setFillColor(CGColor(red: 0.3, green: 0.5, blue: 0.7, alpha: 1)); ctx.fill(CGRect(origin: .zero, size: pixels))
        guard let image = ctx.makeImage() else { return }
        let view = RegionSelectionView(frame: NSRect(x: 0, y: 0, width: 2560, height: 1440), image: image)
        let old = NSRect(x: 600, y: 500, width: 400, height: 260), new = NSRect(x: 600, y: 492, width: 408, height: 268)
        let dirty = old.insetBy(dx: -4, dy: -4).union(NSRect(x: old.maxX - 240, y: old.minY - 56, width: 244, height: 60))
            .union(new.insetBy(dx: -4, dy: -4).union(NSRect(x: new.maxX - 240, y: new.minY - 56, width: 244, height: 60)))
        func median(_ rect: NSRect) -> Double {
            guard let rep = view.bitmapImageRepForCachingDisplay(in: rect) else { return 0 }
            let samples = (0..<15).map { _ -> Double in
                let t0 = CACurrentMediaTime()
                view.cacheDisplay(in: rect, to: rep)
                return (CACurrentMediaTime() - t0) * 1000
            }.sorted()
            return samples[samples.count / 2]
        }
        report("benchRegion.fullRedrawMs", milliseconds: median(view.bounds))
        report("benchRegion.dragRedrawMs", milliseconds: median(dirty))
        report("benchRegion.done", milliseconds: 0)
    }
}
