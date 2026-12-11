// Native UI smoke test on a disposable GitHub runner. Drive the Finder install
// and the shipped app through the window server and check the actual pasteboard.
import AppKit
import ApplicationServices

struct Failure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

func waitFor<T>(_ name: String, timeout: TimeInterval = 10, _ read: () -> T?) throws -> T {
    let deadline = Date().addingTimeInterval(timeout)
    repeat {
        if let result = read() { return result }
        Thread.sleep(forTimeInterval: 0.1)
    } while Date() < deadline
    throw Failure("Timed out waiting for \(name)")
}

let eventSource = CGEventSource(stateID: .hidSystemState)

func key(_ code: CGKeyCode, command: Bool = false) {
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: eventSource, virtualKey: code, keyDown: down)!
        event.flags = command ? .maskCommand : []
        event.post(tap: .cghidEventTap)
    }
    Thread.sleep(forTimeInterval: 0.15)
}

func mouse(_ type: CGEventType, _ at: CGPoint, clicks: Int64 = 1, delta: CGPoint = .zero) {
    let event = CGEvent(mouseEventSource: eventSource, mouseType: type, mouseCursorPosition: at, mouseButton: .left)!
    event.setIntegerValueField(.mouseEventClickState, value: clicks)
    event.setDoubleValueField(.mouseEventDeltaX, value: delta.x)
    event.setDoubleValueField(.mouseEventDeltaY, value: delta.y)
    event.post(tap: .cghidEventTap)
    Thread.sleep(forTimeInterval: 0.08)
}

func attr(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(element, key as CFString, &value)
    return value
}

func find(_ element: AXUIElement, matching: (AXUIElement) -> Bool) -> AXUIElement? {
    if matching(element) { return element }
    for child in attr(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
        if let result = find(child, matching: matching) { return result }
    }
    return nil
}

func frame(_ element: AXUIElement) -> CGRect? {
    guard let p = attr(element, kAXPositionAttribute), let s = attr(element, kAXSizeAttribute) else { return nil }
    var origin = CGPoint.zero
    var size = CGSize.zero
    guard AXValueGetValue(p as! AXValue, .cgPoint, &origin),
          AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
    return CGRect(origin: origin, size: size)
}

func labels(_ element: AXUIElement) -> [String] {
    [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute].compactMap { attr(element, $0) as? String }
}

func dumpTree(_ element: AXUIElement, depth: Int = 0) {
    guard depth < 10 else { return }
    print(String(repeating: " ", count: depth), attr(element, kAXRoleAttribute) ?? "?" as CFString,
          labels(element), frame(element) ?? .zero)
    for child in attr(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] { dumpTree(child, depth: depth + 1) }
}

func seedTasks() throws -> URL {
    let store = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                            appropriateFor: nil, create: true).appendingPathComponent("BCTask")
    try FileManager.default.createDirectory(at: store, withIntermediateDirectories: true)
    let now = Date().timeIntervalSince1970
    var tasks: [[String: Any]] = []
    for (index, item) in [
        ("Review onboarding copy for launch", "Confirm the empty state with Ana.", "todo"),
        ("Polish the menu bar", "Check keyboard navigation and contrast.", "doing"),
        ("Share the release notes", "The draft is ready for review.", "done"),
        ("Archive project notes", "Keep the handover for reference.", "done")
    ].enumerated() {
        var task: [String: Any] = ["id": UUID().uuidString, "title": item.0, "notes": item.1,
                                  "status": item.2, "createdAt": now - 9000, "updatedAt": now - Double(index),
                                  "isPinned": item.2 == "doing"]
        if item.2 == "done" { task["completedAt"] = index == 3 ? now - 7200 : now - 60 }
        if index == 3 { task["archivedAt"] = now - 3600 }
        tasks.append(task)
    }
    let data = try JSONSerialization.data(withJSONObject: ["schemaVersion": 2, "tasks": tasks])
    let url = store.appendingPathComponent("tasks.json")
    try data.write(to: url, options: .withoutOverwriting)
    return url
}

func storedTask(_ title: String, in file: URL) -> [String: Any]? {
    guard let data = try? Data(contentsOf: file),
          let document = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let tasks = document["tasks"] as? [[String: Any]] else { return nil }
    return tasks.first { $0["title"] as? String == title }
}

