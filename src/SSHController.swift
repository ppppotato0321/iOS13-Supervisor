import Foundation

// MARK: - 进程执行辅助

struct ProcResult {
    let code: Int32
    let out: Data
    let err: Data
}

private final class ResultBox {
    var out = Data()
    var err = Data()
}

/// 运行一个外部命令并等待结束（带超时）。超时返回 nil。
func runProcess(_ executable: String,
                _ arguments: [String],
                environment: [String: String]? = nil,
                stdinData: Data? = nil,
                timeout: TimeInterval = 30) -> ProcResult? {
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: executable)
    proc.arguments = arguments
    if let env = environment { proc.environment = env }

    let inPipe = Pipe()
    let outPipe = Pipe()
    let errPipe = Pipe()
    proc.standardInput = inPipe
    proc.standardOutput = outPipe
    proc.standardError = errPipe

    do {
        try proc.run()
    } catch {
        return nil
    }

    if let data = stdinData {
        inPipe.fileHandleForWriting.write(data)
    }
    try? inPipe.fileHandleForWriting.close()

    let box = ResultBox()
    let group = DispatchGroup()
    group.enter()
    DispatchQueue.global(qos: .utility).async {
        box.out = outPipe.fileHandleForReading.readDataToEndOfFile()
        group.leave()
    }
    group.enter()
    DispatchQueue.global(qos: .utility).async {
        box.err = errPipe.fileHandleForReading.readDataToEndOfFile()
        group.leave()
    }

    let deadline = Date().addingTimeInterval(timeout)
    while proc.isRunning && Date() < deadline {
        usleep(15_000)
    }
    if proc.isRunning {
        proc.terminate()
        usleep(200_000)
        if proc.isRunning {
            kill(proc.processIdentifier, SIGKILL)
        }
        _ = group.wait(timeout: .now() + 1)
        return nil
    }
    _ = group.wait(timeout: .now() + 5)
    return ProcResult(code: proc.terminationStatus, out: box.out, err: box.err)
}

// MARK: - SSH 控制

enum SSHError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

/// 通过系统自带的 /usr/bin/ssh 连接手机（密码认证），不依赖第三方库。
///
/// 原理与 sshpass 相同：设置 SSH_ASKPASS 指向一个只输出密码的小脚本，并设置 DISPLAY，
/// 让 ssh 在需要密码时自动调用该脚本。
/// 首次认证成功后建立 ControlMaster 后台主连接（ControlPersist），
/// 之后的命令 / 上传文件都通过 -S <socket> 复用这条主连接。
final class SSHController {
    static let portHint = """
    无法连接设备的 22 端口（SSH 未就绪）。
    请确认：
      1. 设备已经越狱，并且当前处于越狱环境（重启后需要重新打开 unc0ver 等工具激活越狱）；
      2. 已安装 OpenSSH（越狱后在 Cydia / Sileo 中搜索 OpenSSH 安装）；
      3. 数据线连接正常，设备已解锁。
    """

    static let authHint = """
    SSH 密码错误，登录被拒绝。
    root 默认密码是 alpine（如果改过密码，请填写修改后的密码）。
    """

    static let timeoutHint = "SSH 连接超时。请确认设备已解锁、越狱环境正常运行，然后重试。"

    let port: Int
    let user = "root"
    let host = "127.0.0.1"
    let sockPath: String

    private let password: String
    private let tmpDir: String
    private let askpassPath: String
    private let pwPath: String

    init(port: Int, password: String) {
        self.port = port
        self.password = password
        let token = String(UUID().uuidString.prefix(8))
        self.tmpDir = "/tmp/i13sup_\(token)"
        self.pwPath = tmpDir + "/pw"
        self.askpassPath = tmpDir + "/askpass.sh"
        self.sockPath = "/tmp/i13sup_\(getpid())_\(token).sock"

        let fm = FileManager.default
        try? fm.createDirectory(atPath: tmpDir, withIntermediateDirectories: true)
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tmpDir)

