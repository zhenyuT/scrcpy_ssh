import Foundation
import AppKit
import Darwin

struct ServerProfile: Codable {
    var id = UUID().uuidString
    var name = "新服务器"
    var host = ""
    var serial = ""
    var maxSize = 1600
    var bitrate = 8
    var audio = true
    var target: String { host }
    func validate() throws {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._:-")
        guard !host.isEmpty, !host.hasPrefix("-"), host.unicodeScalars.allSatisfy({allowed.contains($0)}) else { throw ClientError.message("请输入有效的服务器 IP 或主机名。") }
        guard [800,1200,1600,1920,2560,0].contains(maxSize), (1...50).contains(bitrate) else { throw ClientError.message("投屏参数不正确。") }
    }
}
struct Settings: Codable {
    var profiles: [ServerProfile]
    var selectedID: String
    var autoConnect = true
    static func initial() -> Settings {
        var p = ServerProfile(); p.name = "安卓设备 · 116"; p.host = "192.168.92.116"
        return Settings(profiles:[p],selectedID:p.id)
    }
}
final class ProfileStore {
    let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/scrcpy_ssh",isDirectory:true)
    var settings: Settings
    var file: URL { directory.appendingPathComponent("servers.json") }
    init() {
        settings = .initial()
        try? FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        if let d = try? Data(contentsOf:file), let v = try? JSONDecoder().decode(Settings.self,from:d), !v.profiles.isEmpty { settings = v }
    }
    func save() throws {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted,.sortedKeys]
        try e.encode(settings).write(to:file,options:.atomic)
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:file.path)
    }
}
enum ClientError: LocalizedError {
    case message(String), cancelled
    var errorDescription: String? { switch self { case .message(let s): return s; case .cancelled: return "连接已取消" } }
}
struct AndroidDevice { var serial:String; var model:String }
func binary(_ name:String) -> String? {
    let paths = ["/opt/homebrew/bin","/usr/local/bin","/usr/bin"] + (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator:":").map(String.init)
    return paths.map { $0 + "/" + name }.first { FileManager.default.isExecutableFile(atPath:$0) }
}
func shellQuote(_ s:String) -> String { "'" + s.replacingOccurrences(of:"'",with:"'\"'\"'") + "'" }
func freeLocalPort() throws -> Int {
    let fd = socket(AF_INET,SOCK_STREAM,0)
    guard fd >= 0 else { throw ClientError.message("无法创建本地端口。") }; defer { close(fd) }
    var a = sockaddr_in(); a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size); a.sin_family = sa_family_t(AF_INET); a.sin_port = 0; a.sin_addr.s_addr = inet_addr("127.0.0.1")
    let r = withUnsafePointer(to:&a) { p in p.withMemoryRebound(to:sockaddr.self,capacity:1) { Darwin.bind(fd,$0,socklen_t(MemoryLayout<sockaddr_in>.size)) } }
    guard r == 0 else { throw ClientError.message("无法分配本地端口。") }
    var length = socklen_t(MemoryLayout<sockaddr_in>.size)
    let g = withUnsafeMutablePointer(to:&a) { p in p.withMemoryRebound(to:sockaddr.self,capacity:1) { getsockname(fd,$0,&length) } }
    guard g == 0 else { throw ClientError.message("读取本地端口失败。") }
    return Int(UInt16(bigEndian:a.sin_port))
}
final class OutputBuffer {
    private let lock = NSLock(); private var data = Data()
    func append(_ d:Data) { lock.lock(); data.append(d); if data.count > 256_000 { data.removeFirst(data.count-256_000) }; lock.unlock() }
    func text() -> String { lock.lock(); defer{lock.unlock()}; return String(decoding:data,as:UTF8.self) }
}
final class SessionContext {
    let id = UUID(); let lock = NSLock(); private var stopped = false
    var master: Process?; var masterReady = false; var processes:[Process] = []
    let directory: URL
    var socket: String { directory.appendingPathComponent("ctl").path }
    init() throws {
        directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/scrcpy_ssh/s-"+UUID().uuidString.prefix(8))
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
    }
    var cancelled:Bool { lock.lock();defer{lock.unlock()};return stopped }
    func check() throws { if cancelled { throw ClientError.cancelled } }
    func add(_ p:Process) { lock.lock();processes.append(p);lock.unlock() }
    func cancel(all:Bool = false) {
        lock.lock(); stopped = true; let ps = processes; let keep = all ? nil : (masterReady ? master : nil); lock.unlock()
        for p in ps where p !== keep { if p.isRunning { p.terminate() } }
    }
}
