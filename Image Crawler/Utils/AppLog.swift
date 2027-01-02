//
//  AppLog.swift
//  Image Crawler
//
//  Writes the app's activity log and crash reports into an "Image Crawler"
//  folder of the app's Documents directory, which the Files app shows under
//  On My iPhone so the files can be read and copied off the device.
//

import Foundation
import Darwin

/// The file descriptors and buffers the crash signal handler writes through.
/// They are globals because a signal handler must not allocate or take locks.
private var crashLogDescriptor: Int32 = -1
private let crashSlotLength = 96
private let crashSlotCount = 32
private let crashFrameCount = 64
private let crashRecentCapacity = 8192
private var crashSignalSlots: UnsafeMutablePointer<CChar>?
private var crashFrames: UnsafeMutablePointer<UnsafeMutableRawPointer?>?
private var crashRecentBuffer: UnsafeMutablePointer<UInt8>?
private var crashRecentLength = 0

/// Catches the fatal signals a crash ends in (Swift runtime traps raise
/// SIGTRAP, SIGILL or SIGABRT; bad memory access raises SIGSEGV) and writes
/// the signal, the last activity lines and a backtrace where they can be read
/// once the app is opened again.
private let appCrashSignalHandler: @convention(c) (Int32) -> Void = { sig in
    let fd = crashLogDescriptor
    if fd >= 0 {
        if let slots = crashSignalSlots, sig >= 0, Int(sig) < crashSlotCount {
            let slot = slots.advanced(by: Int(sig) * crashSlotLength)
            _ = write(fd, slot, strlen(slot))
        }
        if let recent = crashRecentBuffer, crashRecentLength > 0 {
            _ = write(fd, recent, crashRecentLength)
        }
        if let frames = crashFrames {
            let count = backtrace(frames, Int32(crashFrameCount))
            backtrace_symbols_fd(frames, count, fd)
        }
        fsync(fd)
    }
    signal(sig, SIG_DFL)
    raise(sig)
}

enum AppLog {
    static let folderName = "Image Crawler"
    static let logFileName = "app.log"

    private static let queue = DispatchQueue(label: "com.batmanut801.ImageCrawler.applog")
    private static let maxLogBytes = 1_000_000
    private static let recentLineLimit = 60

    private static var started = false
    private static var logHandle: FileHandle?
    private static var recentLines: [String] = []
    private static var handlersInstalled = false

