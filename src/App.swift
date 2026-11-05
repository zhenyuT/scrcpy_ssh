import AppKit
import Foundation
import Darwin

final class AppDelegate: NSObject, NSApplicationDelegate, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    let store = ProfileStore();let manager = ConnectionManager()
    var window:NSWindow!;let table = NSTableView()
    var selectedID = "";var loading = false;var quitting = false
    let name = NSTextField();let host = NSTextField();let serial = NSTextField()
    let size = NSPopUpButton();let bitrate = NSPopUpButton()
    let audio = NSButton(checkboxWithTitle:"转发设备声音",target:nil,action:nil)
    let autoConnect = NSButton(checkboxWithTitle:"打开应用时自动连接上次服务器",target:nil,action:nil)
    let status = NSTextField(labelWithString:"未连接")
    let detail = NSTextField(labelWithString:"选择服务器，开始操作安卓设备")
    let portsInfo = NSTextField(labelWithString:"连接后显示当前端口")
    let connectButton = NSButton(title:"连接设备",target:nil,action:nil)
    let stopButton = NSButton(title:"断开",target:nil,action:nil)
    let logView = NSTextView()
    func applicationDidFinishLaunching(_ notification:Notification) {
        NSApp.setActivationPolicy(.regular);buildMenu();buildWindow()
        manager.onLog = { [weak self] in self?.appendLog($0) }
        manager.onPorts = { [weak self] in self?.portsInfo.stringValue = $0 }
        manager.onState = { [weak self] s,busy in
            guard let self = self else{return}
            self.status.stringValue = s;self.stopButton.isEnabled = busy;self.connectButton.isEnabled = !busy
            self.status.textColor = s.contains("失败") ? .systemOrange : (busy ? .systemTeal : .secondaryLabelColor)
        }
        manager.onFinished = { [weak self] in
            guard let self = self else{return}
            self.connectButton.isEnabled = true;self.stopButton.isEnabled = false
            if self.quitting { NSApp.reply(toApplicationShouldTerminate:true) }
        }
        manager.chooseDevice = { [weak self] devices in self?.pickDevice(devices) }
        selectedID = store.settings.selectedID
        if !store.settings.profiles.contains(where:{$0.id==selectedID}) {selectedID = store.settings.profiles[0].id}
        refreshList(selectedID);window.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true)
        appendLog("scrcpy_ssh · SSH 安卓投屏\n关闭投屏窗口会自动结束本次 SSH 隧道。\n")
        if store.settings.autoConnect { DispatchQueue.main.asyncAfter(deadline:.now()+0.7) { [weak self] in self?.connect() } }
    }
    func buildMenu() {
        let main = NSMenu();let appItem = NSMenuItem();let appMenu = NSMenu()
        let about = NSMenuItem(title:"关于 scrcpy_ssh",action:#selector(showAbout),keyEquivalent:"");about.target = self;appMenu.addItem(about)
        appMenu.addItem(.separator());appMenu.addItem(withTitle:"隐藏 scrcpy_ssh",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        appMenu.addItem(.separator());appMenu.addItem(withTitle:"退出 scrcpy_ssh",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        appItem.submenu = appMenu;main.addItem(appItem)
        let editItem = NSMenuItem();editItem.title = "编辑";let edit = NSMenu(title:"编辑")
        for (t,a,k) in [("撤销","undo:","z"),("剪切","cut:","x"),("复制","copy:","c"),("粘贴","paste:","v"),("全选","selectAll:","a")] {edit.addItem(withTitle:t,action:Selector(a),keyEquivalent:k)}
        editItem.submenu = edit;main.addItem(editItem)
        let serverItem = NSMenuItem();serverItem.title = "服务器";let serverMenu = NSMenu(title:"服务器")
        for (t,a,k) in [("添加服务器",#selector(addServer),"n"),("保存服务器",#selector(saveServer),"s"),("连接设备",#selector(connect),"r")] {
            let item = NSMenuItem(title:t,action:a,keyEquivalent:k);item.target = self;serverMenu.addItem(item)
        }
        serverItem.submenu = serverMenu;main.addItem(serverItem);NSApp.mainMenu = main
    }
    func label(_ text:String,_ font:NSFont = .systemFont(ofSize:13),_ color:NSColor = .labelColor) -> NSTextField {
        let v = NSTextField(labelWithString:text);v.font = font;v.textColor = color;return v
    }
    func button(_ title:String,_ action:Selector) -> NSButton {let b = NSButton(title:title,target:self,action:action);b.bezelStyle = .rounded;return b}
    func row(_ title:String,_ view:NSView) -> NSStackView {
        let l = label(title);l.widthAnchor.constraint(equalToConstant:90).isActive = true
        let r = NSStackView(views:[l,view]);r.orientation = .horizontal;r.spacing = 12;r.alignment = .centerY
        view.setContentHuggingPriority(.defaultLow,for:.horizontal);return r
    }
    func buildWindow() {
        window = NSWindow(contentRect:NSRect(x:0,y:0,width:1000,height:790),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        window.title = "scrcpy_ssh";window.minSize = NSSize(width:900,height:770);window.center();window.delegate = self;window.isReleasedWhenClosed = false
        let content = window.contentView!
        let sidebar = NSView();sidebar.wantsLayer = true;sidebar.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        let right = NSView();for v in [sidebar,right] {v.translatesAutoresizingMaskIntoConstraints=false;content.addSubview(v)}
        NSLayoutConstraint.activate([sidebar.leadingAnchor.constraint(equalTo:content.leadingAnchor),sidebar.topAnchor.constraint(equalTo:content.topAnchor),sidebar.bottomAnchor.constraint(equalTo:content.bottomAnchor),sidebar.widthAnchor.constraint(equalToConstant:240),right.leadingAnchor.constraint(equalTo:sidebar.trailingAnchor),right.topAnchor.constraint(equalTo:content.topAnchor),right.trailingAnchor.constraint(equalTo:content.trailingAnchor),right.bottomAnchor.constraint(equalTo:content.bottomAnchor)])
        let title = label("scrcpy_ssh",.systemFont(ofSize:24,weight:.bold));let sub = label("远程安卓，一键连接",.systemFont(ofSize:12),.secondaryLabelColor)
        let add = button("＋ 添加服务器",#selector(addServer));let remove = button("删除所选",#selector(deleteServer))
        let column = NSTableColumn(identifier:NSUserInterfaceItemIdentifier("server"));column.width=210;table.addTableColumn(column);table.headerView=nil;table.rowHeight=62;table.dataSource=self;table.delegate=self;table.style = .sourceList;table.selectionHighlightStyle = .regular;table.allowsEmptySelection=false
        let scroll = NSScrollView();scroll.documentView=table;scroll.hasVerticalScroller=true;scroll.drawsBackground=false
        let left = NSStackView(views:[title,sub,add,scroll,remove]);left.orientation = .vertical;left.alignment = .leading;left.spacing=12;left.translatesAutoresizingMaskIntoConstraints=false;sidebar.addSubview(left)
        NSLayoutConstraint.activate([left.leadingAnchor.constraint(equalTo:sidebar.leadingAnchor,constant:18),left.trailingAnchor.constraint(equalTo:sidebar.trailingAnchor,constant:-18),left.topAnchor.constraint(equalTo:sidebar.topAnchor,constant:26),left.bottomAnchor.constraint(equalTo:sidebar.bottomAnchor,constant:-20),scroll.widthAnchor.constraint(equalTo:left.widthAnchor),add.widthAnchor.constraint(equalTo:left.widthAnchor),remove.widthAnchor.constraint(equalTo:left.widthAnchor)])
        for f in [name,host,serial] {f.font = .systemFont(ofSize:13);f.heightAnchor.constraint(equalToConstant:26).isActive=true;f.lineBreakMode = .byTruncatingMiddle}
        name.setAccessibilityIdentifier("profileName");host.setAccessibilityIdentifier("serverHost");serial.setAccessibilityIdentifier("deviceSerial")
        host.placeholderString="服务器 IP 或 SSH 别名，例如 192.168.92.116";serial.placeholderString="留空：自动选择；多台设备时弹窗选择"
        size.addItems(withTitles:["800 px","1200 px","1600 px","1920 px","2560 px","原始分辨率"]);bitrate.addItems(withTitles:["4 Mbps","8 Mbps","12 Mbps","16 Mbps","24 Mbps"])
        let videoRow=NSStackView(views:[size,label("码率"),bitrate,audio]);videoRow.spacing=14
        autoConnect.target=self;autoConnect.action=#selector(toggleAuto);autoConnect.font = .systemFont(ofSize:12)
        let heading = label("连接安卓设备",.systemFont(ofSize:25,weight:.semibold));detail.font = .systemFont(ofSize:12);detail.textColor = .secondaryLabelColor
        let form = NSStackView(views:[row("显示名称",name),row("服务器地址",host),row("设备序列号",serial),row("画质",videoRow)])
        form.orientation = .vertical;form.alignment = .leading;form.spacing = 10
        for r in form.arrangedSubviews {r.widthAnchor.constraint(equalTo:form.widthAnchor).isActive=true}
        let save = button("保存服务器",#selector(saveServer));connectButton.target=self;connectButton.action=#selector(connect);connectButton.bezelStyle = .rounded;connectButton.bezelColor = .systemTeal;connectButton.keyEquivalent="\r";stopButton.target=self;stopButton.action=#selector(disconnect);stopButton.bezelStyle = .rounded;stopButton.isEnabled=false
        let actions=NSStackView(views:[connectButton,stopButton,save]);actions.spacing=10;actions.alignment = .centerY
        status.font = .systemFont(ofSize:13,weight:.medium);status.maximumNumberOfLines=2;status.lineBreakMode = .byWordWrapping
        portsInfo.font = .monospacedSystemFont(ofSize:11,weight:.regular);portsInfo.textColor = .secondaryLabelColor;portsInfo.isSelectable=true;portsInfo.maximumNumberOfLines=4;portsInfo.lineBreakMode = .byWordWrapping;portsInfo.usesSingleLineMode=false;portsInfo.setAccessibilityIdentifier("connectionPorts")
        let portGroup=NSStackView(views:[label("端口信息（自动管理）",.systemFont(ofSize:12,weight:.medium)),portsInfo]);portGroup.orientation = .vertical;portGroup.alignment = .leading;portGroup.spacing=4
        portsInfo.widthAnchor.constraint(equalTo:portGroup.widthAnchor).isActive=true;portsInfo.heightAnchor.constraint(greaterThanOrEqualToConstant:43).isActive=true
        logView.isEditable=false;logView.isSelectable=true;logView.font = .monospacedSystemFont(ofSize:11,weight:.regular);logView.textColor = .secondaryLabelColor;logView.backgroundColor = .textBackgroundColor;logView.textContainerInset=NSSize(width:10,height:10)
        let logs=NSScrollView();logs.documentView=logView;logs.hasVerticalScroller=true;logs.borderType = .bezelBorder;logs.heightAnchor.constraint(greaterThanOrEqualToConstant:150).isActive=true
        let logHeader=NSStackView(views:[label("连接日志",.systemFont(ofSize:12,weight:.medium)),button("复制日志",#selector(copyLog))]);logHeader.spacing=12
        let foot = label("先配置好 ssh 目标地址免密登录。ADB 由程序自动检查、安装并启动。",.systemFont(ofSize:11),.secondaryLabelColor)
        let stack=NSStackView(views:[heading,detail,form,autoConnect,actions,status,portGroup,logHeader,logs,foot]);stack.orientation = .vertical;stack.alignment = .leading;stack.spacing=12;stack.translatesAutoresizingMaskIntoConstraints=false;right.addSubview(stack)
        NSLayoutConstraint.activate([stack.topAnchor.constraint(equalTo:right.topAnchor,constant:26),stack.leadingAnchor.constraint(equalTo:right.leadingAnchor,constant:28),stack.trailingAnchor.constraint(equalTo:right.trailingAnchor,constant:-28),stack.bottomAnchor.constraint(equalTo:right.bottomAnchor,constant:-22),form.widthAnchor.constraint(equalTo:stack.widthAnchor),logs.widthAnchor.constraint(equalTo:stack.widthAnchor),status.widthAnchor.constraint(equalTo:stack.widthAnchor)])
        autoConnect.state = store.settings.autoConnect ? .on : .off
        portGroup.widthAnchor.constraint(equalTo:stack.widthAnchor).isActive=true
    }
    var selected:ServerProfile? {store.settings.profiles.first(where:{$0.id==selectedID})}
    func refreshList(_ id:String) {
        loading=true;table.reloadData()
        if let i=store.settings.profiles.firstIndex(where:{$0.id==id}) {table.selectRowIndexes(IndexSet(integer:i),byExtendingSelection:false)}
        selectedID=id;loading=false;loadSelected()
    }
    func loadSelected() {
        guard let p=selected else{return};loading=true;defer{loading=false}
        name.stringValue=p.name;host.stringValue=p.host;serial.stringValue=p.serial
        size.selectItem(at:[800,1200,1600,1920,2560,0].firstIndex(of:p.maxSize) ?? 2)
        bitrate.selectItem(withTitle:"\(p.bitrate) Mbps");audio.state=p.audio ? .on:.off
        detail.stringValue=p.host.isEmpty ? "填写已配置 SSH 免密登录的地址，然后连接" : "ssh \(p.target) · 自动准备 ADB"
    }
    func readProfile() throws -> ServerProfile {
        guard var p=selected else{throw ClientError.message("请先添加服务器。")}
        p.name=name.stringValue.trimmingCharacters(in:.whitespacesAndNewlines);p.host=host.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        p.serial=serial.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        p.maxSize=[800,1200,1600,1920,2560,0][max(0,size.indexOfSelectedItem)];p.bitrate=Int((bitrate.titleOfSelectedItem ?? "8").split(separator:" ").first ?? "8") ?? 8;p.audio=audio.state == .on
        if p.name.isEmpty {p.name=p.host};try p.validate();return p
    }
    @discardableResult func persistForm() throws -> ServerProfile {
        let p=try readProfile();if let i=store.settings.profiles.firstIndex(where:{$0.id==p.id}) {store.settings.profiles[i]=p}
        store.settings.selectedID=p.id;try store.save();refreshList(p.id);detail.stringValue="ssh \(p.target) · 自动准备 ADB";return p
    }
    @objc func saveServer() {do{_ = try persistForm();appendLog("服务器已保存。\n")}catch{showError(error.localizedDescription)}}
    @objc func connect() {
        guard !manager.busy else{return}
        do {let p=try persistForm();logView.string="";manager.connect(p)}catch{showError(error.localizedDescription)}
    }
    @objc func disconnect() {manager.disconnect()}
    @objc func addServer() {
        _ = try? persistForm();let p=ServerProfile();store.settings.profiles.append(p);selectedID=p.id;store.settings.selectedID=p.id;try? store.save();refreshList(p.id);window.makeFirstResponder(host)
    }
    @objc func deleteServer() {
        guard store.settings.profiles.count>1 else{showError("请至少保留一台服务器。你可以直接编辑当前服务器。");return}
        guard let p=selected else{return};let a=NSAlert();a.messageText="删除“\(p.name)”？";a.informativeText="仅删除本机保存的服务器条目。";a.addButton(withTitle:"删除");a.addButton(withTitle:"取消")
        guard a.runModal() == .alertFirstButtonReturn else{return}
        store.settings.profiles.removeAll(where:{$0.id==p.id});selectedID=store.settings.profiles[0].id;store.settings.selectedID=selectedID;try? store.save();refreshList(selectedID)
    }
    @objc func toggleAuto() {store.settings.autoConnect=autoConnect.state == .on;try? store.save()}
    @objc func copyLog() {NSPasteboard.general.clearContents();NSPasteboard.general.setString(logView.string,forType:.string)}
    @objc func showAbout() {let a=NSAlert();a.messageText="scrcpy_ssh 1.2";a.informativeText="Mac 原生 SSH 安卓投屏客户端\n基于系统 OpenSSH、ADB 与 scrcpy。\n服务器列表保存在：\n\(store.file.path)\n\n远端只需事先配置 SSH 免密登录。\nADB 自动安装支持 Linux x86_64 和 macOS。";a.addButton(withTitle:"好");a.runModal()}
    func showError(_ text:String) {let a=NSAlert();a.alertStyle = .warning;a.messageText="无法完成操作";a.informativeText=text;a.addButton(withTitle:"好");a.runModal()}
    func appendLog(_ s:String) {logView.textStorage?.append(NSAttributedString(string:s,attributes:[.font:NSFont.monospacedSystemFont(ofSize:11,weight:.regular),.foregroundColor:NSColor.secondaryLabelColor]));if logView.string.count>60_000 {logView.textStorage?.deleteCharacters(in:NSRange(location:0,length:20_000))};logView.scrollToEndOfDocument(nil)}
    func pickDevice(_ ds:[AndroidDevice]) -> AndroidDevice? {
        let a=NSAlert();a.messageText="选择要操作的安卓设备";a.informativeText="服务器上连接了多台设备。";let menu=NSPopUpButton(frame:NSRect(x:0,y:0,width:350,height:28));menu.addItems(withTitles:ds.map{"\($0.model) · \($0.serial)"});a.accessoryView=menu;a.addButton(withTitle:"连接");a.addButton(withTitle:"取消");return a.runModal() == .alertFirstButtonReturn ? ds[menu.indexOfSelectedItem]:nil
    }
    func numberOfRows(in tableView:NSTableView)->Int {store.settings.profiles.count}
    func tableView(_ tableView:NSTableView,viewFor tableColumn:NSTableColumn?,row:Int)->NSView? {
        let p=store.settings.profiles[row];let cell=NSTableCellView();let title=label(p.name,.systemFont(ofSize:13,weight:.medium));let subtitle=label(p.host.isEmpty ? "尚未填写地址":p.host,.systemFont(ofSize:11),.secondaryLabelColor)
        for v in [title,subtitle] {v.translatesAutoresizingMaskIntoConstraints=false;cell.addSubview(v)}
        NSLayoutConstraint.activate([title.leadingAnchor.constraint(equalTo:cell.leadingAnchor,constant:7),title.trailingAnchor.constraint(equalTo:cell.trailingAnchor,constant:-5),title.topAnchor.constraint(equalTo:cell.topAnchor,constant:10),subtitle.leadingAnchor.constraint(equalTo:title.leadingAnchor),subtitle.trailingAnchor.constraint(equalTo:title.trailingAnchor),subtitle.topAnchor.constraint(equalTo:title.bottomAnchor,constant:5)])
        cell.textField=title;return cell
    }
    func tableViewSelectionDidChange(_ notification:Notification) {guard !loading else{return};let i=table.selectedRow;guard i>=0,i<store.settings.profiles.count else{return};selectedID=store.settings.profiles[i].id;store.settings.selectedID=selectedID;try? store.save();loadSelected()}
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows:Bool)->Bool {window.makeKeyAndOrderFront(nil);return true}
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {true}
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        guard manager.busy else{return .terminateNow};quitting=true;manager.disconnect()
        DispatchQueue.main.asyncAfter(deadline:.now()+5){[weak self] in if self?.quitting == true{self?.manager.shutdown();NSApp.reply(toApplicationShouldTerminate:true)}}
        return .terminateLater
    }
}

@main struct Entry {
    static func main() {
        let app=NSApplication.shared
        let delegate=AppDelegate();app.delegate=delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
