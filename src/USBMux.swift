import Foundation
import Darwin

// MARK: - 数据结构

struct MuxDevice: Equatable {
    let deviceID: Int
    let udid: String
    let connectionType: String

    var shortUDID: String { String(udid.suffix(6)) }
    var linkName: String { connectionType == "USB" ? "USB" : "Wi-Fi" }

    func label() -> String {
        return "设备 \(String(udid.prefix(8)))…\(shortUDID)（\(linkName)）"
    }
}

enum MuxError: LocalizedError {
    case system(String)
    case portRefused(Int32)

    var errorDescription: String? {
        switch self {
        case .system(let message):
            return message
        case .portRefused(let code):
            return "usbmuxd 拒绝连接设备端口：\(MuxClient.resultText(code))"
        }
    }
}

// MARK: - usbmuxd 客户端（与 macOS 自带的 /var/run/usbmuxd 通信）

enum MuxClient {
    static let socketPath = "/var/run/usbmuxd"

    static func resultText(_ code: Int32) -> String {
        switch code {
        case 0: return "成功"
        case 1: return "无效命令"
        case 2: return "设备不存在"
        case 3: return "连接被拒绝（设备上的端口没有服务在监听）"
        case 4: return "协议版本不支持"
        case 5: return "无效的键"
        default: return "错误码 \(code)"
        }
    }

    private static func errnoText(_ code: Int32 = errno) -> String {
        return String(cString: strerror(code))
    }

    // MARK: 底层 socket 读写

    private static func connectUnixSocket(timeout: TimeInterval) throws -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        if fd < 0 {
            throw MuxError.system("无法创建 socket：\(errnoText())")
        }
        var tv = timeval(tv_sec: Int(timeout), tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
        socketPath.withCString { cstr in
            withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
                ptr.withMemoryRebound(to: CChar.self, capacity: maxLen) { dst in
                    memset(dst, 0, maxLen)
                    _ = strlcpy(dst, cstr, maxLen)
                }
            }
        }
        let rc = withUnsafePointer(to: &addr) { ptr -> Int32 in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                connect(fd, sa, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        if rc != 0 {
            let e = errno
            close(fd)
            throw MuxError.system("无法连接 usbmuxd（\(socketPath)）：\(errnoText(e))")
        }
        return fd
    }

    private static func writeAll(_ fd: Int32, _ data: Data) throws {
        var offset = 0
        let total = data.count
        try data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard let base = raw.baseAddress else { return }
            while offset < total {
                let n = write(fd, base + offset, total - offset)
                if n <= 0 {
                    if n < 0 && errno == EINTR { continue }
                    throw MuxError.system("写入 usbmuxd 失败：\(errnoText())")
                }
                offset += n
            }
        }
    }

    private static func readExact(_ fd: Int32, _ count: Int) throws -> Data {
        var data = Data(count: count)
        var got = 0
        try data.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) in
            guard let base = raw.baseAddress else { return }
            while got < count {
                let n = read(fd, base + got, count - got)
                if n <= 0 {
                    if n < 0 && errno == EINTR { continue }
                    throw MuxError.system("读取 usbmuxd 响应失败（连接被关闭或超时）")
                }
                got += n
            }
        }
        return data
    }

    private static func leUInt32(_ data: Data, _ offset: Int) -> UInt32 {
        var value: UInt32 = 0
        let start = data.startIndex + offset
        for i in 0..<4 {
            value |= UInt32(data[start + i]) << (8 * UInt32(i))
        }
        return value
    }

    /// 发送一条 plist 消息并读回响应。返回的 fd 保持连接（Connect 成功后就是原始字节通道）。
    private static func plistRequest(_ payload: [String: Any], timeout: TimeInterval) throws -> (fd: Int32, response: [String: Any]) {
        let fd = try connectUnixSocket(timeout: timeout)
        do {
            let body = try PropertyListSerialization.data(fromPropertyList: payload, format: .xml, options: 0)
            var header = [UInt32](repeating: 0, count: 4)
            header[0] = UInt32(16 + body.count).littleEndian
            header[1] = UInt32(1).littleEndian   // 协议版本：plist
            header[2] = UInt32(8).littleEndian   // 消息类型：plist
            header[3] = UInt32(1).littleEndian   // tag
            var packet = header.withUnsafeBytes { Data($0) }
            packet.append(body)
            try writeAll(fd, packet)

            let headerData = try readExact(fd, 16)
            let length = Int(leUInt32(headerData, 0))
            let responseData = length > 16 ? try readExact(fd, length - 16) : Data()
            var response: [String: Any] = [:]
            if !responseData.isEmpty,
               let obj = try? PropertyListSerialization.propertyList(from: responseData, options: [], format: nil),
               let dict = obj as? [String: Any] {
                response = dict
            }
            return (fd, response)
        } catch {
            close(fd)
            throw error
        }
    }

    static func intValue(_ any: Any?) -> Int? {
        if let n = any as? NSNumber { return n.intValue }
        if let i = any as? Int { return i }
        if let s = any as? String { return Int(s) }
        return nil
    }

    // MARK: 对外接口

    /// 列出当前连接的设备；同一台手机的 USB / Wi-Fi 两条记录只保留优先的一条。
    static func listDevices() throws -> [MuxDevice] {
        let (fd, response) = try plistRequest([
            "ClientVersionString": "ios13-supervisor",
            "MessageType": "ListDevices",
            "ProgName": "ios13-supervisor",
            "kLibUSBMuxVersion": 3,
        ], timeout: 5)
        close(fd)

        guard let items = response["DeviceList"] as? [[String: Any]] else { return [] }
        var chosen: [String: MuxDevice] = [:]
        for item in items {
            if let type = item["MessageType"] as? String, type != "Attached" { continue }
            guard let props = item["Properties"] as? [String: Any] else { continue }
            let udid = (props["UDID"] as? String) ?? (props["SerialNumber"] as? String) ?? ""
            if udid.isEmpty { continue }
            guard let deviceID = intValue(item["DeviceID"]) ?? intValue(props["DeviceID"]) else { continue }
            let connectionType = (props["ConnectionType"] as? String) ?? "USB"
            let device = MuxDevice(deviceID: deviceID, udid: udid, connectionType: connectionType)
            if let old = chosen[udid] {
                if device.connectionType == "USB" && old.connectionType != "USB" {
                    chosen[udid] = device
                }
            } else {
                chosen[udid] = device
            }
        }
        let devices = chosen.values.sorted { a, b in
            let aUSB = a.connectionType == "USB"
            let bUSB = b.connectionType == "USB"
            if aUSB != bUSB { return aUSB }
            return a.udid < b.udid
        }
        return devices
    }

    /// 打开设备上的 TCP 端口，返回已连接的 socket fd；失败抛出 MuxError。
    static func openDevicePort(deviceID: Int, port: Int, timeout: TimeInterval = 5) throws -> Int32 {
        let (fd, response) = try plistRequest([
            "ClientVersionString": "ios13-supervisor",
            "MessageType": "Connect",
            "ProgName": "ios13-supervisor",
            "DeviceID": deviceID,
            "PortNumber": Int(UInt16(port).bigEndian),
            "kLibUSBMuxVersion": 3,
        ], timeout: timeout)
        let number = intValue(response["Number"]) ?? -1
        if number != 0 {
            close(fd)
            throw MuxError.portRefused(Int32(number))
        }
        return fd
    }

    /// 快速测试设备端口是否可达。
    static func probeDevicePort(deviceID: Int, port: Int) -> (ok: Bool, message: String) {
        do {
            let fd = try openDevicePort(deviceID: deviceID, port: port, timeout: 4)
            close(fd)
            return (true, "设备端口 \(port) 可达")
        } catch let error as MuxError {
            return (false, error.errorDescription ?? "\(error)")
        } catch {
            return (false, error.localizedDescription)
        }
    }
}

