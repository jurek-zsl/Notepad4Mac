import Darwin
import Foundation

public enum LargeFileError: Error, Equatable {
    /// The file is shorter than it was when it was opened.
    case truncated
    case io(Int32)
    case notRegular
    /// The file is not what was opened any more, so an edit made to what is on screen has nothing to apply to.
    case sourceChanged
    case tooManyMatches(Int)
    case noSpace(needed: Int)
    /// The text has characters the file's encoding lacks.
    case unencodable(TextEncoding)
}

public typealias LargeCancel = @Sendable () -> Bool
/// 0 to 1.
public typealias LargeProgress = @Sendable (Double) -> Void

/// Which file this is and whether it has been written to.
public struct FileIdentity: Equatable, Sendable {
    var device: Int32, inode: UInt64
    public var size: Int
    var seconds: Int, nanoseconds: Int

    init(_ s: stat) {
        device = s.st_dev; inode = s.st_ino; size = Int(s.st_size)
        seconds = s.st_mtimespec.tv_sec; nanoseconds = s.st_mtimespec.tv_nsec
    }

    /// nil if there is nothing there. Symbolic links are followed.
    public init?(url: URL) {
        var s = stat()
        guard stat(url.path, &s) == 0 else { return nil }
        self.init(s)
    }
}

/// An open file that is read a part at a time, from any thread. Not memory mapped: when another program shortens a mapped file, touching the
/// missing part kills the app, while a read just comes back short (and throws `truncated` here).
public final class FileBytes: @unchecked Sendable {   // nothing in it changes after `init`
    public let size: Int
    public let identity: FileIdentity
    let descriptor: Int32
    /// The end of the file as it was when it was opened.
    private let tail: [UInt8]

    public convenience init(url: URL) throws {
        let fd = open(url.path, O_RDONLY | O_CLOEXEC)
        guard fd >= 0 else { throw CocoaError(errno == EACCES ? .fileReadNoPermission : errno == ENOENT ? .fileReadNoSuchFile : .fileReadUnknown, userInfo: [NSFilePathErrorKey: url.path]) }
        try self.init(adopting: fd)
    }

    init(adopting fd: Int32) throws {
        var s = stat()
        guard fstat(fd, &s) == 0, s.st_mode & S_IFMT == S_IFREG else { close(fd); throw LargeFileError.notRegular }
        descriptor = fd
        identity = FileIdentity(s)
        size = Int(s.st_size)
        let length = min(4096, size)
        var last = [UInt8](repeating: 0, count: length)
        tail = pread(fd, &last, length, off_t(size - length)) == length ? last : []
    }

    deinit { close(descriptor) }

    public func read(at offset: Int, into buffer: UnsafeMutableRawBufferPointer) throws {
        var done = 0
        while done < buffer.count {
            let n = pread(descriptor, buffer.baseAddress! + done, buffer.count - done, off_t(offset + done))
            if n > 0 { done += n; continue }
            if n == 0 { throw LargeFileError.truncated }
            if errno != EINTR { throw LargeFileError.io(errno) }
        }
    }

    public func read(at offset: Int, count: Int) throws -> [UInt8] {
        try [UInt8](unsafeUninitializedCapacity: count) { buffer, filled in
            try read(at: offset, into: UnsafeMutableRawBufferPointer(buffer))
            filled = count
        }
    }

    /// The open file as it is on disk now.
    func currentIdentity() -> FileIdentity? {
        var s = stat()
        return fstat(descriptor, &s) == 0 ? FileIdentity(s) : nil
    }

    /// A private copy of the open file: a clone, which takes no time and no space, or a real copy where the file system cannot do that.
    func copy(to url: URL, isCancelled: LargeCancel, progress: LargeProgress?) throws -> FileBytes {
        if fclonefileat(descriptor, AT_FDCWD, url.path, UInt32(CLONE_NOOWNERCOPY)) == 0 {
            chflags(url.path, 0)              // the copy of a locked file would be locked too, and could never be deleted
            chmod(url.path, 0o600)
            return try FileBytes(url: url)
        }
        try LargeSaver.checkSpace(in: url.deletingLastPathComponent(), for: size)
        let out = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard out >= 0 else { throw LargeFileError.io(errno) }
        defer { close(out) }
        let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: 4 * 1_048_576, alignment: 16)
        defer { buffer.deallocate() }
        var at = 0
        while at < size {
            if isCancelled() { throw CancellationError() }
            let part = UnsafeMutableRawBufferPointer(rebasing: buffer[0..<min(buffer.count, size - at)])
            try read(at: at, into: part)
            try LargeSaver.write(UnsafeRawBufferPointer(part), to: out)
            at += part.count
            progress?(Double(at) / Double(size))
        }
        return try FileBytes(url: url)
    }

    /// Marks the file as in use by this copy of the app. False if another one has it.
    func lock() -> Bool { flock(descriptor, LOCK_EX | LOCK_NB) == 0 }
    func unlock() { flock(descriptor, LOCK_UN) }

    /// True when this is `old` with something added at its end, as a log that is being written to. (Only the last bytes of the former content
    /// are compared; a program that changes the middle of a file and makes it longer, but leaves those alone, is not noticed.)
    public func isAppended(since old: FileBytes) -> Bool {
        guard identity.device == old.identity.device, identity.inode == old.identity.inode, size > old.size, !old.tail.isEmpty else { return false }
        return (try? read(at: old.size - old.tail.count, count: old.tail.count)) == old.tail
    }
}