    /// The folder the logs and crash reports are kept in.
    static var folderURL: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent(folderName, isDirectory: true)
    }

    static var logFileURL: URL {
        folderURL.appendingPathComponent(logFileName)
    }

    private static var pendingCrashURL: URL {
        folderURL.appendingPathComponent("crash-pending.log")
    }

    /// Creates the log folder, files any crash report left by the last run
    /// under a dated name, and starts catching crashes. Call once at launch.
    static func start() {
        queue.sync {
            guard !started else { return }
            let fileManager = FileManager.default
            try? fileManager.createDirectory(at: folderURL, withIntermediateDirectories: true)
            archivePendingCrash()
            rotateLogIfNeeded()
            resetCrashFile()
            started = true
            appendLine("\(timestamp()) App started — Image Crawler \(versionText()), iOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        }
        installCrashHandlers()
    }

    /// Adds a line to the activity log. Safe to call from any thread.
    static func log(_ message: String) {
        let line = "\(timestamp()) \(message)"
        queue.async {
            guard started, logHandle != nil else { return }
            appendLine(line)
        }
    }

    // MARK: - Files

    private static func appendLine(_ line: String) {
        let text = line + "\n"
        if let data = text.data(using: .utf8), let handle = logHandle {
            try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        }
        rememberForCrash(text)
    }

    /// Moves a crash report left by the last run into its own dated file so
    /// the next crash starts a fresh one.
    private static func archivePendingCrash() {
        let fileManager = FileManager.default
        let pending = pendingCrashURL
        guard fileManager.fileExists(atPath: pending.path),
              let attributes = try? fileManager.attributesOfItem(atPath: pending.path),
              let size = attributes[.size] as? NSNumber, size.intValue > 0 else {
            try? fileManager.removeItem(at: pending)
            return
        }
        let modified = (attributes[.modificationDate] as? Date) ?? Date()
        let destination = folderURL.appendingPathComponent("crash-\(fileStamp(modified)).log")
        try? fileManager.removeItem(at: destination)
        do {
            try fileManager.moveItem(at: pending, to: destination)
        } catch {
            try? fileManager.removeItem(at: pending)
        }
    }

    private static func rotateLogIfNeeded() {
        let fileManager = FileManager.default
        if let attributes = try? fileManager.attributesOfItem(atPath: logFileURL.path),
           let size = attributes[.size] as? NSNumber, size.intValue > maxLogBytes {
            try? fileManager.removeItem(at: logFileURL)
        }
        fileManager.createFile(atPath: logFileURL.path, contents: nil)
        logHandle = try? FileHandle(forWritingTo: logFileURL)
    }

    /// Opens an empty crash file for this run; a crash fills it in, and the
    /// next launch moves it to a dated name.
    private static func resetCrashFile() {
        if crashLogDescriptor >= 0 {
            close(crashLogDescriptor)
            crashLogDescriptor = -1
        }
        let fd = open(pendingCrashURL.path, O_CREAT | O_WRONLY | O_TRUNC, 0o644)
        crashLogDescriptor = fd
    }

    private static func rememberForCrash(_ text: String) {
        recentLines.append(text)
        if recentLines.count > recentLineLimit {
            recentLines.removeFirst(recentLines.count - recentLineLimit)
        }
        let joined = recentLines.joined()
        var bytes = Array(joined.utf8)
        if bytes.count > crashRecentCapacity {
            bytes = Array(bytes.suffix(crashRecentCapacity))
        }
        guard let buffer = crashRecentBuffer, !bytes.isEmpty else {
            crashRecentLength = 0
            return
        }
        bytes.withUnsafeBufferPointer { source in
            guard let base = source.baseAddress else { return }
            buffer.update(from: base, count: bytes.count)
        }
        crashRecentLength = bytes.count
    }

    // MARK: - Crash handling

    private static func installCrashHandlers() {
        guard !handlersInstalled else { return }
        handlersInstalled = true
        prepareCrashBuffers()
        NSSetUncaughtExceptionHandler { exception in
            AppLog.recordUncaughtException(exception)
        }
        for sig in [SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGFPE] {
            signal(sig, appCrashSignalHandler)
        }
    }

    private static func prepareCrashBuffers() {
        if crashSignalSlots == nil {
            crashSignalSlots = UnsafeMutablePointer<CChar>.allocate(capacity: crashSlotCount * crashSlotLength)
            crashSignalSlots?.initialize(repeating: 0, count: crashSlotCount * crashSlotLength)
        }
        if crashFrames == nil {
            crashFrames = UnsafeMutablePointer<UnsafeMutableRawPointer?>.allocate(capacity: crashFrameCount)
        }
        if crashRecentBuffer == nil {
            crashRecentBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: crashRecentCapacity)
        }
        let messages: [(Int32, String)] = [
            (SIGABRT, "Crash: SIGABRT (abort)\n"),
            (SIGSEGV, "Crash: SIGSEGV (bad memory access)\n"),
            (SIGBUS, "Crash: SIGBUS (bus error)\n"),
            (SIGILL, "Crash: SIGILL (illegal instruction)\n"),
            (SIGTRAP, "Crash: SIGTRAP (trap)\n"),
            (SIGFPE, "Crash: SIGFPE (arithmetic error)\n")
        ]
        guard let slots = crashSignalSlots else { return }
        for (sig, message) in messages {
            let index = Int(sig)
            guard index >= 0, index < crashSlotCount else { continue }
            let slot = slots.advanced(by: index * crashSlotLength)
            let chars = Array(message.utf8CString)
            let count = min(chars.count, crashSlotLength)
            chars.withUnsafeBufferPointer { source in
                guard let base = source.baseAddress else { return }
                slot.update(from: base, count: count)
            }
        }
    }

    /// Records an Objective-C exception before the process aborts.
    fileprivate static func recordUncaughtException(_ exception: NSException) {
        var lines: [String] = []
        lines.append("Crash: uncaught exception \(exception.name.rawValue)")
        if let reason = exception.reason {
            lines.append("Reason: \(reason)")
        }
        lines.append("Last activity:")
        lines.append(contentsOf: recentLines)
        lines.append("Call stack:")
        lines.append(contentsOf: exception.callStackSymbols)
        writeCrashReport(lines.joined(separator: "\n") + "\n")
    }

    private static func writeCrashReport(_ text: String) {
        let fd = crashLogDescriptor
        guard fd >= 0, let data = text.data(using: .utf8) else { return }
        data.withUnsafeBytes { raw in
            if let base = raw.baseAddress {
                _ = write(fd, base, raw.count)
            }
        }
        fsync(fd)
    }

    // MARK: - Formatting

    private static let timestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return formatter
    }()

    private static let fileStampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return formatter
    }()

    private static func timestamp() -> String {
        timestampFormatter.string(from: Date())
    }

    private static func fileStamp(_ date: Date) -> String {
        fileStampFormatter.string(from: date)
    }

    private static func versionText() -> String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}
