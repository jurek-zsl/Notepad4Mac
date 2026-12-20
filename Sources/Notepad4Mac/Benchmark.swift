import AppKit
import Darwin
import NotepadCore

/// What the benchmark drives. The classic text view and the large-file view each answer it, so both run the same steps.
@MainActor protocol BenchSurface: AnyObject {
    /// Moves by about `lines` lines, the way a scroll wheel does.
    func benchScroll(lines: Int)
    /// Jumps to a place in the file, 0 (top) to 1 (end), the way dragging the scrollbar does.
    func benchJump(to fraction: Double)
    func benchPlaceCaretInMiddle()
    func benchType(_ text: String)
    func benchFind(_ query: String) async -> Bool
    func benchReplaceAll(_ query: String, with replacement: String) async -> Int
    func benchGoToLine(_ line: Int) -> Bool
    /// Waits until the whole file has line numbers; when that was (`Benchmark.now()`), nil for an editor without an index.
    func benchIndexed() async -> UInt64?
    func benchSave() async -> Bool
}

/// Developer-only: NOTEPAD_BENCH=/out.txt with NOTEPAD_OPEN=/file opens the file, runs a fixed set of steps, and writes one
/// `name value` line per step as it goes (so a run that hangs or is killed still shows how far it got), then exits.
/// Times are milliseconds and include drawing. Scripts/bench-large.py runs it. NOTEPAD_BENCH_STEPS picks steps (default all).
final class Benchmark {
    static let shared = Benchmark()
    private let path = ProcessInfo.processInfo.environment["NOTEPAD_BENCH"]
    private let steps = Set((ProcessInfo.processInfo.environment["NOTEPAD_BENCH_STEPS"] ?? "scroll,type,find,goto,replace,save").split(separator: ",").map(String.init))
    private var opened: UInt64 = 0
    var isOn: Bool { path != nil }

    static func now() -> UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }
    static func ms(since start: UInt64) -> Double { Double(now() - start) / 1e6 }
    /// Time the main thread has worked, without its waits for the display: `CATransaction.flush` waits when frames come faster than it shows them.
    private static func cpu() -> UInt64 { clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) }

    private func write(_ name: String, _ value: Double) {
        guard let path, let line = "\(name) \(String(format: "%.2f", value))\n".data(using: .utf8) else { return }
        if !FileManager.default.fileExists(atPath: path) { FileManager.default.createFile(atPath: path, contents: nil) }
        guard let handle = FileHandle(forWritingAtPath: path) else { return }
        handle.seekToEndOfFile()
        handle.write(line)
        try? handle.close()
    }

    /// Memory the system charges to this process (what Activity Monitor calls Memory), in MB: now, and the highest so far.
    private static func footprint() -> (now: Double, peak: Double) {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        guard ok == KERN_SUCCESS else { return (0, 0) }
        return (Double(info.phys_footprint) / 1_048_576, Double(info.ledger_phys_footprint_peak) / 1_048_576)
    }

    /// Wraps the open: called right before the file is read.
    func willOpen() { opened = Self.now() }

    func didOpen(_ controller: NotepadWindowController) {
        guard isOn else { return }
        draw(controller)
        write("first_text_ms", Self.ms(since: opened))
        // Usable: the run loop has caught up with everything opening queued and goes idle, so keys and clicks are answered.
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, false, 0) { [self] _, _ in
            write("usable_ms", Self.ms(since: opened))
            write("memory_open_mb", Self.footprint().now)
            Task { @MainActor in await self.run(controller) }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    private func draw(_ controller: NotepadWindowController) {
        controller.window?.displayIfNeeded()
        CATransaction.flush()
    }

    private func percentile(_ values: [Double], _ p: Double) -> Double {
        let sorted = values.sorted()
        return sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count) * p))]
    }

    @MainActor private func run(_ c: NotepadWindowController) async {
        let surface = c.editor.benchSurface
        let env = ProcessInfo.processInfo.environment
        // AppKit does less for a window nobody can see, so a run only compares with runs that say the same here.
        write("app_active", NSApp.isActive ? 1 : 0)
        write("window_visible", c.window?.occlusionState.contains(.visible) == true ? 1 : 0)
        func timed(_ name: String, _ body: () async -> Void) async {
            let start = Self.now()
            await body()
            draw(c)
            write(name, Self.ms(since: start))
        }
        if steps.contains("scroll") {
            var times: [Double] = [], work: [Double] = []
            // At most 100 steps or 5 seconds each, so a slow build still gets through every step.
            func sweep(_ lines: Int) {
                let begun = Self.now()
                for _ in 0..<100 where Self.ms(since: begun) < 5000 {
                    let start = Self.now(), cpu = Self.cpu()
                    surface.benchScroll(lines: lines)
                    draw(c)
                    times.append(Self.ms(since: start))
                    work.append(Double(Self.cpu() - cpu) / 1e6)
                }
            }
            sweep(3)
            await timed("jump_middle_ms") { surface.benchJump(to: 0.5) }
            sweep(3)
            await timed("jump_end_ms") { surface.benchJump(to: 1) }
            sweep(-3)
            write("scroll_p50_ms", percentile(times, 0.5))
            write("scroll_p95_ms", percentile(times, 0.95))
            write("scroll_max_ms", times.max() ?? 0)
            write("scroll_work_p95_ms", percentile(work, 0.95))
        }
        if let indexed = await surface.benchIndexed() { write("indexed_ms", Double(indexed - opened) / 1e6) }
        if steps.contains("goto"), let line = env["NOTEPAD_BENCH_LINE"].flatMap(Int.init) {
            await timed("goto_ms") { if !surface.benchGoToLine(line) { self.write("goto_failed", 1) } }
        }
        if steps.contains("find") {
            await timed("find_near_end_ms") { if await !surface.benchFind("NEEDLE-AT-THE-END") { self.write("find_failed", 1) } }
            surface.benchJump(to: 0)
            await timed("find_missing_ms") { if await surface.benchFind("no such text anywhere") { self.write("find_failed", 1) } }
        }
        if steps.contains("type") {
            surface.benchPlaceCaretInMiddle()
            draw(c)
            var times: [Double] = [], work: [Double] = []
            let begun = Self.now()
            for _ in 0..<50 where Self.ms(since: begun) < 5000 {
                let start = Self.now(), cpu = Self.cpu()
                surface.benchType("x")
                draw(c)
                times.append(Self.ms(since: start))
                work.append(Double(Self.cpu() - cpu) / 1e6)
            }
            write("type_p50_ms", percentile(times, 0.5))
            write("type_max_ms", times.max() ?? 0)
            write("type_work_p50_ms", percentile(work, 0.5))
        }
        if steps.contains("replace") {
            await timed("replace_all_ms") { self.write("replaced", Double(await surface.benchReplaceAll("RARE-TOKEN", with: "replaced-token"))) }
        }
        if steps.contains("save") {
            await timed("save_ms") { if await !surface.benchSave() { self.write("save_failed", 1) } }
        }
        write("memory_end_mb", Self.footprint().now)
        write("memory_peak_mb", Self.footprint().peak)
        write("done", 1)
        exit(0)
    }
}

