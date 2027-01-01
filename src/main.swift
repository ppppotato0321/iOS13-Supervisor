import AppKit

// 忽略 SIGPIPE：向已关闭的 socket 写入时不要杀掉进程
signal(SIGPIPE, SIG_IGN)

// 命令行模式（list / status / enable / disable / restore / backups / --help）
let cliArguments = Array(CommandLine.arguments.dropFirst())
if let exitCode = CLI.maybeRun(cliArguments) {
    exit(exitCode)
}

// 图形界面模式
let application = NSApplication.shared
let appDelegate = AppDelegate()
application.delegate = appDelegate
application.setActivationPolicy(.regular)
application.run()
