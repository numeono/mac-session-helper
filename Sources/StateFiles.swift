import Foundation
import Darwin

// File modes limit accidental disclosure across accounts. They cannot
// protect against arbitrary code with the owner's own file permissions.
enum StateFiles {
    static func hasMarker(_ file: URL) -> Bool {
        var attributes = stat()
        return lstat(file.path, &attributes) == 0 || errno != ENOENT
    }

    static func removeMarker(_ file: URL) throws {
        guard unlink(file.path) == 0 || errno == ENOENT else { throw SessionError.settings }
    }

    static func privateFile(_ fd: Int32) -> Bool {
        var info = stat()
        return fstat(fd, &info) == 0 && info.st_uid == getuid()
            && info.st_mode & S_IFMT == S_IFREG && info.st_mode & 0o077 == 0 && info.st_nlink == 1
    }

    static func readJSON(_ file: URL) -> [String: Any] {
        let fd = open(file.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { return [:] }
        defer { close(fd) }
        var info = stat()
        guard privateFile(fd), fstat(fd, &info) == 0, info.st_size > 0, info.st_size <= 4096 else { return [:] }
        var bytes = [UInt8](repeating: 0, count: Int(info.st_size))
        guard read(fd, &bytes, bytes.count) == bytes.count,
              let object = try? JSONSerialization.jsonObject(with: Data(bytes)) as? [String: Any]
        else { return [:] }
        return object
    }

    static func removeStaleSocket(_ file: URL) throws {
        var info = stat()
        if lstat(file.path, &info) != 0 {
            guard errno == ENOENT else { throw SessionError.unsafeSession }
            return
        }
        guard info.st_mode & S_IFMT == S_IFSOCK, info.st_uid == getuid(),
              info.st_mode & 0o077 == 0, unlink(file.path) == 0 else { throw SessionError.unsafeSession }
    }
}