/// The ordinary NSTextView editor.
@MainActor final class ClassicBenchSurface: BenchSurface {
    private unowned let editor: EditorViewController
    private var tv: NSTextView { editor.textView }
    init(_ editor: EditorViewController) { self.editor = editor }

    private func move(to y: CGFloat) {
        let clip = editor.scrollView.contentView
        let limit = max(0, tv.frame.height - clip.bounds.height)
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: min(max(0, y), limit)))
        editor.scrollView.reflectScrolledClipView(clip)
    }

    func benchScroll(lines: Int) { move(to: editor.scrollView.contentView.bounds.origin.y + CGFloat(lines) * 16) }
    func benchJump(to fraction: Double) { move(to: (tv.frame.height - editor.scrollView.contentView.bounds.height) * fraction) }
    func benchPlaceCaretInMiddle() {
        let r = NSRange(location: (tv.string as NSString).length / 2, length: 0)
        tv.setSelectedRange(r)
        tv.scrollRangeToVisible(r)
    }
    func benchType(_ text: String) { tv.insertText(text, replacementRange: tv.selectedRange()) }
    func benchFind(_ query: String) async -> Bool {
        guard let found = FindEngine.find(query, in: tv.string, from: 0, options: FindOptions()) else { return false }
        tv.setSelectedRange(found)
        tv.scrollRangeToVisible(found)
        return true
    }
    func benchReplaceAll(_ query: String, with replacement: String) async -> Int {
        let result = FindEngine.replaceAll(query, with: replacement, in: tv.string, matchCase: false)
        let whole = NSRange(location: 0, length: (tv.string as NSString).length)
        guard result.count > 0, tv.shouldChangeText(in: whole, replacementString: result.text) else { return 0 }
        tv.textStorage?.replaceCharacters(in: whole, with: result.text)
        tv.didChangeText()
        return result.count
    }
    func benchGoToLine(_ line: Int) -> Bool {
        guard let offset = FindEngine.utf16Offset(ofLine: line, in: tv.string) else { return false }
        tv.setSelectedRange(NSRange(location: offset, length: 0))
        tv.scrollRangeToVisible(NSRange(location: offset, length: 0))
        return true
    }
    func benchIndexed() async -> UInt64? { nil }
    func benchSave() async -> Bool { (editor.view.window?.windowController as? NotepadWindowController)?.documentIO.save() ?? false }
}
