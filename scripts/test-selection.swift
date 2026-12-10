// Native UI smoke test on a disposable GitHub runner. Drive the shipped app
// through the window server and verify the actual pasteboard, including ranges.
import AppKit
import ApplicationServices

struct Failure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

func waitFor<T>(_ name: String, _ read: () -> T?) throws -> T {
    let deadline = Date().addingTimeInterval(10)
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
        ("Review onboarding copy", "Confirm the empty state with Ana.", "todo"),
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

func drag(from start: CGPoint, to end: CGPoint) {
    mouse(.mouseMoved, start, clicks: 0)
    mouse(.leftMouseDown, start)
    Thread.sleep(forTimeInterval: 0.15)
    let delta = CGPoint(x: (end.x - start.x) / 16, y: (end.y - start.y) / 16)
    for step in 1...16 {
        let at = CGPoint(x: start.x + CGFloat(step) * delta.x, y: start.y + CGFloat(step) * delta.y)
        mouse(.leftMouseDragged, at, delta: delta)
        if step == 4 { Thread.sleep(forTimeInterval: 0.3) }
    }
    Thread.sleep(forTimeInterval: 0.45)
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

func captureWindow(_ name: String, pid: pid_t, layer: Int = 0, into images: URL) throws {
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
    guard let id = windows?.first(where: {
        ($0[kCGWindowOwnerPID as String] as? Int32) == pid && ($0[kCGWindowLayer as String] as? Int) == layer
    })?[kCGWindowNumber as String] as? UInt32 else { throw Failure("No app window to capture") }
    let capture = Process()
    capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    capture.arguments = ["-x", "-o", "-l", String(id), images.appendingPathComponent(name + ".png").path]
    try capture.run()
    capture.waitUntilExit()
    guard capture.terminationStatus == 0 else { throw Failure("Failed to capture \(name)") }
}

func run() throws {
    guard ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true", CommandLine.arguments.count == 3 else {
        throw Failure("This test uses the clipboard and mouse of a disposable GitHub runner.")
    }
    let app = URL(fileURLWithPath: CommandLine.arguments[1]).standardizedFileURL
    let images = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
    try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
    let taskFile = try seedTasks()
    let proc = Process()
    proc.executableURL = app.appendingPathComponent("Contents/MacOS/BCTask")
    proc.environment = ProcessInfo.processInfo.environment.merging(["BCTASK_SELECTION_TRACE": "1"]) { _, new in new }
    try proc.run()
    defer { if proc.isRunning { proc.terminate() } }
    let pid = proc.processIdentifier
    let ax = AXUIElementCreateApplication(pid)
    print("AX trusted: \(AXIsProcessTrusted()); posting events: \(CGPreflightPostEventAccess())")
    print("Reduce Transparency:", NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency,
          "Increase Contrast:", NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast)
    let window = try waitFor("main window") { (attr(ax, kAXWindowsAttribute) as? [AXUIElement])?.first }
    let title = "Review onboarding copy"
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
        _ = try waitFor("pasted task in the store") { storedTask(copied, in: taskFile) }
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
