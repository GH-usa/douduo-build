import Foundation
import UIKit
import Darwin

// Diagnostic only: breadcrumb + crash capture for the iOS 17 backport build.
enum DYCrashReport {
    static let stepKey = "DYDiagLastStep"
    static let timeKey = "DYDiagLastTime"
    static let bgKey   = "DYDiagInBackground"

    static var logURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("dycrash.log")
    }

    static func append(_ s: String) {
        guard let d = s.data(using: .utf8) else { return }
        if let fh = try? FileHandle(forWritingTo: logURL) {
            fh.seekToEndOfFile(); fh.write(d); try? fh.close()
        } else {
            try? d.write(to: logURL)
        }
    }

    static func mark(_ s: String) {
        let df = DateFormatter(); df.dateFormat = "HH:mm:ss"
        let line = "\(df.string(from: Date())) \(s) [\(mem())]"
        UserDefaults.standard.set(line, forKey: stepKey)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: timeKey)
        syncStep(line)
        append("STEP " + line + "\n")
        NSLog("[DYDiag] %@", line)
    }

    fileprivate static var stepBuf = [CChar](repeating: 0, count: 256)
    fileprivate static var pathBuf: UnsafeMutablePointer<CChar>?

    static func syncStep(_ s: String) {
        var i = 0
        for b in s.utf8.prefix(240) {
            if i < 254 { stepBuf[i] = CChar(bitPattern: b); i += 1 }
        }
        stepBuf[i] = 0
    }

    static func mem() -> String {
        var used = 0.0
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) { p -> kern_return_t in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { q in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), q, &count)
            }
        }
        if kr == KERN_SUCCESS { used = Double(info.phys_footprint) / 1048576.0 }
        return String(format: "%.0fMB", used)
    }

    static func install() {
        pathBuf = strdup(logURL.path)
        for sig in [SIGSEGV, SIGBUS, SIGABRT, SIGILL, SIGFPE, SIGTRAP, SIGTERM, SIGHUP, SIGINT] {
            signal(sig, dySignalHandler)
        }
        NSSetUncaughtExceptionHandler { ex in
            var txt = "EXCEPTION \(ex.name.rawValue): \(ex.reason ?? "-")\n"
            txt += ex.callStackSymbols.prefix(40).joined(separator: "\n") + "\n"
            DYCrashReport.append(txt)
            DYCrashReport.syncStep("EXC \(ex.name.rawValue)")
        }
        append("==== LAUNCH \(Date()) ====\n")
    }

    static var beatTimer: DispatchSourceTimer?
    static var beatTag = ""

    static func stamp() -> String {
        let df = DateFormatter(); df.dateFormat = "HH:mm:ss.SSS"
        return df.string(from: Date())
    }

    static func startBeat(_ tag: String) {
        beatTag = tag
        if beatTimer == nil {
            let q = DispatchQueue(label: "dy.beat", qos: .background)
            let t = DispatchSource.makeTimerSource(queue: q)
            t.schedule(deadline: .now() + 0.4, repeating: 0.4)
            t.setEventHandler {
                DYCrashReport.append("BEAT \(DYCrashReport.stamp()) bg-\(DYCrashReport.beatTag)\n")
            }
            t.resume()
            beatTimer = t
            beatLoop(0)
        }
    }

    static func beatLoop(_ n: Int) {
        guard beatTimer != nil, n < 150 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            DYCrashReport.append("BEAT \(DYCrashReport.stamp()) main-\(DYCrashReport.beatTag)\n")
            DYCrashReport.beatLoop(n + 1)
        }
    }

    static func stopBeat() {
        beatTimer?.cancel()
        beatTimer = nil
    }
}

private func dySignalHandler(_ sig: Int32) {
    if let p = DYCrashReport.pathBuf {
        let fd = open(p, O_WRONLY | O_CREAT | O_APPEND, 0o644)
        if fd >= 0 {
            var tmp = [CChar](repeating: 0, count: 64)
            var i = 0
            for b in "CRASH signal=".utf8 { tmp[i] = CChar(bitPattern: b); i += 1 }
            var v = sig
            if v == 0 { tmp[i] = 48; i += 1 }
            var digs = [CChar]()
            while v > 0 { digs.append(CChar(bitPattern: 48 + UInt8(v % 10))); v /= 10 }
            for d in digs.reversed() { tmp[i] = d; i += 1 }
            tmp[i] = 10; i += 1
            _ = write(fd, tmp, i)
            let st = DYCrashReport.stepBuf
            _ = write(fd, st, strlen(st))
            var nl: CChar = 10
            _ = write(fd, &nl, 1)
            close(fd)
        }
    }
    signal(sig, SIG_DFL)
    raise(sig)
}

extension DYCrashReport {
    static func setBackground(_ b: Bool) {
        UserDefaults.standard.set(b, forKey: bgKey)
        mark(b ? "app-enter-background" : "app-foreground")
    }

    static func presentReportIfNeeded() {
        let raw = (try? String(contentsOf: logURL, encoding: .utf8)) ?? ""
        let crashed = raw.contains("CRASH signal=") || raw.contains("EXCEPTION ")
        let last = UserDefaults.standard.string(forKey: stepKey) ?? "-"
        let lastAt = UserDefaults.standard.double(forKey: timeKey)
        let recent = Date().timeIntervalSince1970 - lastAt < 900
        guard crashed || (recent && last.contains("author")) else { return }
        let tail = raw.split(separator: "\n").suffix(28).joined(separator: "\n")
        let msg = "最后一步: " + last + "\n\n" + (tail.isEmpty ? "(无崩溃记录)" : tail)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            showReport(msg, crashed: crashed)
        }
        UserDefaults.standard.set(true, forKey: bgKey)
        if crashed { try? "".write(to: logURL, atomically: true, encoding: .utf8) }
    }

    static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var vc = scene?.windows.first(where: { $0.isKeyWindow })?.rootViewController
        if vc == nil { vc = scene?.windows.first?.rootViewController }
        if vc == nil { vc = UIApplication.shared.windows.first(where: { $0.isKeyWindow })?.rootViewController }
        while let p = vc?.presentedViewController { vc = p }
        return vc
    }
}

private func showReport(_ msg: String, crashed: Bool, attempt: Int = 0) {
    guard let host = DYCrashReport.topViewController(), host.view.window != nil, host.presentedViewController == nil else {
        if attempt < 10 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { showReport(msg, crashed: crashed, attempt: attempt + 1) }
        }
        return
    }
    let vc = DYCrashReportController(text: msg, crashed: crashed)
    let nav = UINavigationController(rootViewController: vc)
    nav.modalPresentationStyle = .pageSheet
    host.present(nav, animated: true)
}

final class DYCrashReportController: UIViewController {
    private let text: String
    private let crashed: Bool

    init(text: String, crashed: Bool) {
        self.text = text
        self.crashed = crashed
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { return nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        title = crashed ? "上次崩溃记录" : "上次异常退出"
        let tv = UITextView()
        tv.translatesAutoresizingMaskIntoConstraints = false
        tv.font = UIFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        tv.text = text
        tv.isEditable = false
        tv.alwaysBounceVertical = true
        view.addSubview(tv)
        NSLayoutConstraint.activate([
            tv.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 8),
            tv.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -8),
            tv.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            tv.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8),
        ])
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "复制", style: .plain, target: self, action: #selector(copyText))
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "关闭", style: .done, target: self, action: #selector(closeSelf))
    }

    @objc private func copyText() {
        UIPasteboard.general.string = text
    }

    @objc private func closeSelf() {
        dismiss(animated: true)
    }
}
