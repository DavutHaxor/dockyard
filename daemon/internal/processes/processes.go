// Package processes samples process resource usage from a Linux procfs mount.
package processes

import (
	"fmt"
	"io"
	"math"
	"os"
	"os/user"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"sync"
)

const (
	linuxClockTicksPerSecond = 100
	maxCommandBytes          = 4096
)

// Process is one host process snapshot sent to API clients.
type Process struct {
	PID            int     `json:"pid"`
	User           string  `json:"user"`
	Command        string  `json:"command"`
	RuntimeSeconds float64 `json:"runtime_seconds"`
	CPUPercent     float64 `json:"cpu_percent"`
	MemoryBytes    uint64  `json:"memory_bytes"`
	MemoryPercent  float64 `json:"memory_percent"`
}

type cpuTimes struct {
	total uint64
	count int
}

type previousProcess struct {
	cpuTicks   uint64
	startTicks uint64
}

// Collector samples process information from procPath, normally /proc.
type Collector struct {
	procPath string

	mu       sync.Mutex
	previous map[int]previousProcess
	users    map[uint32]string
	prevCPU  cpuTimes
}

// NewCollector creates a procfs-backed process collector.
func NewCollector(procPath string) *Collector {
	return &Collector{
		procPath: procPath,
		previous: make(map[int]previousProcess),
		users:    make(map[uint32]string),
	}
}

// Sample returns processes visible through procPath. Per-process files that
// disappear or are inaccessible during a scan are skipped.
func (c *Collector) Sample() ([]Process, error) {
	c.mu.Lock()
	defer c.mu.Unlock()

	cpuStat, err := os.ReadFile(filepath.Join(c.procPath, "stat"))
	if err != nil {
		return nil, fmt.Errorf("read proc stat: %w", err)
	}
	currentCPU, err := parseCPUTimes(cpuStat)
	if err != nil {
		return nil, err
	}

	meminfo, err := os.ReadFile(filepath.Join(c.procPath, "meminfo"))
	if err != nil {
		return nil, fmt.Errorf("read proc meminfo: %w", err)
	}
	memoryTotal, err := parseMemoryTotal(meminfo)
	if err != nil {
		return nil, err
	}

	uptimeRaw, err := os.ReadFile(filepath.Join(c.procPath, "uptime"))
	if err != nil {
		return nil, fmt.Errorf("read proc uptime: %w", err)
	}
	uptimeFields := strings.Fields(string(uptimeRaw))
	if len(uptimeFields) == 0 {
		return nil, fmt.Errorf("parse proc uptime: empty file")
	}
	uptime, err := strconv.ParseFloat(uptimeFields[0], 64)
	if err != nil {
		return nil, fmt.Errorf("parse proc uptime: %w", err)
	}

	entries, err := os.ReadDir(c.procPath)
	if err != nil {
		return nil, fmt.Errorf("read proc directory: %w", err)
	}

	systemDelta := uint64(0)
	if currentCPU.total >= c.prevCPU.total {
		systemDelta = currentCPU.total - c.prevCPU.total
	}
	processes := make([]Process, 0, len(entries))
	nextPrevious := make(map[int]previousProcess, len(entries))

	for _, entry := range entries {
		pid, err := strconv.Atoi(entry.Name())
		if err != nil || pid <= 0 || !entry.IsDir() {
			continue
		}

		process, counters, ok := c.readProcess(pid, uptime, memoryTotal)
		if !ok {
			continue
		}
		if previous, found := c.previous[pid]; found &&
			previous.startTicks == counters.startTicks &&
			systemDelta > 0 &&
			counters.cpuTicks >= previous.cpuTicks {
			process.CPUPercent = round(
				float64(counters.cpuTicks-previous.cpuTicks) /
					float64(systemDelta) *
					float64(currentCPU.count) * 100,
			)
		}
		nextPrevious[pid] = counters
		processes = append(processes, process)
	}

	c.previous = nextPrevious
	c.prevCPU = currentCPU
	sort.Slice(processes, func(i, j int) bool {
		if processes[i].CPUPercent != processes[j].CPUPercent {
			return processes[i].CPUPercent > processes[j].CPUPercent
		}
		if processes[i].MemoryBytes != processes[j].MemoryBytes {
			return processes[i].MemoryBytes > processes[j].MemoryBytes
		}
		return processes[i].PID < processes[j].PID
	})
	return processes, nil
}