func textFrame(_ window: AXUIElement, _ text: String) throws -> CGRect {
    try waitFor(text) {
        find(window) { element in
            let role = attr(element, kAXRoleAttribute) as? String ?? ""
            let names = labels(element)
            return ["AXStaticText", "AXTextField", "AXTextArea", "AXHeading"].contains(role)
                && (names.contains(text) || names.contains("Notes: " + text))
        }.flatMap(frame)
    }
}

func click(_ point: CGPoint, count: Int64 = 1) {
    mouse(.leftMouseDown, point, clicks: count)
    mouse(.leftMouseUp, point, clicks: count)
}

func drag(from start: CGPoint, to end: CGPoint, hoverAtEnd: TimeInterval = 0.45) {
    mouse(.mouseMoved, start, clicks: 0)
    mouse(.leftMouseDown, start)
    Thread.sleep(forTimeInterval: 0.15)
    let delta = CGPoint(x: (end.x - start.x) / 16, y: (end.y - start.y) / 16)
    for step in 1...16 {
        let at = CGPoint(x: start.x + CGFloat(step) * delta.x, y: start.y + CGFloat(step) * delta.y)
        mouse(.leftMouseDragged, at, delta: delta)
        if step == 4 { Thread.sleep(forTimeInterval: 0.3) }
    }
    Thread.sleep(forTimeInterval: hoverAtEnd)
    mouse(.leftMouseDragged, end)
    mouse(.leftMouseUp, end)
}

func copyWord(_ text: String, in window: AXUIElement) throws {
    let rect = try textFrame(window, text)
    let point = CGPoint(x: rect.minX + 10, y: rect.minY + 8)
    NSPasteboard.general.clearContents()
    mouse(.mouseMoved, point, clicks: 0)
    click(point)
    click(point, count: 2)
    key(8, command: true)
    let expected = String(text.prefix(while: { !$0.isWhitespace }))
    let copied = try? waitFor("copy of " + expected) {
        NSPasteboard.general.string(forType: .string).flatMap { $0 == expected ? $0 : nil }
    }
    guard copied == expected else {
        let focused = attr(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute)
        if let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() {
            let target = focused as! AXUIElement
            print("Focused labels:", labels(target), "selected:", attr(target, kAXSelectedTextAttribute) as? String ?? "")
        }
        throw Failure("Expected '\(expected)', copied \(String(describing: copied))")
    }
    print("Copied selected word '\(expected)'")
}

func switchTo(_ label: String, in window: AXUIElement) throws {
    let button = try waitFor(label) {
        find(window) { attr($0, kAXRoleAttribute) as? String == "AXRadioButton" && labels($0).contains(label) }
    }
    guard AXUIElementPerformAction(button, kAXPressAction as CFString) == .success else {
        throw Failure("Could not switch to \(label)")
    }
    Thread.sleep(forTimeInterval: 0.3)
}

func captureWindow(_ name: String, pid: pid_t, layer: Int = 0, title: String? = nil, into images: URL) throws {
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
    guard let id = windows?.first(where: {
        ($0[kCGWindowOwnerPID as String] as? Int32) == pid && ($0[kCGWindowLayer as String] as? Int) == layer
            && (title == nil || $0[kCGWindowName as String] as? String == title)
    })?[kCGWindowNumber as String] as? UInt32 else { throw Failure("No app window to capture") }
    let capture = Process()
    capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    capture.arguments = ["-x", "-o", "-l", String(id), images.appendingPathComponent(name + ".png").path]
    try capture.run()
    capture.waitUntilExit()
    guard capture.terminationStatus == 0 else { throw Failure("Failed to capture \(name)") }
}

func verifyGraphiteCanvas(in screenshot: URL) throws {
    guard let bitmap = NSBitmapImageRep(data: try Data(contentsOf: screenshot)) else {
        throw Failure("Could not read \(screenshot.lastPathComponent)")
    }
    // At 16 pt, both samples clear the pinned panel's scrollbar and stay
    // inside the empty margins of the full-size task views.
    let inset = Int((16 * CGFloat(bitmap.pixelsWide) / bitmap.size.width).rounded())
    for x in [inset, bitmap.pixelsWide - 1 - inset] {
        for y in [bitmap.pixelsHigh / 3, 2 * bitmap.pixelsHigh / 3] {
            guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else {
                throw Failure("Could not sample the panel at \(x), \(y)")
            }
            let brightest = max(color.redComponent, color.greenComponent, color.blueComponent)
            let darkest = min(color.redComponent, color.greenComponent, color.blueComponent)
            guard brightest < 0.20, brightest - darkest < 0.05, color.alphaComponent >= 0.92 else {
                throw Failure("Expected near-opaque graphite at \(x), \(y), found \(color)")
            }
        }
    }
}

