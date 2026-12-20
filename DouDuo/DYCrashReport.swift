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
        let line = "\(df.string(from: Date())) \(s)"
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

    static func install() {
        pathBuf = strdup(logURL.path)
        for sig in [SIGSEGV, SIGBUS, SIGABRT, SIGILL, SIGFPE, SIGTRAP] {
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
        while let p = vc?.presentedViewController { vc = p }
        return vc
    }
}

private func showReport(_ msg: String, crashed: Bool) {
    guard let host = DYCrashReport.topViewController() else { return }
    let c = UIViewController()
    c.title = crashed ? "上次崩溃记录" : "上次异常退出"
    let tv = UITextView()
    tv.translatesAutoresizingMaskIntoConstraints = false
    tv.font = UIFont.monospacedSystemFont(ofSize: 11, weight: .regular)
    tv.text = msg
    tv.isEditable = false
    tv.alwaysBounceVertical = true
    c.view.addSubview(tv)
    NSLayoutConstraint.activate([
        tv.leadingAnchor.constraint(equalTo: c.view.safeAreaLayoutGuide.leadingAnchor, constant: 8),
        tv.trailingAnchor.constraint(equalTo: c.view.safeAreaLayoutGuide.trailingAnchor, constant: -8),
        tv.topAnchor.constraint(equalTo: c.view.safeAreaLayoutGuide.topAnchor, constant: 8),
        tv.bottomAnchor.constraint(equalTo: c.view.safeAreaLayoutGuide.bottomAnchor, constant: -8),
    ])
    let nav = UINavigationController(rootViewController: c)
    c.navigationItem.leftBarButtonItem = UIBarButtonItem(title: "复制", style: .plain, primaryAction: UIAction { _ in
        UIPasteboard.general.string = msg
    })
    c.navigationItem.rightBarButtonItem = UIBarButtonItem(title: "关闭", style: .done, primaryAction: UIAction { _ in
        nav.dismiss(animated: true)
    })
    nav.modalPresentationStyle = .pageSheet
    host.present(nav, animated: true)
}