func (c *Collector) readProcess(pid int, uptime float64, memoryTotal uint64) (Process, previousProcess, bool) {
	dir := filepath.Join(c.procPath, strconv.Itoa(pid))
	statRaw, err := os.ReadFile(filepath.Join(dir, "stat"))
	if err != nil {
		return Process{}, previousProcess{}, false
	}
	name, counters, rssPages, err := parseProcessStat(statRaw)
	if err != nil {
		return Process{}, previousProcess{}, false
	}

	statusRaw, err := os.ReadFile(filepath.Join(dir, "status"))
	if err != nil {
		return Process{}, previousProcess{}, false
	}
	uid, err := parseUID(statusRaw)
	if err != nil {
		return Process{}, previousProcess{}, false
	}

	command := name
	if raw, err := readCommandLine(filepath.Join(dir, "cmdline")); err == nil && len(raw) > 0 {
		command = strings.TrimSpace(strings.ReplaceAll(string(raw), "\x00", " "))
	}
	if len(command) > maxCommandBytes {
		command = command[:maxCommandBytes]
	}

	runtimeSeconds := uptime - float64(counters.startTicks)/linuxClockTicksPerSecond
	if runtimeSeconds < 0 {
		runtimeSeconds = 0
	}
	memoryBytes := uint64(rssPages) * uint64(os.Getpagesize())
	memoryPercent := 0.0
	if memoryTotal > 0 {
		memoryPercent = round(float64(memoryBytes) / float64(memoryTotal) * 100)
	}

	return Process{
		PID:            pid,
		User:           c.username(uid),
		Command:        command,
		RuntimeSeconds: round(runtimeSeconds),
		MemoryBytes:    memoryBytes,
		MemoryPercent:  memoryPercent,
	}, counters, true
}

func (c *Collector) username(uid uint32) string {
	if name, ok := c.users[uid]; ok {
		return name
	}
	id := strconv.FormatUint(uint64(uid), 10)
	account, err := user.LookupId(id)
	if err == nil && account.Username != "" {
		c.users[uid] = account.Username
		return account.Username
	}
	c.users[uid] = id
	return id
}

func readCommandLine(path string) ([]byte, error) {
	file, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer file.Close()

	buffer, err := io.ReadAll(io.LimitReader(file, maxCommandBytes+1))
	if err != nil {
		return nil, err
	}
	if len(buffer) > maxCommandBytes {
		buffer = buffer[:maxCommandBytes]
	}
	return buffer, nil
}

func parseCPUTimes(data []byte) (cpuTimes, error) {
	var result cpuTimes
	for _, line := range strings.Split(string(data), "\n") {
		if !strings.HasPrefix(line, "cpu ") {
			continue
		}
		fields := strings.Fields(line)[1:]
		if len(fields) < 4 {
			return cpuTimes{}, fmt.Errorf("parse proc stat: malformed cpu line")
		}
		for i, field := range fields {
			if i == 8 {
				break
			}
			value, err := strconv.ParseUint(field, 10, 64)
			if err != nil {
				return cpuTimes{}, fmt.Errorf("parse proc stat: %w", err)
			}
			result.total += value
		}
		continue
	}
	if result.total == 0 {
		return cpuTimes{}, fmt.Errorf("parse proc stat: cpu line not found")
	}
	for _, line := range strings.Split(string(data), "\n") {
		fields := strings.Fields(line)
		if len(fields) > 0 && strings.HasPrefix(fields[0], "cpu") {
			if _, err := strconv.Atoi(strings.TrimPrefix(fields[0], "cpu")); err == nil {
				result.count++
			}
		}
	}
	if result.count == 0 {
		result.count = 1
	}
	return result, nil
}

