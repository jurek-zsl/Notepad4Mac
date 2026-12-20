import Darwin
import Foundation

/// Writes a large document as a stream, with the same promises as `FileWriter`: a link stays a link, a read-only file is refused, what belongs to
/// the file (permissions, extended attributes) is kept, and the old file is whole until the new one is.
public enum LargeSaver {
    private static let chunk = 4 * 1_048_576

    /// Returns what the file is now, so that the change is not taken for somebody else's.
    @discardableResult
    public static func save(_ text: LargeText, to url: URL, isCancelled: LargeCancel = { false }, progress: LargeProgress? = nil) throws -> FileIdentity {
        let target = url.resolvingSymlinksInPath(), folder = target.deletingLastPathComponent()
        let old = open(target.path, O_RDONLY | O_CLOEXEC)
        defer { if old >= 0 { close(old) } }
        if old >= 0 || errno != ENOENT {
            guard FileManager.default.isWritableFile(atPath: target.path) else { throw CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: target.path]) }
        }
        let bom: [UInt8] = text.format.bomLength == 3 ? [0xEF, 0xBB, 0xBF] : []
        try checkSpace(in: folder, for: text.count + bom.count)

        var path = Array(folder.appendingPathComponent(".n4m-save-XXXXXX").path.utf8CString)
        let fd = mkstemp(&path)
        guard fd >= 0 else { throw CocoaError(errno == EACCES || errno == EROFS ? .fileWriteNoPermission : .fileWriteUnknown, userInfo: [NSFilePathErrorKey: target.path]) }
        var finished = false
        defer { close(fd); if !finished { unlink(path) } }

        if old >= 0 {
            fcopyfile(old, fd, nil, copyfile_flags_t(COPYFILE_SECURITY | COPYFILE_XATTR))
        } else {
            let mask = umask(0); umask(mask)       // mkstemp makes private files; a new document gets the usual permissions
            fchmod(fd, 0o666 & ~mask)
        }
        let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: chunk, alignment: 16)
        defer { buffer.deallocate() }
        try bom.withUnsafeBytes { try write($0, to: fd) }
        var at = 0
        repeat {
            if isCancelled() { throw CancellationError() }
            let n = min(chunk, text.count - at)
            try text.read(at..<(at + n), into: buffer)
            try write(UnsafeRawBufferPointer(rebasing: buffer[0..<n]), to: fd)
            at += n
            progress?(Double(at) / Double(max(1, text.count)))
        } while at < text.count
        guard fsync(fd) == 0 else { throw LargeFileError.io(errno) }
        guard rename(path, target.path) == 0 else { throw LargeFileError.io(errno) }
        finished = true
        var s = stat()
        guard fstat(fd, &s) == 0 else { throw LargeFileError.io(errno) }
        return FileIdentity(s)
    }

    static func write(_ bytes: UnsafeRawBufferPointer, to fd: Int32) throws {
        var done = 0
        while done < bytes.count {
            let n = Darwin.write(fd, bytes.baseAddress! + done, bytes.count - done)
            if n > 0 { done += n; continue }
            if errno == ENOSPC { throw LargeFileError.noSpace(needed: bytes.count - done) }
            if errno != EINTR { throw LargeFileError.io(errno) }
        }
    }

    /// Says so before writing gigabytes, not after.
    static func checkSpace(in folder: URL, for bytes: Int) throws {
        // `Important` counts what the system would clear for a document the user is saving; it is 0 on volumes that do not know.
        let values = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        let free = max(Int(values?.volumeAvailableCapacityForImportantUsage ?? 0), values?.volumeAvailableCapacity ?? .max)
        if free < bytes { throw LargeFileError.noSpace(needed: bytes) }
    }
}