// MARK: - 本地端口转发（127.0.0.1:随机端口 -> usbmux -> 设备端口）

final class PortForwarder {
    let deviceID: Int
    let remotePort: Int
    let localPort: Int

    private var listenerFD: Int32 = -1
    private var stopped = false
    private let lock = NSLock()
    private var clientSockets: [Int32] = []
    private var deviceSockets: [Int32] = []

    init?(deviceID: Int, remotePort: Int = 22) {
        self.deviceID = deviceID
        self.remotePort = remotePort

        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &on, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let bindRC = withUnsafePointer(to: &addr) { ptr -> Int32 in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                bind(fd, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindRC == 0, listen(fd, 8) == 0 else {
            Darwin.close(fd)
            return nil
        }

        var bound = sockaddr_in()
        var boundLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameRC = withUnsafeMutablePointer(to: &bound) { ptr -> Int32 in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                getsockname(fd, sa, &boundLen)
            }
        }
        guard nameRC == 0 else {
            Darwin.close(fd)
            return nil
        }
        self.localPort = Int(UInt16(bigEndian: bound.sin_port))
        self.listenerFD = fd

        Thread.detachNewThread { [weak self] in
            self?.acceptLoop()
        }
    }

    private func acceptLoop() {
        while true {
            lock.lock()
            let stop = stopped
            lock.unlock()
            if stop { break }

            var addr = sockaddr_in()
            var len = socklen_t(MemoryLayout<sockaddr_in>.size)
            let client = withUnsafeMutablePointer(to: &addr) { ptr -> Int32 in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    accept(listenerFD, sa, &len)
                }
            }
            if client < 0 {
                if errno == EINTR { continue }
                if stopped || errno == EBADF || errno == EINVAL { break }
                usleep(20_000)
                continue
            }
            var on: Int32 = 1
            setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                self?.handleClient(client)
            }
        }
    }

    private func handleClient(_ client: Int32) {
        let deviceFD: Int32
        do {
            deviceFD = try MuxClient.openDevicePort(deviceID: deviceID, port: remotePort, timeout: 5)
        } catch {
            Darwin.close(client)
            return
        }
        lock.lock()
        clientSockets.append(client)
        deviceSockets.append(deviceFD)
        lock.unlock()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.pipe(from: client, to: deviceFD)
        }
        pipe(from: deviceFD, to: client)
        Darwin.close(client)
        Darwin.close(deviceFD)
    }

    private func pipe(from source: Int32, to destination: Int32) {
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            let n = buffer.withUnsafeMutableBytes { raw -> Int in
                read(source, raw.baseAddress, 65536)
            }
            if n <= 0 {
                if n < 0 && errno == EINTR { continue }
                break
            }
            var sent = 0
            while sent < n {
                let w = buffer.withUnsafeBytes { raw -> Int in
                    write(destination, raw.baseAddress! + sent, n - sent)
                }
                if w <= 0 {
                    if w < 0 && errno == EINTR { continue }
                    break
                }
                sent += w
            }
            if sent < n { break }
        }
        shutdown(destination, SHUT_WR)
    }

    func close() {
        lock.lock()
        stopped = true
        let clients = clientSockets
        let devices = deviceSockets
        clientSockets.removeAll()
        deviceSockets.removeAll()
        let listener = listenerFD
        lock.unlock()

        if listener >= 0 { Darwin.shutdown(listener, SHUT_RDWR); Darwin.close(listener) }
        for fd in clients { Darwin.close(fd) }
        for fd in devices { Darwin.close(fd) }
    }
}