        _ = try? (password + "\n").write(toFile: pwPath, atomically: true, encoding: .utf8)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: pwPath)

        let script = "#!/bin/sh\ncat '\(pwPath.replacingOccurrences(of: "'", with: "'\\''"))'\n"
        _ = try? script.write(toFile: askpassPath, atomically: true, encoding: .utf8)
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: askpassPath)

        unlink(sockPath)
    }

    private func askpassEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["SSH_ASKPASS"] = askpassPath
        env["SSH_ASKPASS_REQUIRE"] = "force"   // OpenSSH 8.4+：即使有终端也强制走 askpass
        env["DISPLAY"] = ":0"
        env.removeValue(forKey: "SSH_AUTH_SOCK") // 不去尝试 ssh-agent 里的密钥
        return env
    }

    /// 建立 ControlMaster 主连接。成功返回 (true, "")，失败返回 (false, 中文说明)。
    func connect(timeout: TimeInterval = 25) -> (Bool, String) {
        let args = [
            "-F", "/dev/null",
            "-o", "StrictHostKeyChecking=no",
            "-o", "UserKnownHostsFile=/dev/null",
            "-o", "GlobalKnownHostsFile=/dev/null",
            "-o", "LogLevel=ERROR",
            "-o", "ConnectTimeout=8",
            "-o", "PubkeyAuthentication=no",
            "-o", "PreferredAuthentications=password,keyboard-interactive",
            "-o", "NumberOfPasswordPrompts=1",
            "-o", "ControlMaster=yes",
            "-o", "ControlPath=\(sockPath)",
            "-o", "ControlPersist=300",
            "-p", String(port),
            "\(user)@\(host)",
            "echo __I13SUP_CONNECTED__",
        ]
        guard let result = runProcess("/usr/bin/ssh", args, environment: askpassEnvironment(), timeout: timeout) else {
            return (false, SSHController.timeoutHint)
        }

        let out = String(decoding: result.out, as: UTF8.self)
        let err = String(decoding: result.err, as: UTF8.self)
        if result.code == 0 && out.contains("__I13SUP_CONNECTED__") {
            return (true, "")
        }

        let low = (err + "\n" + out).lowercased()
        if low.contains("permission denied") || low.contains("authentication failed") {
            return (false, SSHController.authHint)
        }
        if low.contains("connection refused") || low.contains("connection reset") || low.contains("connection closed") {
            return (false, SSHController.portHint)
        }
        if low.contains("timed out") || low.contains("timeout") {
            return (false, SSHController.timeoutHint)
        }
        let detail = err.trimmingCharacters(in: .whitespacesAndNewlines)
        return (false, "SSH 连接失败：\(detail.isEmpty ? "ssh 退出码 \(result.code)" : detail)")
    }

    func isAlive() -> Bool {
        return FileManager.default.fileExists(atPath: sockPath)
    }

    private func muxArgs() -> [String] {
        return [
            "-F", "/dev/null",
            "-S", sockPath,
            "-o", "LogLevel=ERROR",
            "-p", String(port),
            "\(user)@\(host)",
        ]
    }

    /// 执行远程命令，返回 (returncode, stdout, stderr)。
    func run(_ command: String, timeout: TimeInterval = 25) throws -> ProcResult {
        guard let result = runProcess("/usr/bin/ssh", muxArgs() + [command], timeout: timeout) else {
            throw SSHError.message("执行远程命令超时")
        }
        return result
    }

    /// 把 bytes 写到设备上的 remotePath（通过 ssh 的 stdin）。
    func writeFile(_ remotePath: String, data: Data, timeout: TimeInterval = 25) throws -> (code: Int32, stderr: String) {
        let escaped = remotePath.replacingOccurrences(of: "'", with: "'\\''")
        guard let result = runProcess("/usr/bin/ssh", muxArgs() + ["cat > '\(escaped)'"], stdinData: data, timeout: timeout) else {
            throw SSHError.message("上传文件超时：\(remotePath)")
        }
        return (result.code, String(decoding: result.err, as: UTF8.self))
    }

    /// 关闭 ControlMaster 并清理临时文件。
    func close() {
        if FileManager.default.fileExists(atPath: sockPath) {
            _ = runProcess("/usr/bin/ssh", [
                "-F", "/dev/null",
                "-S", sockPath,
                "-O", "exit",
                "-p", String(port),
                "\(user)@\(host)",
            ], timeout: 5)
        }
        cleanup()
    }

    /// 只清理本地临时文件（不发送 -O exit）。
    func cleanup() {
        unlink(sockPath)
        try? FileManager.default.removeItem(atPath: tmpDir)
    }
}