func parseMemoryTotal(data []byte) (uint64, error) {
	for _, line := range strings.Split(string(data), "\n") {
		fields := strings.Fields(line)
		if len(fields) < 2 || fields[0] != "MemTotal:" {
			continue
		}
		kilobytes, err := strconv.ParseUint(fields[1], 10, 64)
		if err != nil || kilobytes == 0 {
			return 0, fmt.Errorf("parse proc meminfo: invalid MemTotal")
		}
		return kilobytes * 1024, nil
	}
	return 0, fmt.Errorf("parse proc meminfo: MemTotal missing")
}

func parseUID(data []byte) (uint32, error) {
	for _, line := range strings.Split(string(data), "\n") {
		fields := strings.Fields(line)
		if len(fields) < 2 || fields[0] != "Uid:" {
			continue
		}
		uid, err := strconv.ParseUint(fields[1], 10, 32)
		if err != nil {
			return 0, fmt.Errorf("parse process uid: %w", err)
		}
		return uint32(uid), nil
	}
	return 0, fmt.Errorf("parse process status: Uid missing")
}

func parseProcessStat(data []byte) (string, previousProcess, int64, error) {
	raw := string(data)
	open := strings.IndexByte(raw, '(')
	close := strings.LastIndexByte(raw, ')')
	if open < 0 || close <= open {
		return "", previousProcess{}, 0, fmt.Errorf("parse process stat: malformed command name")
	}
	name := raw[open+1 : close]
	fields := strings.Fields(raw[close+1:])
	if len(fields) <= 21 {
		return "", previousProcess{}, 0, fmt.Errorf("parse process stat: missing fields")
	}
	userTicks, err := strconv.ParseUint(fields[11], 10, 64)
	if err != nil {
		return "", previousProcess{}, 0, fmt.Errorf("parse process user cpu: %w", err)
	}
	systemTicks, err := strconv.ParseUint(fields[12], 10, 64)
	if err != nil {
		return "", previousProcess{}, 0, fmt.Errorf("parse process system cpu: %w", err)
	}
	startTicks, err := strconv.ParseUint(fields[19], 10, 64)
	if err != nil {
		return "", previousProcess{}, 0, fmt.Errorf("parse process start time: %w", err)
	}
	rssPages, err := strconv.ParseInt(fields[21], 10, 64)
	if err != nil {
		return "", previousProcess{}, 0, fmt.Errorf("parse process resident memory: %w", err)
	}
	if rssPages < 0 {
		rssPages = 0
	}
	return name, previousProcess{
		cpuTicks:   userTicks + systemTicks,
		startTicks: startTicks,
	}, rssPages, nil
}

func round(value float64) float64 {
	if math.IsNaN(value) || math.IsInf(value, 0) {
		return 0
	}
	return math.Round(value*100) / 100
}

// Store holds the most recent process list.
type Store struct {
	mu        sync.RWMutex
	processes []Process
	ready     bool
}

// NewStore creates an empty process store.
func NewStore() *Store {
	return &Store{processes: []Process{}}
}

// Set replaces the current process snapshot.
func (s *Store) Set(processes []Process) {
	next := append([]Process(nil), processes...)
	s.mu.Lock()
	s.processes = next
	s.ready = true
	s.mu.Unlock()
}

// Snapshot returns a copy of the latest process list.
func (s *Store) Snapshot() []Process {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return append([]Process{}, s.processes...)
}

// Latest returns the latest process list and whether a sample is available.
func (s *Store) Latest() ([]Process, bool) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return append([]Process{}, s.processes...), s.ready
}
