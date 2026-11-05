import Foundation
import CryptoKit

/// Installs only into the SSH user's home directory. Existing working ADB is reused.
struct RemoteADBInstaller {
    let resources: URL
    let workspace: URL
    let host: String
    let controlSocket: String?
    let runRemote: (String,TimeInterval) throws -> (Int32,String)
    let runLocal: (String,[String],TimeInterval) throws -> (Int32,String)
    let log: (String) -> Void
    let setStaging: (String?) -> Void

    func prepare(forceInstall:Bool = false) throws -> String {
        let probe = """
        candidate=$(command -v adb 2>/dev/null || true)
        if [ -n "$candidate" ] && "$candidate" version >/dev/null 2>&1; then
            printf '__ADB__%s\\n' "$candidate"
        elif "$HOME/.local/share/scrcpy_ssh/platform-tools/adb" version >/dev/null 2>&1; then
            printf '__ADB__%s\\n' "$HOME/.local/share/scrcpy_ssh/platform-tools/adb"
        fi
        printf '__OS__%s\\n' "$(uname -s)"
        printf '__ARCH__%s\\n' "$(uname -m)"
        printf '__HOME__%s\\n' "$HOME"
        """
        let result = try runRemote(probe,15)
        guard result.0 == 0 else {throw ClientError.message("无法检查远端环境。\n"+result.1)}
        let lines = result.1.split(whereSeparator:\.isNewline).map(String.init)
        func value(_ key:String)->String? {lines.first(where:{$0.hasPrefix(key)}).map{String($0.dropFirst(key.count))}}
        if !forceInstall,let adb=value("__ADB__"),!adb.isEmpty {log("远端 ADB 已就绪，使用已有安装。\n");return adb}
        guard let os=value("__OS__"),let arch=value("__ARCH__"),let home=value("__HOME__"),home.hasPrefix("/") else {throw ClientError.message("无法识别远端系统。\n"+result.1)}
        let archiveName:String
        if os == "Linux" && ["x86_64","amd64"].contains(arch) {archiveName="platform-tools-linux.zip"}
        else if os == "Darwin" && ["x86_64","arm64"].contains(arch) {archiveName="platform-tools-darwin.zip"}
        else {throw ClientError.message("\(os) \(arch) 尚不支持自动安装 ADB。当前可自动安装 Linux x86_64 和 macOS；其他系统可复用已经安装的 ADB。")}
        let archive = resources.appendingPathComponent(archiveName)
        let manifestData = try Data(contentsOf:resources.appendingPathComponent("manifest.json"))
        guard let manifest=try JSONSerialization.jsonObject(with:manifestData) as? [String:[String:Any]],let expected=manifest[archiveName]?["sha256"] as? String else {throw ClientError.message("ADB 安装资源校验信息缺失。")}
        let checksum=SHA256.hash(data:try Data(contentsOf:archive)).map{String(format:"%02x",$0)}.joined()
        guard checksum==expected else {throw ClientError.message("ADB 安装包校验失败，请重新安装 scrcpy_ssh。")}
        log("远端未安装 ADB，正在自动安装官方工具（无需 sudo）…\n")
        let unpack=workspace.appendingPathComponent("adb-install",isDirectory:true)
        try FileManager.default.createDirectory(at:unpack,withIntermediateDirectories:true)
        let extracted=try runLocal("/usr/bin/ditto",["-x","-k",archive.path,unpack.path],30)
        guard extracted.0==0 else{throw ClientError.message("解压 ADB 安装包失败。\n"+extracted.1)}
        let base=home+"/.local/share/scrcpy_ssh"
        let stage=base+"/.install-"+UUID().uuidString
        setStaging(stage)
        let made=try runRemote("umask 077; mkdir -p "+shellQuote(stage),15)
        guard made.0==0 else{throw ClientError.message("无法创建 ADB 安装目录。\n"+made.1)}
        var options=["-q","-r","-o","BatchMode=yes","-o","StrictHostKeyChecking=yes"]
        if let socket=controlSocket {options += ["-o","ControlPath="+socket,"-o","ControlMaster=no"]}
        let destination=(host.contains(":") ? "[\(host)]":host)+":"+stage+"/"
        options += [unpack.appendingPathComponent("platform-tools").path,destination]
        let copied=try runLocal("/usr/bin/scp",options,120)
        guard copied.0==0 else{throw ClientError.message("上传 ADB 安装包失败，请确认服务器支持 SFTP/SCP。\n"+copied.1)}
        let staged=stage+"/platform-tools",installed=base+"/platform-tools"
        let previous=base+"/platform-tools.previous-"+UUID().uuidString
        let commit="""
        set -e
        chmod 755 \(shellQuote(staged+"/adb"))
        \(shellQuote(staged+"/adb")) version
        if [ -e \(shellQuote(installed)) ]; then mv \(shellQuote(installed)) \(shellQuote(previous)); fi
        mv \(shellQuote(staged)) \(shellQuote(installed))
        rmdir \(shellQuote(stage))
        """
        let committed=try runRemote(commit,20)
        guard committed.0==0 else{throw ClientError.message("ADB 自动安装失败。原有系统 ADB 未修改。\n"+committed.1)}
        setStaging(nil);log("ADB 已安装到服务器用户目录。\n")
        return installed+"/adb"
    }
}