func installUsingFinder(_ app: URL, images: URL) throws -> URL {
    let installed = URL(fileURLWithPath: "/Applications/BCTask.app")
    guard ProcessInfo.processInfo.environment["RUNNER_ENVIRONMENT"] == "github-hosted",
          !FileManager.default.fileExists(atPath: installed.path) else {
        throw Failure("Finder installation requires a fresh hosted runner.")
    }
    let volume = app.deletingLastPathComponent()
    let title = volume.lastPathComponent
    guard NSWorkspace.shared.open(volume),
          let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else {
        throw Failure("Could not open the disk image in Finder")
    }
    let ax = AXUIElementCreateApplication(finder.processIdentifier)
    let window = try waitFor("Finder window for " + title, timeout: 30) {
        (attr(ax, kAXWindowsAttribute) as? [AXUIElement])?.first { labels($0).contains(title) }
    }
    guard let rect = frame(window) else { throw Failure("Finder did not report the installer bounds") }
    // Drop the left icon on the right icon, as a person following the arrow would.
    let left = CGPoint(x: rect.minX + rect.width * 0.22, y: rect.midY)
    let right = CGPoint(x: rect.minX + rect.width * 0.78, y: rect.midY)
    drag(from: left, to: right, hoverAtEnd: 0.05)
    _ = try waitFor("Finder to install BCTask in Applications", timeout: 30) {
        FileManager.default.isExecutableFile(atPath: installed.appendingPathComponent("Contents/MacOS/BCTask").path) ? true : nil
    }
    // Finder populates bundle icons after first opening a newly mounted image.
    // Capture the settled window after the copy and deselect its source icon.
    click(CGPoint(x: rect.minX + 24, y: rect.maxY - 20))
    try captureWindow("installer", pid: finder.processIdentifier, title: title, into: images)
    print("Finder copied BCTask.app from the mounted installer to /Applications")
    return installed
}

