import Foundation

/// The terminal of the session, for example "/dev/ttys003". The hook has no terminal of its own, so this asks its parents.
func terminalDevice() -> String? {
    var pid = getppid()
    for _ in 0..<12 where pid > 1 {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&query, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let device = info.kp_eproc.e_tdev
        if device != -1, let name = devname(device, S_IFCHR) { return "/dev/" + String(cString: name) }
        pid = info.kp_eproc.e_ppid
    }
    return nil
}
