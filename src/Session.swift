import Foundation

/// 一次设备会话：usbmux 端口转发 + SSH 主连接。
final class DeviceSession {
    let device: MuxDevice
    let forwarder: PortForwarder
    let ssh: SSHController

    init(device: MuxDevice, forwarder: PortForwarder, ssh: SSHController) {
        self.device = device
        self.forwarder = forwarder
        self.ssh = ssh
    }

    func close() {
        ssh.close()
        forwarder.close()
    }
}

enum DeviceConnector {
    /// 选择设备：空 = 第一台；纯数字 = 序号（从 1 开始）；否则按 UDID 或 UDID 后缀匹配。
    static func pick(_ devices: [MuxDevice], selector: String?) throws -> MuxDevice {
        guard !devices.isEmpty else {
            throw SupervisorError.message("未检测到 iOS 设备。请用 USB 数据线连接手机并解锁屏幕。")
        }
        guard let selector = selector, !selector.isEmpty else {
            return devices[0]
        }
        let text = selector.trimmingCharacters(in: .whitespacesAndNewlines)
        if let index = Int(text), index >= 1, index <= devices.count {
            return devices[index - 1]
        }
        if let exact = devices.first(where: { $0.udid == text }) {
            return exact
        }
        if let suffix = devices.first(where: { $0.udid.hasSuffix(text) }) {
            return suffix
        }
        if Int(text) != nil {
            throw SupervisorError.message("设备序号 \(text) 超出范围（当前共检测到 \(devices.count) 台设备）")
        }
        throw SupervisorError.message("找不到设备：\(text)（可用 list 命令查看已连接设备）")
    }

    /// 连接设备并建立 SSH 会话；失败抛出带中文说明的 SupervisorError。
    static func openSession(selector: String?, password: String, port: Int = 22, backupRoot: URL? = nil) throws -> DeviceSession {
        let devices: [MuxDevice]
        do {
            devices = try MuxClient.listDevices()
        } catch {
            throw SupervisorError.message("读取 USB 设备列表失败：\(error.localizedDescription)")
        }
        let device = try pick(devices, selector: selector)

        let probe = MuxClient.probeDevicePort(deviceID: device.deviceID, port: port)
        if !probe.ok {
            throw SupervisorError.message(SSHController.portHint + "\n\n（底层信息：\(probe.message)）")
        }

        guard let forwarder = PortForwarder(deviceID: device.deviceID, remotePort: port) else {
            throw SupervisorError.message("无法在本地建立端口转发（PortForwarder 初始化失败）。")
        }
        let ssh = SSHController(port: forwarder.localPort, password: password)
        let (connected, errorMessage) = ssh.connect()
        if !connected {
            ssh.cleanup()
            forwarder.close()
            throw SupervisorError.message(errorMessage)
        }
        return DeviceSession(device: device, forwarder: forwarder, ssh: ssh)
    }
}
