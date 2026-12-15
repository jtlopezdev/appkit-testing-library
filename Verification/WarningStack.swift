// SPDX-FileCopyrightText: 2026 AppKitTesting contributors
// SPDX-License-Identifier: MPL-2.0
import AppKit
import Darwin
import MachO

// Interpret unslid system framework addresses on the collecting Mac only.
// Inspect symbol names without calling them. Output only counts and fixed flags.
_ = NSStringFromClass(NSTextView.self)
guard
    let imageIndex = (0..<_dyld_image_count()).first(where: {
        guard let path = _dyld_get_image_name($0) else { return false }
        return String(cString: path).hasSuffix("/AppKit.framework/Versions/C/AppKit")
    })
else { exit(1) }
let slide = _dyld_get_image_vmaddr_slide(imageIndex)
guard slide >= 0 else { exit(1) }
var resolved = 0
var lock = false
var detectors = false
var spell = false
var pending = false
var resign = false
while let line = readLine() {
    guard let address = UInt(line) else { exit(1) }
    let (current, overflow) = address.addingReportingOverflow(UInt(slide))
    guard !overflow, let pointer = UnsafeRawPointer(bitPattern: current) else { continue }
    var info = Dl_info()
    guard dladdr(pointer, &info) != 0, let path = info.dli_fname, let name = info.dli_sname else { continue }
    let image = String(cString: path)
    guard image.hasPrefix("/System/Library/") else { continue }
    resolved += 1
    let symbol = String(cString: name)
    if image.hasSuffix("/Foundation") && symbol.contains("NSConditionLock") { lock = true }
    if image.contains("/DataDetectors") || symbol.contains("DataDetectors") { detectors = true }
    if image.hasSuffix("/AppKit") {
        if symbol.contains("NSSpellChecker") { spell = true }
        if symbol.contains("performPendingTextChecking") { pending = true }
        if symbol.contains("resignFirstResponder") { resign = true }
    }
}
print(resolved, lock, detectors, spell, pending, resign)
