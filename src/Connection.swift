import Foundation
import AppKit
import Darwin

final class ConnectionManager {
    var onLog: ((String)->Void)?
    var onState: ((String,Bool)->Void)?
    var onPorts: ((String)->Void)?
    var onFinished: (()->Void)?
    var chooseDevice: (([AndroidDevice])->AndroidDevice?)?
    private var current:SessionContext?
    private let queue = DispatchQueue(label:"scrcpy_ssh.connection")
    var busy:Bool { current != nil }
    func log(_ s:String,_ c:SessionContext) { DispatchQueue.main.async { [weak self] in if self?.current?.id == c.id { self?.onLog?(s) } } }
    func state(_ s:String,_ running:Bool,_ c:SessionContext) { DispatchQueue.main.async { [weak self] in if self?.current?.id == c.id { self?.onState?(s,running) } } }
    func ports(_ s:String,_ c:SessionContext) { DispatchQueue.main.async { [weak self] in if self?.current?.id == c.id { self?.onPorts?(s) } } }
    func connect(_ profile:ServerProfile) {
        current?.cancel()
        do {
            try profile.validate()
            let c = try SessionContext(); current = c; onPorts?("正在读取当前连接端口…"); onState?("正在连接 \(profile.host)…",true)
            queue.async { [weak self] in self?.run(profile,c) }
        } catch { onLog?("\n\(error.localizedDescription)\n"); onState?(error.localizedDescription,false); onFinished?() }
    }
    func disconnect() { current?.cancel();onState?("正在断开…",true) }
    func shutdown() { current?.cancel(all:true) }
    private func environment(_ c:SessionContext) -> [String:String] {
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        env["SSH_ASKPASS_REQUIRE"] = "never"
        return env
    }
    private func baseArgs(_ p:ServerProfile) -> [String] {
        return ["-o","BatchMode=yes","-o","ConnectTimeout=10","-o","ServerAliveInterval=15","-o","ServerAliveCountMax=3","-o","StrictHostKeyChecking=yes"]
    }

