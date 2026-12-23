//go:build !linux

package tsubasa

import "github.com/hurried9326/mcui/internal/agent/core"

// Gateway mode is Linux-only; nothing to remount elsewhere.
func ensureProcSysWritable(*core.RingLog) {}
