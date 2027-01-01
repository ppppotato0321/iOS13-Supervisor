import AppKit
import UniformTypeIdentifiers

/// 主界面：一个窗口完成“发现设备 → 读取状态 → 开启 / 关闭监管 → 备份恢复”。
final class MainController: NSObject, NSWindowDelegate {
    private let window: NSWindow

    private let devicePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let infoLabel = NSTextField(wrappingLabelWithString: "尚未读取设备信息。连接手机后点击“读取状态”。")
    private let passwordField = NSSecureTextField()
    private let orgField = NSTextField()
    private let autoRebootCheck = NSButton(checkboxWithTitle: "写入配置后自动重启设备", target: nil, action: nil)
    private var enableButton: NSButton!
    private var disableButton: NSButton!
    private var restoreButton: NSButton!
    private var backupDirButton: NSButton!
    private var actionButtons: [NSButton] = []

    private let logTextView = NSTextView()
    private let statusLabel = NSTextField(labelWithString: "就绪")

    // 延迟升级（DelayOTA）区域
    private let delayPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let delayNoteLabel = NSTextField(wrappingLabelWithString: "")
    private let delayInfoLabel = NSTextField(wrappingLabelWithString: "")
    private var delayDownloadable: [DelayOTAVersion] = []
    private var delayCatalog: DelayOTACatalog? = nil
    private var delayTemplate: Data? = nil

    // 不越狱开启监管（Cowabunga Lite 移植）区域
    private let cowInfoLabel = NSTextField(wrappingLabelWithString: "")
    private let cowCreditLabel = NSTextField(wrappingLabelWithString: "")

    private var devices: [MuxDevice] = []
    private var session: DeviceSession?
    private var sessionKey = ""
    private var busy = false

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    override init() {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 840, height: 900),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        super.init()
        window.title = "iOS 13 监管模式工具"
        window.center()
        window.contentMinSize = NSSize(width: 800, height: 780)
        window.isReleasedWhenClosed = false
        window.delegate = self

