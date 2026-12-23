// Switches the monitors' inputs when the small USB hub (Glove80) leaves/joins this Mac (USB switch click).
// Not in use with the current desk setup: the Windows PC does the switching (see README.md).
// Usage: monitor-switch [away|here|status]   (no argument = watch USB)
import Foundation
import IOKit
import IOKit.usb
let bdPath = "/Applications/BetterDisplay.app/Contents/MacOS/BetterDisplay"
// "At the Mac" while ANY of these is connected, so one frozen or unplugged device cannot trigger a switch.
let triggers: Set<String> = ["USB 2.0 Hub [MTT]", "Glove80 Left"]
// LG input codes to send (command 0xF4, alternate address): HDMI 1 = 144, HDMI 2 = 145, DisplayPort = 208
struct Input { let name: String; let send: Int; let reads: String? }  // reads: value 0xF4 returns afterwards, nil = not known yet
struct Monitor { let label: String; let product: String; let away: Input; let here: Input }
let monitors = [
  Monitor(label: "OLED", product: "LG ULTRAGEAR+",
          away: Input(name: "Windows (DP)", send: 208, reads: "7"), here: Input(name: "Mac (HDMI 1)", send: 144, reads: "6")),
  Monitor(label: "Portrait", product: "LG ULTRAGEAR",
          away: Input(name: "Windows (HDMI 2)", send: 145, reads: nil), here: Input(name: "Mac (HDMI 1)", send: 144, reads: nil)),
]
func log(_ s: String) { print("\(ISO8601DateFormatter().string(from: Date())) \(s)"); fflush(stdout) }
@discardableResult func bd(_ a: [String]) -> String {
  let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: bdPath); p.arguments = a
  p.standardOutput = o; p.standardError = FileHandle.nullDevice
  do { try p.run() } catch { return "" }
  let k = DispatchWorkItem { if p.isRunning { p.terminate() } }
  DispatchQueue.global().asyncAfter(deadline: .now() + 6, execute: k)
  let d = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); k.cancel()
  return String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
}
func current(_ m: Monitor) -> String { bd(["get", "-productName=\(m.product)", "-ddc", "-vcp=0xF4"]) }
func send(_ m: Monitor, _ i: Input) { bd(["set", "-productName=\(m.product)", "-ddcAlt", "-vcp=0xF4", "-value=\(i.send)"]) }
func switchOne(_ m: Monitor, toMac: Bool, _ stillWanted: () -> Bool) -> Bool {
  let t = toMac ? m.here : m.away
  for i in 1...8 {
    guard stillWanted() else { log("\(m.label): cancelled"); return false }
    let c = current(m)
    if Int(c) == nil {
      // Going to Windows and unreachable: hub unplugged. No known reading: cable does not pass commands. Do not retry.
      if !toMac || (t.reads == nil && i >= 2) { log("\(m.label): does not answer, skipped"); return false }
      Thread.sleep(forTimeInterval: 1); continue
    }
    if let r = t.reads, c == r { log("\(m.label): on \(t.name)"); return true }
    send(m, t); Thread.sleep(forTimeInterval: 2)
    let n = current(m)
    guard let r = t.reads else { log("\(m.label): sent \(t.name), input reading \(c) -> \(n)"); return true }
    if n == r { log("\(m.label): switched to \(t.name), try \(i)"); return true }
  }
  log("\(m.label): could not confirm \(t.name)"); return false
}
func switchAll(toMac: Bool, _ stillWanted: () -> Bool) -> Bool {
  var ok = false
  for (i, m) in monitors.enumerated() {
    let r = switchOne(m, toMac: toMac, stillWanted); if i == 0 { ok = r }
    if i == 0 && !r && !toMac { return false }  // OLED unreachable: whole hub is gone, leave everything alone
  }
  return ok
}
if CommandLine.arguments.count > 1 {
  switch CommandLine.arguments[1] {
  case "away": exit(switchAll(toMac: false, { true }) ? 0 : 1)
  case "here": exit(switchAll(toMac: true, { true }) ? 0 : 1)
  case "status": for m in monitors { print("\(m.label): input reading \(current(m))") }; print("trigger present: \(present())"); exit(0)
  default: print("use: away | here | status"); exit(2)
  }
}
func present() -> Bool {
  var it: io_iterator_t = 0; let m = IOServiceMatching("IOUSBHostDevice") as NSMutableDictionary
  guard IOServiceGetMatchingServices(kIOMainPortDefault, m, &it) == 0 else { return false }
  defer { IOObjectRelease(it) }; var found = false
  while case let s = IOIteratorNext(it), s != 0 {
    if let n = IORegistryEntryCreateCFProperty(s, "USB Product Name" as CFString, nil, 0)?.takeRetainedValue() as? String, triggers.contains(n) { found = true }
    IOObjectRelease(s) }
  return found
}
let q = DispatchQueue(label: "switch"); let lock = NSLock(); var gen = 0; var state = present()
func changed() { // main queue; wait 1s for the USB hub to settle
  DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
    let now = present(); guard now != state else { return }
    state = now; lock.lock(); gen += 1; let g = gen; lock.unlock()
    log("USB hub \(now ? "connected" : "disconnected")")
    q.async { _ = switchAll(toMac: now) { lock.lock(); defer { lock.unlock() }; return g == gen } }
  }
}
let port = IONotificationPortCreate(kIOMainPortDefault)!; IONotificationPortSetDispatchQueue(port, .main)
let cb: IOServiceMatchingCallback = { _, it in while case let s = IOIteratorNext(it), s != 0 { IOObjectRelease(s) }; changed() }
var i1: io_iterator_t = 0, i2: io_iterator_t = 0
IOServiceAddMatchingNotification(port, kIOFirstMatchNotification, IOServiceMatching("IOUSBHostDevice"), cb, nil, &i1); cb(nil, i1)
IOServiceAddMatchingNotification(port, kIOTerminatedNotification, IOServiceMatching("IOUSBHostDevice"), cb, nil, &i2); cb(nil, i2)
log("watching USB hub; currently \(state ? "connected" : "not connected")")
dispatchMain()
