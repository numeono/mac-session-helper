import Foundation
import Darwin

let fm = FileManager.default
let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try fm.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
defer { try? fm.removeItem(at: root) }
let config = root.appendingPathComponent("settings")
let marker = root.appendingPathComponent("marker")
let fixture = Data(#"{"enabled":true}"#.utf8)
umask(0o077)
precondition(!StateFiles.hasMarker(marker))
try fixture.write(to: config, options: .atomic)
precondition(StateFiles.readJSON(config)["enabled"] as? Bool == true)
try fm.createSymbolicLink(at: marker, withDestinationURL: config)
precondition(StateFiles.readJSON(marker).isEmpty)
try fm.removeItem(at: config)
precondition(StateFiles.hasMarker(marker))
do {
    try StateFiles.removeStaleSocket(marker)
    preconditionFailure("Non-socket removed")
} catch SessionError.unsafeSession {}
precondition(StateFiles.hasMarker(marker))
try fm.removeItem(at: marker)
try fixture.write(to: config)
try fm.linkItem(at: config, to: marker)
precondition(StateFiles.readJSON(config).isEmpty)
try fm.removeItem(at: marker)
try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: config.path)
precondition(StateFiles.readJSON(config).isEmpty)
try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: config.path)
try (fixture + Data(repeating: 32, count: 4096)).write(to: config)
precondition(StateFiles.readJSON(config).isEmpty)
precondition(StateFiles.readJSON(root).isEmpty)
try StateFiles.removeStaleSocket(marker)
print("PASS bounded owner-only state reads, link rejection and conservative failure markers")
