//go:build linux

package tsubasa

import (
	"os"
	"syscall"

	"github.com/hurried9326/mcui/internal/agent/core"
)

// ensureProcSysWritable makes /proc/sys writable for gateway mode. Docker
// mounts /proc/sys read-only even with NET_ADMIN, so tsubasa-tun fails with
// "gateway setup: enable ip_forward: exit status 1". With SYS_ADMIN the
// remount succeeds; without it the failure is recorded in the core logs.
func ensureProcSysWritable(logs *core.RingLog) {
	if procSysWritable() {
		return
	}
	flags := uintptr(syscall.MS_REMOUNT | syscall.MS_NOSUID | syscall.MS_NODEV | syscall.MS_NOEXEC)
	if err := syscall.Mount("proc", "/proc/sys", "proc", flags, ""); err != nil {
		// Retry with a plain remount in case the original mount options differ.
		if err2 := syscall.Mount("proc", "/proc/sys", "proc", uintptr(syscall.MS_REMOUNT), ""); err2 != nil {
			if logs != nil {
				logs.Append("Tsubasa gateway: remount /proc/sys failed: " + err.Error())
			}
			return
		}
	}
	if !procSysWritable() && logs != nil {
		logs.Append("Tsubasa gateway: /proc/sys still read-only after remount")
	}
}

func procSysWritable() bool {
	f, err := os.OpenFile("/proc/sys/net/ipv4/ip_forward", os.O_WRONLY, 0)
	if err != nil {
		return false
	}
	_ = f.Close()
	return true
}
