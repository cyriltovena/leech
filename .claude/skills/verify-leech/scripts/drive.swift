// Drives one Leech window through macOS accessibility. Called by verify-leech.sh.
import AppKit
import ApplicationServices

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("drive: \(message)\n".utf8))
    exit(1)
}

func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

struct Item {
    let element: AXUIElement
    let role: String
    let text: String
}

func walk(_ element: AXUIElement, into items: inout [Item]) {
    let role = attribute(element, kAXRoleAttribute) as? String ?? ""
    if role == "AXMenuBar" { return }
    let texts = [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute]
        .compactMap { attribute(element, $0) as? String }.filter { !$0.isEmpty }
    items.append(Item(element: element, role: role, text: texts.joined(separator: " | ")))
    for child in attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] { walk(child, into: &items) }
}

/// Converts one raw frame from `leech --render`, which is 2880 by 1800 BGRA.
func writePNG(_ input: String, _ output: String) {
    let (width, height) = (2880, 1800)
    guard let data = FileManager.default.contents(atPath: input), data.count >= width * height * 4 else { fail("no complete frame in \(input)") }
    let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
    guard let provider = CGDataProvider(data: data as CFData),
          let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: info),
                              provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent),
          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { fail("cannot encode the frame") }
    do { try png.write(to: URL(fileURLWithPath: output)) } catch { fail("cannot write \(output)") }
}

let args = Array(CommandLine.arguments.dropFirst())
if args.count == 3 && args[0] == "png" { writePNG(args[1], args[2]); exit(0) }
guard args.count >= 2, let pid = pid_t(args[0]) else { fail("usage: drive PID COMMAND [ARGUMENT...]") }
guard AXIsProcessTrusted() else {
    fail("no Accessibility permission. Allow the app that runs this shell in System Settings > Privacy & Security > Accessibility")
}
let app = AXUIElementCreateApplication(pid)

func snapshot() -> [Item] {
    var items: [Item] = []
    walk(app, into: &items)
    return items
}

func press(_ item: Item) {
    let result = AXUIElementPerformAction(item.element, kAXPressAction as CFString)
    if result != .success { fail("press failed with AXError \(result.rawValue)") }
}

func key(_ code: CGKeyCode, _ flags: CGEventFlags = [], text: String? = nil) {
    for down in [true, false] {
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else { fail("no keyboard event") }
        event.flags = flags
        if let text { event.keyboardSetUnicodeString(stringLength: text.utf16.count, unicodeString: Array(text.utf16)) }
        event.postToPid(pid)
        usleep(15_000)
    }
}

/// Polls because the window redraws after each action.
func wait(seconds: Double, until done: ([Item]) -> Bool) -> Bool {
    let end = Date().addingTimeInterval(seconds)
    repeat {
        if done(snapshot()) { return true }
        usleep(100_000)
    } while Date() < end
    return false
}

let argument = args.count > 2 ? args[2] : ""
switch args[1] {
case "tree":
    for item in snapshot() where !item.text.isEmpty { print("\(item.role)\t\(item.text)") }
case "press":
    // An exact name wins over a prefix, because row names end in sizes and ages.
    let buttons = snapshot().filter { $0.role == "AXButton" }
    let exact = buttons.filter { $0.text == argument }
    let matches = exact.isEmpty ? buttons.filter { !argument.isEmpty && $0.text.hasPrefix(argument) } : exact
    let index = args.count > 3 ? Int(args[3]) ?? 0 : 1
    if matches.count > 1 && args.count < 4 { fail("\(matches.count) buttons match '\(argument)'. Add the number to press, from 1") }
    guard index >= 1, index <= matches.count else { fail("no button '\(argument)' at \(index)") }
    press(matches[index - 1])
    print("pressed\t\(matches[index - 1].text)")
case "check":
    // Leech gives its checkboxes no name. Each one comes just before its row's button.
    let buttons = snapshot().filter { $0.role == "AXButton" }
    let rows = buttons.indices.filter { !argument.isEmpty && buttons[$0].text.hasPrefix(argument) }
    guard rows.count == 1, let row = rows.first, row > 0 else { fail("\(rows.count) rows match '\(argument)', expected 1") }
    guard buttons[row - 1].text.isEmpty || buttons[row - 1].text == "✓" else { fail("no checkbox before '\(argument)'") }
    press(buttons[row - 1])
    print("toggled\t\(buttons[row].text)")
case "type":
    guard let field = snapshot().first(where: { $0.role == "AXTextField" }) else { fail("no search field") }
    // AXPress leaves the field without focus, and its value is read-only.
    guard AXUIElementSetAttributeValue(field.element, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success else { fail("cannot focus the search field") }
    usleep(200_000)
    key(0, .maskCommand, text: "a")
    key(51)
    for character in argument { key(0, text: String(character)) }
    if !wait(seconds: 5, until: { items in
        guard let now = items.first(where: { $0.role == "AXTextField" }) else { return false }
        return attribute(now.element, kAXValueAttribute) as? String ?? "" == argument
    }) { fail("the search field does not hold '\(argument)'") }
    print("typed\t\(argument)")
case "key":
    switch argument {
    case "escape": key(53)
    case "rescan": key(15, .maskCommand, text: "r")
    default: fail("unknown key '\(argument)'")
    }
case "expect", "refute":
    let wanted = args[1] == "expect"
    if argument.isEmpty { fail("no text to look for") }
    if !wait(seconds: 10, until: { $0.contains { $0.text.contains(argument) } == wanted }) {
        fail(wanted ? "'\(argument)' did not appear in 10 s" : "'\(argument)' is still shown after 10 s")
    }
    print("\(wanted ? "shown" : "absent")\t\(argument)")
case "window":
    let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
    let own = list.filter { $0[kCGWindowOwnerPID as String] as? Int32 == pid && $0[kCGWindowLayer as String] as? Int == 0 }
    // The app also owns hidden helper windows. The one on screen is the user's.
    guard let shown = own.first(where: { $0[kCGWindowIsOnscreen as String] as? Bool == true }),
          let id = shown[kCGWindowNumber as String] as? Int else { fail("the window is not on this screen or space") }
    print(id)
default:
    fail("unknown command '\(args[1])'")
}