        buildUI()
        refreshDevices()
    }

    func showWindow() {
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: - 界面搭建辅助

    private func label(_ text: String, size: CGFloat = 13, weight: NSFont.Weight = .regular, color: NSColor = .labelColor) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = NSFont.systemFont(ofSize: size, weight: weight)
        field.textColor = color
        field.translatesAutoresizingMaskIntoConstraints = false
        return field
    }

    private func wrappingLabel(_ text: String, size: CGFloat = 12, color: NSColor = .secondaryLabelColor) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = NSFont.systemFont(ofSize: size)
        field.textColor = color
        field.translatesAutoresizingMaskIntoConstraints = false
        return field
    }

    private func cardBox() -> (NSBox, NSView) {
        let box = NSBox()
        box.boxType = .custom
        box.titlePosition = .noTitle
        box.cornerRadius = 10
        box.borderWidth = 1
        box.borderColor = .separatorColor
        box.fillColor = .controlBackgroundColor
        box.contentViewMargins = .zero
        box.translatesAutoresizingMaskIntoConstraints = false
        return (box, box.contentView!)
    }

    private func pin(_ view: NSView, in container: NSView, insets: NSEdgeInsets) {
        view.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: container.topAnchor, constant: insets.top),
            view.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: insets.left),
            view.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -insets.right),
            view.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -insets.bottom),
        ])
    }

    // MARK: - 界面搭建

    private func buildUI() {
        guard let content = window.contentView else { return }

        // 标题
        let title = label("iOS 13 监管模式工具", size: 24, weight: .bold)
        let subtitle = wrappingLabel("给已越狱的 iOS 13 设备开启 / 关闭监督模式（USB + SSH） · 不越狱方式转载/移植自 Cowabunga Lite（iOS 15 – 17） · 延迟升级描述文件（DelayOTA）")
        content.addSubview(title)
        content.addSubview(subtitle)

        // 设备卡片
        let (deviceBox, deviceContent) = cardBox()
        content.addSubview(deviceBox)

        let devLabel = label("设备", weight: .semibold)
        devicePopup.translatesAutoresizingMaskIntoConstraints = false
        devicePopup.target = self
        devicePopup.action = #selector(onDeviceChanged)
        let refreshButton = NSButton(title: "刷新设备", target: self, action: #selector(onRefresh))
        refreshButton.translatesAutoresizingMaskIntoConstraints = false
        let statusButton = NSButton(title: "读取状态", target: self, action: #selector(onStatus))
        statusButton.translatesAutoresizingMaskIntoConstraints = false

        let devRow = NSStackView(views: [devLabel, devicePopup, refreshButton, statusButton])
        devRow.orientation = .horizontal
        devRow.spacing = 8
        devRow.alignment = .centerY
        devRow.translatesAutoresizingMaskIntoConstraints = false

        infoLabel.font = NSFont.systemFont(ofSize: 12)
        infoLabel.textColor = .labelColor
        infoLabel.isSelectable = true
        infoLabel.maximumNumberOfLines = 0
        infoLabel.translatesAutoresizingMaskIntoConstraints = false

        let devStack = NSStackView(views: [devRow, infoLabel])
        devStack.orientation = .vertical
        devStack.alignment = .leading
        devStack.spacing = 10
        pin(devStack, in: deviceContent, insets: NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14))
        NSLayoutConstraint.activate([
            devicePopup.widthAnchor.constraint(equalToConstant: 360),
            devRow.widthAnchor.constraint(equalTo: devStack.widthAnchor),
            infoLabel.widthAnchor.constraint(equalTo: devStack.widthAnchor),
        ])

        // 选项卡片
        let (optBox, optContent) = cardBox()
        content.addSubview(optBox)

        passwordField.translatesAutoresizingMaskIntoConstraints = false
        passwordField.stringValue = "alpine"
        passwordField.placeholderString = "alpine"
        passwordField.font = NSFont.systemFont(ofSize: 13)
        orgField.translatesAutoresizingMaskIntoConstraints = false
        orgField.stringValue = "个人设备"
        orgField.font = NSFont.systemFont(ofSize: 13)
        autoRebootCheck.state = .on
        autoRebootCheck.translatesAutoresizingMaskIntoConstraints = false

        let pwRow = NSStackView(views: [
            label("SSH 密码", weight: .semibold),
            passwordField,
            label("root 默认密码 alpine", size: 12, color: .secondaryLabelColor),
        ])
        pwRow.orientation = .horizontal
        pwRow.spacing = 8
        pwRow.alignment = .centerY

        let orgRow = NSStackView(views: [
            label("组织名称", weight: .semibold),
            orgField,
            label("显示在“关于本机”的监管提示中", size: 12, color: .secondaryLabelColor),
        ])
        orgRow.orientation = .horizontal
        orgRow.spacing = 8
        orgRow.alignment = .centerY

        let optStack = NSStackView(views: [pwRow, orgRow, autoRebootCheck])
        optStack.orientation = .vertical
        optStack.alignment = .leading
        optStack.spacing = 10
        pin(optStack, in: optContent, insets: NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14))
        NSLayoutConstraint.activate([
            passwordField.widthAnchor.constraint(equalToConstant: 180),
            orgField.widthAnchor.constraint(equalToConstant: 180),
        ])

        // 操作按钮
        enableButton = NSButton(title: "开启监管模式", target: self, action: #selector(onEnable))
        disableButton = NSButton(title: "关闭监管模式", target: self, action: #selector(onDisable))
        restoreButton = NSButton(title: "用备份恢复…", target: self, action: #selector(onRestore))
        backupDirButton = NSButton(title: "打开备份文件夹", target: self, action: #selector(onOpenBackups))
        actionButtons = [enableButton, disableButton, restoreButton, backupDirButton]
        actionButtons.forEach { $0.translatesAutoresizingMaskIntoConstraints = false }

        let actionsRow = NSStackView(views: actionButtons)
        actionsRow.orientation = .horizontal
        actionsRow.spacing = 8
        actionsRow.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(actionsRow)

        // 延迟升级（DelayOTA）卡片
        let (delayBox, delayContent) = cardBox()
        content.addSubview(delayBox)

        let delayTitle = label("延迟升级描述文件（DelayOTA）", weight: .semibold)
        let delayFetchButton = NSButton(title: "在线获取列表", target: self, action: #selector(onDelayFetch))
        let delayDownloadButton = NSButton(title: "下载描述文件", target: self, action: #selector(onDelayDownload))
        let delayFolderButton = NSButton(title: "打开下载文件夹", target: self, action: #selector(onOpenDelayFolder))
        actionButtons.append(contentsOf: [delayFetchButton, delayDownloadButton, delayFolderButton])
        let delayHeader = NSStackView(views: [delayTitle, delayFetchButton, delayDownloadButton, delayFolderButton])
        delayHeader.orientation = .horizontal
        delayHeader.spacing = 8
        delayHeader.alignment = .centerY
        delayHeader.translatesAutoresizingMaskIntoConstraints = false

        delayPopup.translatesAutoresizingMaskIntoConstraints = false
        delayPopup.addItem(withTitle: "（先点“在线获取列表”）")
        delayPopup.isEnabled = false
        delayPopup.target = self
        delayPopup.action = #selector(onDelaySelectionChanged)

        delayNoteLabel.font = NSFont.systemFont(ofSize: 12)
        delayNoteLabel.textColor = .systemOrange
        delayNoteLabel.isSelectable = true
        delayNoteLabel.maximumNumberOfLines = 0
        delayNoteLabel.translatesAutoresizingMaskIntoConstraints = false
        delayNoteLabel.isHidden = true

        delayInfoLabel.stringValue = "在线获取当前仍可延迟升级的 iOS / iPadOS / tvOS / macOS 版本（来源：dhinakg.github.io/delayed-otas），并把 .mobileconfig 描述文件下载到本机。前提：设备已开启监管模式（用本窗口上方“开启监管模式”）。下载后隔空投送到设备，在 设置 → 已下载描述文件 中安装，重启后在 设置 → 通用 → 软件更新 里检查更新。标“备用分支”的条目和同延迟天数的主分支版本共用同一份描述文件：描述文件本身不含版本号，手机显示哪个版本由设备向 Apple 更新服务器查询决定（备用分支需要 iOS 14.5 及以上；iOS 13 设备只会显示主分支版本）。"
        delayInfoLabel.font = NSFont.systemFont(ofSize: 12)
        delayInfoLabel.textColor = .secondaryLabelColor
        delayInfoLabel.isSelectable = true
        delayInfoLabel.maximumNumberOfLines = 0
        delayInfoLabel.translatesAutoresizingMaskIntoConstraints = false

        let delayStack = NSStackView(views: [delayHeader, delayPopup, delayNoteLabel, delayInfoLabel])
        delayStack.orientation = .vertical
        delayStack.alignment = .leading
        delayStack.spacing = 8
        pin(delayStack, in: delayContent, insets: NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14))
        NSLayoutConstraint.activate([
            delayHeader.widthAnchor.constraint(equalTo: delayStack.widthAnchor),
            delayPopup.widthAnchor.constraint(equalTo: delayStack.widthAnchor),
            delayNoteLabel.widthAnchor.constraint(equalTo: delayStack.widthAnchor),
            delayInfoLabel.widthAnchor.constraint(equalTo: delayStack.widthAnchor),
        ])

        // 不越狱开启监管（Cowabunga Lite 移植）卡片
        let (cowBox, cowContent) = cardBox()
        content.addSubview(cowBox)

        let cowTitle = label("不越狱开启监管（Cowabunga Lite 移植）", weight: .semibold)
        let cowCheckButton = NSButton(title: "检测兼容性", target: self, action: #selector(onCowabungaCheck))
        let cowEnableButton = NSButton(title: "不越狱开启监管", target: self, action: #selector(onCowabungaEnable))
        let cowDisableButton = NSButton(title: "不越狱关闭监管", target: self, action: #selector(onCowabungaDisable))
        let cowCreditsButton = NSButton(title: "署名与来源", target: self, action: #selector(onCowabungaCredits))
        actionButtons.append(contentsOf: [cowCheckButton, cowEnableButton, cowDisableButton, cowCreditsButton])
        cowCheckButton.translatesAutoresizingMaskIntoConstraints = false
        cowEnableButton.translatesAutoresizingMaskIntoConstraints = false
        cowDisableButton.translatesAutoresizingMaskIntoConstraints = false
        cowCreditsButton.translatesAutoresizingMaskIntoConstraints = false
        let cowHeader = NSStackView(views: [cowTitle, cowCheckButton, cowEnableButton, cowDisableButton, cowCreditsButton])
        cowHeader.orientation = .horizontal
        cowHeader.spacing = 8
        cowHeader.alignment = .centerY
        cowHeader.translatesAutoresizingMaskIntoConstraints = false

        cowInfoLabel.stringValue = "免越狱、免 SSH 密码：用上方选中的设备与“组织名称”，通过 Cowabunga Lite 的备份部分恢复方式写入监管配置。支持 iOS 15.0 – 17.x（本工具最高限制为 iOS 17，iOS 18 及以上会直接拒绝）。需先关闭“查找我的 iPhone”并做好整机备份；完成后设备会重启，iOS 17.2+ 若出现 “iPhone Partially Set Up” 页面请点 “Continue with Partial Setup”。"
        cowInfoLabel.font = NSFont.systemFont(ofSize: 12)
        cowInfoLabel.textColor = .secondaryLabelColor
        cowInfoLabel.isSelectable = true
        cowInfoLabel.maximumNumberOfLines = 0
        cowInfoLabel.translatesAutoresizingMaskIntoConstraints = false

        cowCreditLabel.stringValue = Cowabunga.creditShort
        cowCreditLabel.font = NSFont.systemFont(ofSize: 11)
        cowCreditLabel.textColor = .tertiaryLabelColor
        cowCreditLabel.isSelectable = true
        cowCreditLabel.maximumNumberOfLines = 0
        cowCreditLabel.translatesAutoresizingMaskIntoConstraints = false

        let cowStack = NSStackView(views: [cowHeader, cowInfoLabel, cowCreditLabel])
        cowStack.orientation = .vertical
        cowStack.alignment = .leading
        cowStack.spacing = 8
        pin(cowStack, in: cowContent, insets: NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14))
        NSLayoutConstraint.activate([
            cowHeader.widthAnchor.constraint(equalTo: cowStack.widthAnchor),
            cowInfoLabel.widthAnchor.constraint(equalTo: cowStack.widthAnchor),
            cowCreditLabel.widthAnchor.constraint(equalTo: cowStack.widthAnchor),
        ])

        // 日志卡片
        let (logBox, logContent) = cardBox()
        content.addSubview(logBox)

        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false

        logTextView.minSize = NSSize(width: 0, height: 0)
        logTextView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        logTextView.isVerticallyResizable = true
        logTextView.isHorizontallyResizable = false
        logTextView.autoresizingMask = [.width]
        logTextView.isEditable = false
        logTextView.isSelectable = true
        logTextView.drawsBackground = false
        logTextView.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        logTextView.textColor = .labelColor
        logTextView.textContainerInset = NSSize(width: 6, height: 6)
        logTextView.textContainer?.widthTracksTextView = true
        logTextView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        scrollView.documentView = logTextView
        pin(scrollView, in: logContent, insets: NSEdgeInsets(top: 6, left: 6, bottom: 6, right: 6))

        // 底部状态栏
        statusLabel.font = NSFont.systemFont(ofSize: 12)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(statusLabel)

        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            title.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            subtitle.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 3),
            subtitle.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            subtitle.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),

            deviceBox.topAnchor.constraint(equalTo: subtitle.bottomAnchor, constant: 12),
            deviceBox.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            deviceBox.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),

            optBox.topAnchor.constraint(equalTo: deviceBox.bottomAnchor, constant: 10),
            optBox.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            optBox.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),

            actionsRow.topAnchor.constraint(equalTo: optBox.bottomAnchor, constant: 12),
            actionsRow.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            actionsRow.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -20),

            delayBox.topAnchor.constraint(equalTo: actionsRow.bottomAnchor, constant: 10),
            delayBox.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            delayBox.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),

            cowBox.topAnchor.constraint(equalTo: delayBox.bottomAnchor, constant: 10),
            cowBox.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            cowBox.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),

            logBox.topAnchor.constraint(equalTo: cowBox.bottomAnchor, constant: 10),
            logBox.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            logBox.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            logBox.bottomAnchor.constraint(equalTo: statusLabel.topAnchor, constant: -8),
            logBox.heightAnchor.constraint(greaterThanOrEqualToConstant: 120),

            statusLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            statusLabel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            statusLabel.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -10),
        ])
    }

    // MARK: - 日志 / 任务

    private func log(_ text: String, color: NSColor? = nil) {
        let stamp = MainController.timeFormatter.string(from: Date())
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular),
            .foregroundColor: color ?? NSColor.labelColor,
        ]
        let line = NSAttributedString(string: "[\(stamp)] \(text)\n", attributes: attributes)
        logTextView.textStorage?.append(line)
        logTextView.scrollToEndOfDocument(nil)
    }

    private func ui(_ block: @escaping () -> Void) {
        DispatchQueue.main.async(execute: block)
    }

    private func setBusy(_ value: Bool) {
        busy = value
        actionButtons.forEach { $0.isEnabled = !value }
        if !devices.isEmpty {
            devicePopup.isEnabled = !value
        }
        delayPopup.isEnabled = !value && !delayDownloadable.isEmpty
    }

    private func runTask(_ title: String, _ work: @escaping () throws -> Void) {
        guard !busy else { return }
        setBusy(true)
        statusLabel.stringValue = title + "…"
        log("▶ " + title)
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try work()
                DispatchQueue.main.async {
                    self.setBusy(false)
                    if self.statusLabel.stringValue.hasSuffix("…") {
                        self.statusLabel.stringValue = "就绪"
                    }
                }
            } catch {
                let message = error.localizedDescription
                DispatchQueue.main.async {
                    self.setBusy(false)
                    self.statusLabel.stringValue = "操作失败"
                    self.log("✖ 失败：" + message, color: .systemRed)
                    self.showError(message)
                }
            }
        }
    }

    // MARK: - 会话

    private func closeSession() {
        session?.close()
        session = nil
        sessionKey = ""
    }

    private func ensureSession(udid: String, password: String) throws -> DeviceSession {
        let key = udid + "|" + password
        if let existing = session, sessionKey == key, existing.ssh.isAlive() {
            return existing
        }
        closeSession()
        let created = try DeviceConnector.openSession(selector: udid, password: password)
        session = created
        sessionKey = key
        return created
    }

    private func selectedDevice() throws -> MuxDevice {
        guard !devices.isEmpty else {
            throw SupervisorError.message("未检测到 iOS 设备。请用 USB 数据线连接手机并解锁屏幕，然后点“刷新设备”。")
        }
        var index = devicePopup.indexOfSelectedItem
        if index < 0 || index >= devices.count { index = 0 }
        return devices[index]
    }

    // MARK: - 设备列表

    private func refreshDevices() {
        runTask("刷新设备列表") {
            let found = try MuxClient.listDevices()
            let labels = found.enumerated().map { "\($0.offset + 1). \($0.element.label())" }
            self.ui {
                self.devices = found
                self.devicePopup.removeAllItems()
                if labels.isEmpty {
                    self.devicePopup.addItem(withTitle: "未检测到设备")
                    self.devicePopup.isEnabled = false
                    self.infoLabel.stringValue = "未检测到 iOS 设备。请用 USB 数据线连接手机，解锁屏幕后点“刷新设备”。"
                    self.log("未检测到 iOS 设备。", color: .systemRed)
                    self.statusLabel.stringValue = "未检测到设备"
                } else {
                    self.devicePopup.addItems(withTitles: labels)
                    self.devicePopup.selectItem(at: 0)
                    self.devicePopup.isEnabled = !self.busy
                    self.infoLabel.stringValue = "已发现 \(labels.count) 台设备，点击“读取状态”通过 SSH 连接并查看信息。"
                    self.log("发现设备：" + labels.joined(separator: "；"), color: .systemGreen)
                    self.statusLabel.stringValue = "已发现 \(labels.count) 台设备"
                }
            }
        }
    }

    @objc private func onRefresh() {
        refreshDevices()
    }

    @objc private func onDeviceChanged() {
        sessionKey = ""
        log("已切换设备，下次操作会自动重新连接。")
    }

    // MARK: - 读取状态

    @objc private func onStatus() {
        let device: MuxDevice
        do {
            device = try selectedDevice()
        } catch {
            showWarning(error.localizedDescription)
            return
        }
        let password = passwordField.stringValue

        runTask("读取设备状态") {
            let session = try self.ensureSession(udid: device.udid, password: password)
            let info = Supervisor.getDeviceInfo(session.ssh)
            let status = try Supervisor.getStatus(session.ssh)
            let text = "UDID：\(device.udid)\n\(info.summary())\n\(status.describe())"
            self.ui {
                self.infoLabel.stringValue = text
                self.log("设备：\(info.summary())")
                self.log("监管模式：" + (status.supervised ? "已开启（IsSupervised=true）" : "未开启（IsSupervised=false）"),
                         color: status.supervised ? .systemGreen : nil)
                self.log("组织名称：\(status.organization.isEmpty ? "（未设置）" : status.organization)")
                self.statusLabel.stringValue = "状态读取完成"
            }
        }
    }

    // MARK: - 开启 / 关闭

    @objc private func onEnable() {
        let device: MuxDevice
        do {
            device = try selectedDevice()
        } catch {
            showWarning(error.localizedDescription)
            return
        }
        let reboot = autoRebootCheck.state == .on
        let message = """
        将为设备写入监管配置（IsSupervised = true）\(reboot ? "并重启设备" : "（不自动重启）")。

        前提：设备已越狱并已安装 OpenSSH（root 默认密码 alpine）。
        写入前会把原文件自动备份到本机，之后可随时关闭监管或恢复备份。

        是否继续？
        """
        guard confirm(title: "开启监管模式", message: message) else { return }

        let password = passwordField.stringValue
        let orgName = orgField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)

        runTask("开启监管模式") {
            let session = try self.ensureSession(udid: device.udid, password: password)
            let info = Supervisor.getDeviceInfo(session.ssh)
            self.ui { self.infoLabel.stringValue = "UDID：\(device.udid)\n\(info.summary())" }

            let result = try Supervisor.enableSupervision(session.ssh, udid: device.udid, orgName: orgName, reboot: reboot, info: info)
            let text = "UDID：\(device.udid)\n\(info.summary())\n\(result.status.describe())"
            self.ui {
                self.infoLabel.stringValue = text
                self.log("设备：\(info.summary())")
                if result.already {
                    self.log("设备已经处于监管模式，无需修改。", color: .systemGreen)
                    return
                }
                if let backup = result.backupPath {
                    self.log("修改前的原文件已备份到：\(backup)", color: .systemBlue)
                }
                if result.rebooted {
                    self.log("已写入配置并发送重启命令，设备正在重启。", color: .systemGreen)
                    self.log("验证：设置 → 通用 → 关于本机，设备名称下方会显示“此 iPhone 受监督……”", color: .systemBlue)
                    self.log("提示：重启后越狱环境会退出，需要重新打开 unc0ver 等工具激活越狱（监管模式会保留）。", color: .systemBlue)
                } else {
                    self.log("已写入配置（未重启）。请手动重启设备使监管模式生效。", color: .systemGreen)
                }
            }
            if result.rebooted {
                self.closeSession()
            }
        }
    }

    @objc private func onDisable() {
        let device: MuxDevice
        do {
            device = try selectedDevice()
        } catch {
            showWarning(error.localizedDescription)
            return
        }
        let reboot = autoRebootCheck.state == .on
        let message = """
        将把设备上的 IsSupervised 改回 false\(reboot ? "并重启设备" : "（不自动重启）")，关闭监管模式。

        是否继续？
        """
        guard confirm(title: "关闭监管模式", message: message) else { return }

        let password = passwordField.stringValue

        runTask("关闭监管模式") {
            let session = try self.ensureSession(udid: device.udid, password: password)
            let info = Supervisor.getDeviceInfo(session.ssh)
            let result = try Supervisor.disableSupervision(session.ssh, udid: device.udid, reboot: reboot, info: info)
            self.ui {
                if result.already {
                    self.log("设备当前未开启监管模式，无需修改。", color: .systemGreen)
                } else {
                    if let backup = result.backupPath {
                        self.log("修改前的原文件已备份到：\(backup)", color: .systemBlue)
                    }
                    if result.rebooted {
                        self.log("已写入配置并发送重启命令，重启后监管模式关闭。", color: .systemGreen)
                    } else {
                        self.log("已写入配置（未重启）。请手动重启设备使设置生效。", color: .systemGreen)
                    }
                }
                self.infoLabel.stringValue = "UDID：\(device.udid)\n\(info.summary())\n\(result.status.describe())"
            }
            if result.rebooted {
                self.closeSession()
            }
        }
    }

    // MARK: - 不越狱开启监管（Cowabunga Lite 移植）

    @objc private func onCowabungaCheck() {
        let device: MuxDevice
        do {
            device = try selectedDevice()
        } catch {
            showWarning(error.localizedDescription)
            return
        }
        runTask("检测不越狱方式兼容性（Cowabunga Lite 移植）") {
            let info = try Cowabunga.queryDevice(udid: device.udid)
            self.ui {
                self.log("设备：\(info.summary())（UDID \(device.udid)）")
                self.log("支持判定：" + info.support.describe(version: info.version), color: info.supported ? .systemGreen : .systemOrange)
                self.log("来源：\(Cowabunga.creditShort)")
            }
        }
    }

    @objc private func onCowabungaEnable() {
        cowabungaApply(supervised: true)
    }

    @objc private func onCowabungaDisable() {
        cowabungaApply(supervised: false)
    }

    private func cowabungaApply(supervised: Bool) {
        let device: MuxDevice
        do {
            device = try selectedDevice()
        } catch {
            showWarning(error.localizedDescription)
            return
        }
        let orgName = orgField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if supervised && orgName.isEmpty {
            showWarning("请先在上方“组织名称”里填写一个名字（会显示在 设置 → 通用 → 关于本机 的监管提示中）。")
            return
        }
        let actionText = supervised ? "不越狱开启监管" : "不越狱关闭监管"
        let message = """
        将通过 Cowabunga Lite 的方式（备份部分恢复）\(supervised ? "开启" : "关闭")这台设备的监管模式，不需要越狱、也不需要 SSH 密码。

        前提：
        · 设备已解锁并点“信任此电脑”，已关闭“查找我的 iPhone”；
        · 设备系统在 iOS 15.0 – 17.x 之间（本工具最高限制为 iOS 17，iOS 18 及以上会直接拒绝）；
        · 已用访达 / iTunes 做过整机备份（以防万一）。

        过程中会通过 USB 写入系统备份并重启设备。iOS 17.2 及以上重启后若出现 “iPhone Partially Set Up” 页面，请点 “Continue with Partial Setup”（不要点 Erase）。

        是否继续？
        """
        guard confirm(title: "\(actionText)（Cowabunga Lite 移植）", message: message) else { return }

        runTask(actionText) {
            let result = try Cowabunga.apply(udid: device.udid, supervised: supervised, organizationName: supervised ? orgName : "", log: { line in
                self.ui { self.log(line) }
            })
            self.ui {
                if !result.restored {
                    self.log("已生成 Backup 工作区（未写入设备）。", color: .systemGreen)
                }
                self.log("工作区 / 记录：\(result.workspace.path)", color: .systemBlue)
                self.log("来源：\(Cowabunga.creditShort)", color: .systemBlue)
            }
        }
    }

    @objc private func onCowabungaCredits() {
        let alert = NSAlert()
        alert.messageText = "转载 / 移植署名：Cowabunga Lite"
        alert.informativeText = Cowabunga.creditLong
        alert.alertStyle = .informational
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    // MARK: - 用备份恢复

    @objc private func onRestore() {
        let device: MuxDevice
        do {
            device = try selectedDevice()
        } catch {
            showWarning(error.localizedDescription)
            return
        }

        let backups = Supervisor.listBackups()
        let initialDir = backups.first?.deletingLastPathComponent() ?? Supervisor.defaultBackupRoot
        let panel = NSOpenPanel()
        panel.title = "选择要恢复的备份文件（CloudConfigurationDetails.plist）"
        panel.directoryURL = FileManager.default.fileExists(atPath: initialDir.path) ? initialDir : FileManager.default.homeDirectoryForCurrentUser
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        let plistType = UTType(filenameExtension: "plist") ?? .data
        panel.allowedContentTypes = [plistType]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let reboot = autoRebootCheck.state == .on
        let message = """
        将用所选备份覆盖设备上的 CloudConfigurationDetails.plist\(reboot ? "并重启设备" : "（不自动重启）")。

        备份文件：\(url.path)

        是否继续？
        """
        guard confirm(title: "用备份恢复", message: message) else { return }

        let password = passwordField.stringValue

        runTask("用备份恢复") {
            let session = try self.ensureSession(udid: device.udid, password: password)
            let info = Supervisor.getDeviceInfo(session.ssh)
            let result = try Supervisor.restoreBackup(session.ssh, udid: device.udid, sourceFile: url.path, reboot: reboot, info: info)
            self.ui {
                self.log("已从备份恢复：\(result.restoredFrom ?? url.path)", color: .systemBlue)
                if let backup = result.backupPath {
                    self.log("恢复前的状态已另存到：\(backup)", color: .systemBlue)
                }
                self.infoLabel.stringValue = "UDID：\(device.udid)\n\(info.summary())\n\(result.status.describe())"
                if result.rebooted {
                    self.log("已发送重启命令，设备正在重启。", color: .systemGreen)
                } else {
                    self.log("已恢复配置（未重启）。请手动重启设备使设置生效。", color: .systemGreen)
                }
            }
            if result.rebooted {
                self.closeSession()
            }
        }
    }

    // MARK: - 备份文件夹

    @objc private func onOpenBackups() {
        let root = Supervisor.defaultBackupRoot
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        NSWorkspace.shared.open(root)
        log("已打开备份目录：\(root.path)")
    }

    // MARK: - 延迟升级（DelayOTA）

    @objc private func onDelayFetch() {
        runTask("在线获取延迟升级列表") {
            let catalog = try DelayOTA.fetchCatalog()
            let downloadable = catalog.downloadable
            let updated = catalog.updatedText()
            self.ui {
                self.delayDownloadable = downloadable
                self.delayCatalog = catalog
                self.delayTemplate = nil
                self.delayPopup.removeAllItems()
                if downloadable.isEmpty {
                    self.delayPopup.addItem(withTitle: "（当前没有可下载的描述文件）")
                } else {
                    for version in downloadable {
                        let section = DelayOTACatalog.shortTitle(version.section)
                        var title = "\(section)｜\(version.name)｜延迟 \(version.delay) 天｜\(version.expiryText())"
                        if version.alternate {
                            if let twin = catalog.primaryTwin(of: version) {
                                title = "⚠ 备用分支(同延迟主分支：\(twin.name))｜" + title
                            } else {
                                title = "⚠ 备用分支(需 iOS 14.5+)｜" + title
                            }
                        }
                        self.delayPopup.addItem(withTitle: title)
                    }
                    self.delayPopup.selectItem(at: 0)
                }
                self.delayPopup.isEnabled = !self.busy && !downloadable.isEmpty
                self.updateDelayNote()
                self.delayInfoLabel.stringValue = "数据更新于 \(updated)（本机时间）· 共 \(catalog.all.count) 个版本，其中 \(downloadable.count) 个可下载。选好版本后点“下载描述文件”；下载完把 .mobileconfig 隔空投送到设备，在 设置 → 已下载描述文件 中安装（需先开启监管模式），重启后到 设置 → 通用 → 软件更新 检查更新。标“⚠ 备用分支”的条目与同延迟天数的主分支版本共用同一份描述文件（描述文件里只有延迟天数、没有版本号）：设备是否显示旧分支取决于系统是否支持备用更新（iOS 14.5+），低于 iOS 14.5 的设备（如 iOS 13.6）安装后只会显示主分支版本。"
                self.log("延迟升级列表已更新（数据时间 \(updated)）：\(downloadable.count) 个可下载版本", color: .systemGreen)
                for version in downloadable.prefix(5) {
                    self.log("   · \(version.name)  延迟 \(version.delay) 天  \(version.expiryText())")
                }
                if downloadable.count > 5 {
                    self.log("   … 其余 \(downloadable.count - 5) 个见下拉列表")
                }
                let altCount = downloadable.filter { $0.alternate }.count
                if altCount > 0 {
                    self.log("   其中 \(altCount) 个带“⚠ 备用分支”标记：它们与同延迟的主分支版本是同一份描述文件，只有 iOS 14.5+ 设备才会显示对应的旧分支版本。", color: .systemOrange)
                }
                self.statusLabel.stringValue = "延迟升级列表已更新"
            }
        }
    }

    @objc private func onDelaySelectionChanged() {
        updateDelayNote()
    }

    /// 下拉列表选中项变化时，更新“备用分支”等提示文案。
    private func updateDelayNote() {
        let index = delayPopup.indexOfSelectedItem
        guard let catalog = delayCatalog, index >= 0, index < delayDownloadable.count else {
            delayNoteLabel.stringValue = ""
            delayNoteLabel.isHidden = true
            return
        }
        let version = delayDownloadable[index]
        if let note = catalog.alternateNote(for: version) {
            delayNoteLabel.stringValue = "⚠️ " + note
            delayNoteLabel.isHidden = false
        } else {
            delayNoteLabel.stringValue = ""
            delayNoteLabel.isHidden = true
        }
    }

    @objc private func onDelayDownload() {
        guard !delayDownloadable.isEmpty else {
            showWarning("请先点“在线获取列表”，获取到可下载的版本后再选择。")
            return
        }
        let index = delayPopup.indexOfSelectedItem
        guard index >= 0, index < delayDownloadable.count else {
            showWarning("请在下拉列表里选择一个要下载的版本。")
            return
        }
        let version = delayDownloadable[index]
        let cachedTemplate = delayTemplate
        let altNote = delayCatalog?.alternateNote(for: version)
        runTask("下载延迟升级描述文件：\(version.name)") {
            var template = cachedTemplate
            if template == nil {
                template = try DelayOTA.fetchTemplate()
            }
            let url = try DelayOTA.downloadProfile(for: version, template: template)
            let size = (try? Data(contentsOf: url).count) ?? 0
            self.ui {
                if cachedTemplate == nil { self.delayTemplate = template }
                if let altNote = altNote {
                    self.log("⚠️ 注意：\(altNote)", color: .systemOrange)
                }
                self.log("✔ 已下载：\(url.path)（\(size) 字节 · 延迟 \(version.delay) 天 · \(version.expiryText())）", color: .systemGreen)
                self.log("下一步：① 隔空投送(AirDrop) 或“文件”把该 .mobileconfig 发到设备；② 设备上 设置 → 已下载描述文件 → 安装；③ 设置 → 通用 → 软件更新 检查更新（需已开启监管模式）。", color: .systemBlue)
                self.statusLabel.stringValue = "描述文件已下载"
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        }
    }

    @objc private func onOpenDelayFolder() {
        let dir = DelayOTA.defaultDownloadDir
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
        log("已打开延迟升级描述文件下载目录：\(dir.path)")
    }

    // MARK: - 弹窗

    private func confirm(title: String, message: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .informational
        alert.addButton(withTitle: "继续")
        alert.addButton(withTitle: "取消")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func showError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "操作失败"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    private func showWarning(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "提示"
        alert.informativeText = message
        alert.alertStyle = .informational
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    // MARK: - 退出

    func windowWillClose(_ notification: Notification) {
        closeSession()
    }

    func shutdown() {
        closeSession()
    }
}