    private func process(_ path:String,_ args:[String],_ env:[String:String],_ c:SessionContext,_ output:OutputBuffer,_ stream:Bool=false) throws -> (Process,Pipe) {
        try c.check()
        let p = Process(); p.executableURL = URL(fileURLWithPath:path);p.arguments = args;p.environment = env;p.standardInput = FileHandle.nullDevice
        let pipe = Pipe(); p.standardOutput = pipe;p.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            guard !d.isEmpty else { return }
            output.append(d)
            if stream && path == "/usr/bin/ssh" {
                try? Data(output.text().utf8).write(to:c.directory.appendingPathComponent("ssh-diagnostics.txt"),options:.atomic)
            }
            if stream { self?.log(String(decoding:d,as:UTF8.self),c) }
        }
        try p.run(); c.add(p)
        return (p,pipe)
    }
    private func finishOutput(_ pipe:Pipe,_ buffer:OutputBuffer) {
        pipe.fileHandleForReading.readabilityHandler = nil
        let d = pipe.fileHandleForReading.readDataToEndOfFile(); buffer.append(d)
        try? pipe.fileHandleForReading.close()
    }
    private func short(_ path:String,_ args:[String],_ env:[String:String],_ c:SessionContext,timeout:TimeInterval=15,allowCancelled:Bool=false) throws -> (Int32,String) {
        let b = OutputBuffer(); let (p,pipe) = try process(path,args,env,c,b)
        let deadline = Date().addingTimeInterval(timeout)
        while p.isRunning {
            if (!allowCancelled && c.cancelled) || Date() > deadline {
                p.terminate();Thread.sleep(forTimeInterval:0.15)
                if p.isRunning { kill(p.processIdentifier,SIGKILL) }
                p.waitUntilExit();finishOutput(pipe,b)
                if c.cancelled { throw ClientError.cancelled }
                throw ClientError.message("操作超时。请检查 SSH 网络或服务器状态。\n"+b.text())
            }
            Thread.sleep(forTimeInterval:0.05)
        }
        p.waitUntilExit();finishOutput(pipe,b)
        return (p.terminationStatus,b.text())
    }
    private func remote(_ p:ServerProfile,_ c:SessionContext,_ command:String,timeout:TimeInterval=15) throws -> (Int32,String) {
        return try short("/usr/bin/ssh",baseArgs(p)+["-S",c.socket,"-o","ControlMaster=no","-o","BatchMode=yes",p.target,command],environment(c),c,timeout:timeout)
    }
    private func run(_ p:ServerProfile,_ c:SessionContext) {
        var mirror:Process?;var master:Process?;var masterPipe:Pipe?;var remotePort:Int?
        var remoteADB:String?;var staging:String?
        let adbPort = 5037
        let masterOutput = OutputBuffer()
        var finalStatus = "已断开"
        defer {
            // Remove only this session's own forwarding rule before closing its SSH connection.
            if let m = mirror, m.isRunning { m.terminate();m.waitUntilExit() }
            var cleanupCommands:[String] = []
            if let port=remotePort,let adb=remoteADB {cleanupCommands.append(shellQuote(adb)+" -P \(adbPort) forward --remove tcp:\(port) >/dev/null 2>&1 || true")}
            if let path=staging {cleanupCommands.append("rm -rf -- "+shellQuote(path))}
            if !cleanupCommands.isEmpty,let m=master,m.isRunning {
                let cleanup = Process();cleanup.executableURL = URL(fileURLWithPath:"/usr/bin/ssh")
                cleanup.arguments = baseArgs(p)+["-S",c.socket,"-o","BatchMode=yes","-o","ControlMaster=no",p.target,cleanupCommands.joined(separator:"; ")]
                cleanup.standardInput = FileHandle.nullDevice;cleanup.standardOutput = FileHandle.nullDevice;cleanup.standardError = FileHandle.nullDevice
                try? cleanup.run()
                let until = Date().addingTimeInterval(2)
                while cleanup.isRunning && Date() < until { Thread.sleep(forTimeInterval:0.05) }
                if cleanup.isRunning { cleanup.terminate() }
            }
            if let m = master {
                if m.isRunning { m.terminate() }
                let until = Date().addingTimeInterval(2)
                while m.isRunning && Date() < until { Thread.sleep(forTimeInterval:0.05) }
                if m.isRunning { kill(m.processIdentifier,SIGKILL) };m.waitUntilExit()
            }
            if let pipe = masterPipe { finishOutput(pipe,masterOutput) }
            try? FileManager.default.removeItem(at:c.directory)
            DispatchQueue.main.async { [weak self] in
                guard self?.current?.id == c.id else { return }
                self?.current = nil;self?.onPorts?("未连接；连接后显示当前端口，历史端口可在日志中查看。");self?.onState?(finalStatus,false);self?.onFinished?()
            }
        }
        do {
            guard let scrcpy = binary("scrcpy"),binary("adb") != nil else { throw ClientError.message("找不到本机 scrcpy 或 adb。请先通过 Homebrew 安装：brew install scrcpy android-platform-tools") }
            var sshEndpoint = p.target + "（按系统 SSH 配置）"
            if let config = try? short("/usr/bin/ssh",["-G",p.target],environment(c),c,timeout:5),config.0 == 0 {
                let lines=config.1.split(whereSeparator:\.isNewline).map(String.init)
                let hostname=lines.first(where:{$0.hasPrefix("hostname ")}).map{String($0.dropFirst(9))}
                let port=lines.first(where:{$0.hasPrefix("port ")}).map{String($0.dropFirst(5))}
                if let h=hostname,let port=port {sshEndpoint=(h.contains(":") ? "[\(h)]":h)+":"+port}
            }
            ports("SSH：\(sshEndpoint)\nADB / 投屏：等待自动分配",c)
            log("使用系统 SSH 配置连接 \(p.target)\n",c)
            let args = baseArgs(p)+["-nNT","-M","-S",c.socket,"-o","ControlPersist=no",p.target]
            let pair = try process("/usr/bin/ssh",args,environment(c),c,masterOutput,true)
            master = pair.0;masterPipe = pair.1
            c.lock.lock();c.master = pair.0;c.lock.unlock()
            let deadline = Date().addingTimeInterval(180)
            var ready = false
            while Date() < deadline {
                try c.check()
                guard pair.0.isRunning else { throw ClientError.message("SSH 免密连接失败。请先在 Mac 终端确认 ssh \(p.host) 可以直接登录，并完成主机指纹确认。\n"+masterOutput.text()) }
                if FileManager.default.fileExists(atPath:c.socket) {
                    let check = try short("/usr/bin/ssh",["-S",c.socket,"-O","check",p.target],environment(c),c,timeout:2)
                    if check.0 == 0 { ready = true;break }
                }
                Thread.sleep(forTimeInterval:0.15)
            }
            guard ready else { throw ClientError.message("等待 SSH 登录超时。") }
            c.lock.lock();c.masterReady = true;c.lock.unlock()
            state("SSH 已连接，正在自动准备 ADB…",true,c)
            let installer=RemoteADBInstaller(
                resources:Bundle.main.resourceURL!.appendingPathComponent("adb"),workspace:c.directory,
                host:p.target,controlSocket:c.socket,
                runRemote:{command,timeout in try self.remote(p,c,command,timeout:timeout)},
                runLocal:{path,args,timeout in try self.short(path,args,self.environment(c),c,timeout:timeout)},
                log:{self.log($0,c)},setStaging:{staging=$0})
            let remoteExecutable=try installer.prepare();remoteADB=remoteExecutable
            let adbCommand=shellQuote(remoteExecutable)+" -P \(adbPort)"
            let started=try remote(p,c,adbCommand+" start-server",timeout:20)
            guard started.0==0 else{throw ClientError.message("远端 ADB 启动失败。\n"+started.1)}
            log("ADB 已启动，正在检测安卓设备…\n",c)
            let found=try remote(p,c,adbCommand+" devices -l")
            guard found.0==0 else{throw ClientError.message("读取远端安卓设备失败。\n"+found.1)}
            let devices:[AndroidDevice] = found.1.split(whereSeparator:\.isNewline).compactMap { line in
                let fields = line.split(whereSeparator:\.isWhitespace).map(String.init)
                guard fields.count >= 2,fields[1] == "device" else { return nil }
                return AndroidDevice(serial:fields[0],model:fields.first(where:{$0.hasPrefix("model:")}).map{String($0.dropFirst(6)).replacingOccurrences(of:"_",with:" ")} ?? "Android")
            }
            guard !devices.isEmpty else {throw ClientError.message("没有发现可用的安卓设备。请检查 USB 连接、设备上的 USB 调试授权，以及服务器账号的 USB 访问权限。\n"+found.1)}
            let device:AndroidDevice
            if !p.serial.isEmpty {
                guard let d = devices.first(where:{$0.serial==p.serial}) else { throw ClientError.message("指定设备 \(p.serial) 未连接。") };device = d
            } else if devices.count == 1 { device = devices[0] }
            else {
                var chosen:AndroidDevice?
                DispatchQueue.main.sync { [weak self] in if !c.cancelled { chosen = self?.chooseDevice?(devices) } }
                guard let d = chosen else { throw ClientError.cancelled };device = d
            }
            try c.check();log("设备：\(device.model) · \(device.serial)\n",c)
            // ADB reserves the remote port atomically; scrcpy replaces this session's placeholder.
            let reserved=try remote(p,c,adbCommand+" -s "+shellQuote(device.serial)+" forward tcp:0 localabstract:scrcpy_ssh_reserved_"+c.id.uuidString.replacingOccurrences(of:"-",with:""))
            guard reserved.0==0,let rp=reserved.1.split(whereSeparator:\.isNewline).last.flatMap({Int($0.trimmingCharacters(in:.whitespaces))}),(1024...65535).contains(rp) else {throw ClientError.message("远端无法自动分配投屏端口。\n"+reserved.1)}
            remotePort=rp
            let localADB=try freeLocalPort();var localVideo=try freeLocalPort()
            while localVideo==localADB {localVideo=try freeLocalPort()}
            let forwarded=try short("/usr/bin/ssh",baseArgs(p)+["-S",c.socket,"-O","forward","-o","ExitOnForwardFailure=yes","-L","127.0.0.1:\(localADB):127.0.0.1:\(adbPort)","-L","127.0.0.1:\(localVideo):127.0.0.1:\(rp)",p.target],environment(c),c)
            guard forwarded.0==0 else{throw ClientError.message("无法建立 SSH 转发。\n"+forwarded.1)}
            let portDetails="SSH：\(sshEndpoint)\nADB：本机 127.0.0.1:\(localADB) → 远端 127.0.0.1:\(adbPort)\n投屏：本机 127.0.0.1:\(localVideo) → 远端 127.0.0.1:\(rp)"
            ports(portDetails,c);log(portDetails+"\nSSH 隧道已就绪，正在打开投屏…\n",c)
            var env=environment(c);env["ADB_SERVER_SOCKET"]="tcp:127.0.0.1:\(localADB)"

            func runMirror(_ extraOptions:[String], maxSizeOverride:Int? = nil) throws -> (Int32,String,TimeInterval) {
                var options = ["--serial",device.serial,"--force-adb-forward","--port=\(rp)","--tunnel-port=\(localVideo)","--video-bit-rate=\(p.bitrate)M","--window-title=scrcpy_ssh · \(p.name) · \(device.model)"]
                let effectiveSize = maxSizeOverride ?? p.maxSize
                if effectiveSize > 0 { options.append("--max-size=\(effectiveSize)") }
                if !p.audio { options.append("--no-audio") }
                options.append(contentsOf:extraOptions)
                let startedAt = Date()
                let videoOutput = OutputBuffer()
                let video = try process(scrcpy,options,env,c,videoOutput,true);mirror = video.0
                state("已连接 · \(device.model)",true,c)
                while video.0.isRunning {
                    if c.cancelled { video.0.terminate();break }
                    if !pair.0.isRunning { video.0.terminate();throw ClientError.message("SSH 连接已中断，请重新连接。") }
                    Thread.sleep(forTimeInterval:0.15)
                }
                video.0.waitUntilExit();finishOutput(video.1,videoOutput)
                return (video.0.terminationStatus,videoOutput.text(),Date().timeIntervalSince(startedAt))
            }

            func isCodecStartFailure(_ status:Int32,_ out:String,_ elapsed:TimeInterval) -> Bool {
                return status != 0 && !c.cancelled && elapsed < 20 && (out.contains("MediaCodec$CodecException") || out.contains("Capture/encoding error") || out.contains("Encoder '"))
            }

            func rebindPlaceholder() throws {
                let target = "localabstract:scrcpy_ssh_reserved_"+c.id.uuidString.replacingOccurrences(of:"-",with:"")
                _ = try? remote(p,c,adbCommand+" -s "+shellQuote(device.serial)+" forward tcp:\(rp) "+target,timeout:10)
            }

            func reclaimBackgroundVideoCodecs() {
                let deviceScript = """
                am kill-all >/dev/null 2>&1 || true; \
                pkill -f 'com.genymobile.scrcpy.Server 1.19-ws' >/dev/null 2>&1 || true; \
                fg=$(dumpsys window 2>/dev/null | sed -n 's/.*mCurrentFocus=Window{[^ ]* [^ ]* \\([^\\/ }]*\\).*/\\1/p' | head -n 1); \
                pids=$(dumpsys media.resource_manager 2>/dev/null | awk '/^    Pid:/ {pid=$2} /video-codec/ && pid {print pid}' | sort -u); \
                for pid in $pids; do \
                  line=$(ps -A -o PID,USER,NAME 2>/dev/null | awk -v p="$pid" '$1==p {print $2" "$3}'); \
                  user=${line%% *}; pkg=${line#* }; \
                  case "$user" in u0_a*) \
                    if [ -n "$pkg" ] && [ "$pkg" != "$fg" ]; then am force-stop "$pkg" >/dev/null 2>&1 || true; fi ;; \
                  esac; \
                done
                """
                _ = try? remote(p,c,adbCommand+" -s "+shellQuote(device.serial)+" shell "+shellQuote(deviceScript),timeout:12)
            }

            var (status,output,elapsed) = try runMirror([])
            if isCodecStartFailure(status,output,elapsed) {
                log("\n检测到安卓设备硬件视频编码器资源繁忙（MediaCodec start failed），正在释放后台空闲编解码器并自动重试…\n",c)
                reclaimBackgroundVideoCodecs()
                Thread.sleep(forTimeInterval:0.8)
                try rebindPlaceholder()
                (status,output,elapsed) = try runMirror([])
            }
            if isCodecStartFailure(status,output,elapsed) {
                let swSize = (p.maxSize == 0 || p.maxSize > 1200) ? 1200 : p.maxSize
                log("\n硬件编码器仍不可用，自动切换安卓内置软件编码器（c2.android.avc.encoder）连接…\n",c)
                try rebindPlaceholder()
                (status,output,elapsed) = try runMirror(["--video-encoder=c2.android.avc.encoder","--max-fps=30"], maxSizeOverride:swSize)
                if isCodecStartFailure(status,output,elapsed) {
                    log("\n尝试兼容软件编码器（OMX.google.h264.encoder）连接…\n",c)
                    try rebindPlaceholder()
                    (status,output,elapsed) = try runMirror(["--video-encoder=OMX.google.h264.encoder","--max-fps=30"], maxSizeOverride:swSize)
                }
            }
            if status != 0 && !c.cancelled { throw ClientError.message("投屏已停止，请查看连接日志。\n"+output.suffix(2500)) }
            log("会话已结束，正在清理 SSH 隧道。\n",c)
        } catch {
            if c.cancelled { finalStatus = "已断开" }
            else if case ClientError.cancelled = error { finalStatus = "连接已取消";log("连接已取消。\n",c) }
            else { finalStatus = "连接失败，请查看日志";log("\n"+error.localizedDescription+"\n",c);state("连接未完成，请查看下方日志",true,c) }
        }
    }
}
