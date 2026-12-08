package processes

import (
	"fmt"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
)

func TestCollectorSamplesHostProcesses(t *testing.T) {
	root := t.TempDir()
	writeProcFile(t, root, "stat", "cpu 100 0 50 850 0 0 0 0\ncpu0 50 0 25 425 0 0 0 0\ncpu1 50 0 25 425 0 0 0 0\n")
	writeProcFile(t, root, "meminfo", "MemTotal: 1000 kB\n")
	writeProcFile(t, root, "uptime", "1000.00 500.00\n")
	writeProcessFiles(t, root, 42, "worker (child)", 10, 2, 100, 2, "worker\x00--serve\x00")

	collector := NewCollector(root)
	first, err := collector.Sample()
	if err != nil {
		t.Fatal(err)
	}
	if len(first) != 1 {
		t.Fatalf("process count = %d, want 1", len(first))
	}
	if first[0].PID != 42 ||
		first[0].Command != "worker --serve" ||
		first[0].RuntimeSeconds != 999 ||
		first[0].CPUPercent != 0 ||
		first[0].MemoryBytes != 2*uint64(os.Getpagesize()) {
		t.Fatalf("first process sample = %+v", first[0])
	}

	writeProcFile(t, root, "stat", "cpu 200 0 50 850 0 0 0 0\ncpu0 100 0 25 425 0 0 0 0\ncpu1 100 0 25 425 0 0 0 0\n")
	writeProcFile(t, root, "uptime", "1001.00 500.00\n")
	writeProcessFiles(t, root, 42, "worker (child)", 15, 2, 100, 3, "worker\x00--serve\x00")
	second, err := collector.Sample()
	if err != nil {
		t.Fatal(err)
	}
	if len(second) != 1 {
		t.Fatalf("process count = %d, want 1", len(second))
	}
	if second[0].CPUPercent != 10 {
		t.Errorf("CPUPercent = %v, want 10", second[0].CPUPercent)
	}
	if second[0].MemoryBytes != 3*uint64(os.Getpagesize()) {
		t.Errorf("MemoryBytes = %d, want %d", second[0].MemoryBytes, 3*uint64(os.Getpagesize()))
	}
	if second[0].MemoryPercent <= 0 {
		t.Errorf("MemoryPercent = %v, want positive", second[0].MemoryPercent)
	}
}

func TestProcessStatHandlesClosingParenthesisInName(t *testing.T) {
	line := processStatLine(7, "name ) with parens", 20, 3, 100, 4)
	name, counters, rss, err := parseProcessStat([]byte(line))
	if err != nil {
		t.Fatal(err)
	}
	if name != "name ) with parens" {
		t.Errorf("name = %q", name)
	}
	if counters.cpuTicks != 23 || counters.startTicks != 100 || rss != 4 {
		t.Errorf("counters = %+v, rss = %d", counters, rss)
	}
}

func TestCollectorRejectsMissingHostMetrics(t *testing.T) {
	root := t.TempDir()
	if _, err := NewCollector(root).Sample(); err == nil {
		t.Fatal("Sample() error = nil, want missing proc stat error")
	}
}

func writeProcessFiles(t *testing.T, root string, pid int, name string, userTicks, systemTicks, startTicks uint64, rssPages int64, cmdline string) {
	t.Helper()
	dir := filepath.Join(root, fmt.Sprint(pid))
	if err := os.MkdirAll(dir, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "stat"), []byte(processStatLine(pid, name, userTicks, systemTicks, startTicks, rssPages)), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "status"), []byte("Name:\tworker\nUid:\t1000\t1000\t1000\t1000\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "cmdline"), []byte(cmdline), 0o600); err != nil {
		t.Fatal(err)
	}
}

func processStatLine(pid int, name string, userTicks, systemTicks, startTicks uint64, rssPages int64) string {
	fields := []string{
		"S", "1", "1", "1", "0", "-1", "0", "0", "0", "0", "0",
		strconv.FormatUint(userTicks, 10), strconv.FormatUint(systemTicks, 10),
		"0", "0", "20", "0", "1", "0", strconv.FormatUint(startTicks, 10),
		"1234", strconv.FormatInt(rssPages, 10),
	}
	return fmt.Sprintf("%d (%s) %s\n", pid, name, strings.Join(fields, " "))
}

func writeProcFile(t *testing.T, root, name, contents string) {
	t.Helper()
	if err := os.WriteFile(filepath.Join(root, name), []byte(contents), 0o600); err != nil {
		t.Fatal(err)
	}
}