func run() throws {
    let arguments = CommandLine.arguments
    let install = arguments.count == 4 && arguments[3] == "--install-dmg"
    guard ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true", arguments.count == 3 || install else {
        throw Failure("This test uses the clipboard and mouse of a disposable GitHub runner.")
    }
    let source = URL(fileURLWithPath: arguments[1]).standardizedFileURL
    let images = URL(fileURLWithPath: arguments[2], isDirectory: true)
    try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
    let app = install ? try installUsingFinder(source, images: images) : source
    let taskFile = try seedTasks()
    let proc = Process()
    proc.executableURL = app.appendingPathComponent("Contents/MacOS/BCTask")
    try proc.run()
    defer { if proc.isRunning { proc.terminate() } }
    let pid = proc.processIdentifier
    let ax = AXUIElementCreateApplication(pid)
    print("AX trusted: \(AXIsProcessTrusted()); posting events: \(CGPreflightPostEventAccess())")
    print("Reduce Transparency:", NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency,
          "Increase Contrast:", NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast)
    let window = try waitFor("main window") { (attr(ax, kAXWindowsAttribute) as? [AXUIElement])?.first }
    let title = "Review onboarding copy for launch"
    let note = "Confirm the empty state with Ana."
    var failures: [String] = []
    func check(_ name: String, _ operation: () throws -> Void) {
        do {
            try operation()
            print("Passed " + name)
        } catch {
            failures.append(name + " — " + error.localizedDescription)
            print("Failed " + failures.last!)
        }
    }

    _ = try textFrame(window, title)
    try captureWindow("list", pid: pid, into: images)
    check("list title") { try copyWord(title, in: window) }
    check("list notes") { try copyWord(note, in: window) }
    try switchTo("Kanban", in: window)
    try captureWindow("kanban", pid: pid, into: images)
    var selectedText: String?
    check("Kanban drag selection") {
        let rect = try textFrame(window, title)
        let y = rect.minY + 8
        NSPasteboard.general.clearContents()
        drag(from: CGPoint(x: rect.minX + 11, y: y), to: CGPoint(x: rect.minX + 54, y: y))
        key(8, command: true)
        let copied = (try? waitFor("selected range on pasteboard") {
            NSPasteboard.general.string(forType: .string).flatMap { $0.isEmpty ? nil : $0 }
        }) ?? ""
        try captureWindow("selection", pid: pid, into: images)
        guard copied.count >= 4, title.contains(copied), copied != title else {
            throw Failure("Dragging across the Kanban title copied '\(copied)'")
        }
        guard storedTask(title, in: taskFile)?["status"] as? String == "todo" else {
            throw Failure("Selecting a title moved its card")
        }
        selectedText = copied
        print("Kanban drag copied '\(copied)'")
    }

    check("Kanban title") { try copyWord(title, in: window) }
    check("Kanban notes") { try copyWord(note, in: window) }
    check("Kanban card move") {
        let handle = try waitFor("card drag handle") {
            find(window) { labels($0).contains("Drag " + title) }.flatMap(frame)
        }
        let target = try waitFor("Doing column") {
            find(window) { labels($0).contains { $0.hasPrefix("Doing, ") } }.flatMap(frame)
        }
        let end = CGPoint(x: target.midX, y: min(target.maxY - 18, (frame(window)?.maxY ?? target.maxY) - 36))
        print("Card drag from", handle, "to", end, "in", target)
        drag(from: CGPoint(x: handle.midX, y: handle.midY), to: end)
        _ = try waitFor("card move to Doing") {
            storedTask(title, in: taskFile)?["status"] as? String == "doing" ? true : nil
        }
    }
    check("paste into new task") {
        let copied = selectedText ?? "Paste check"
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(copied, forType: .string)
        key(45, command: true)
        _ = try waitFor("focus on task entry") {
            guard let element = attr(ax, kAXFocusedUIElementAttribute) else { return nil as Bool? }
            let focused = element as! AXUIElement
            return attr(focused, kAXRoleAttribute) as? String == "AXTextField" ? true : nil
        }
        key(9, command: true)
        key(36)
        let savedTitle = copied.trimmingCharacters(in: .whitespacesAndNewlines)
        _ = try waitFor("pasted task in the store") { storedTask(savedTitle, in: taskFile) }
    }
    try switchTo("Archive", in: window)
    try captureWindow("archive", pid: pid, into: images)
    check("archive title") { try copyWord("Archive project notes", in: window) }
    check("archive notes") { try copyWord("Keep the handover for reference.", in: window) }
    check("pinned card") {
        let pinned = "Polish the menu bar"
        guard let extras = attr(ax, kAXExtrasMenuBarAttribute) else { throw Failure("Missing menu bar tickers") }
        let ticker = try waitFor("pinned task ticker") {
            find(extras as! AXUIElement) { labels($0).contains(pinned) }
        }
        let press = AXUIElementPerformAction(ticker, kAXPressAction as CFString)
        print("Ticker AX press", press.rawValue)
        if press != .success, let rect = frame(ticker) {
            click(CGPoint(x: rect.midX, y: rect.midY))
        }
        let card = try waitFor("pinned card") {
            (attr(ax, kAXWindowsAttribute) as? [AXUIElement])?.first { candidate in
                labels(candidate).contains(pinned) || find(candidate) {
                    labels($0).contains(pinned) && ["AXTextArea", "AXHeading", "AXStaticText"].contains(attr($0, kAXRoleAttribute) as? String ?? "")
                } != nil
            }
        }
        try captureWindow("pinned", pid: pid, layer: Int(CGWindowLevelForKey(.floatingWindow)), into: images)
        try copyWord(pinned, in: card)
        try copyWord("Check keyboard navigation and contrast.", in: card)
    }
    for name in ["list", "kanban", "archive", "pinned"] {
        check("\(name) graphite background") {
            try verifyGraphiteCanvas(in: images.appendingPathComponent(name + ".png"))
        }
    }
    if !failures.isEmpty {
        for item in attr(ax, kAXWindowsAttribute) as? [AXUIElement] ?? [] { dumpTree(item) }
        if let extras = attr(ax, kAXExtrasMenuBarAttribute) { dumpTree(extras as! AXUIElement) }
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        for w in windows ?? [] where w[kCGWindowOwnerPID as String] as? Int32 == pid {
            print("Visible window", w[kCGWindowName as String] ?? "", w[kCGWindowBounds as String] ?? "", w[kCGWindowLayer as String] ?? "")
        }
        throw Failure(failures.joined(separator: "\n"))
    }
}

do { try run() } catch {
    FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
    exit(1)
}
