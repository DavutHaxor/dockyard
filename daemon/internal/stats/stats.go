// Package stats turns raw Docker counters into per-container CPU, memory, and
// network samples for the API and WebSocket clients.
package stats

import (
	"context"
	"math"
	"sort"
	"sync"
	"time"

	"github.com/DavutHaxor/dockyard/daemon/internal/docker"
)

// Sample is one computed container stats point sent to clients.
type Sample struct {
	ContainerID             string    `json:"container_id"`
	Timestamp               time.Time `json:"timestamp"`
	CPUPercent              float64   `json:"cpu_percent"`
	MemoryUsedBytes         uint64    `json:"memory_used_bytes"`
	MemoryLimitBytes        uint64    `json:"memory_limit_bytes"`
	MemoryPercent           float64   `json:"memory_percent"`
	NetworkRxBytesPerSecond float64   `json:"network_rx_bytes_per_second"`
	NetworkTxBytesPerSecond float64   `json:"network_tx_bytes_per_second"`
	PIDs                    uint64    `json:"pids"`
}

// Collector polls running containers and keeps the previous raw sample so it
// can turn Docker's cumulative counters into rates.
type Collector struct {
	engine docker.Engine

	mu       sync.Mutex
	previous map[string]docker.ContainerStats
}

// NewCollector creates a collector backed by engine.
func NewCollector(engine docker.Engine) *Collector {
	return &Collector{engine: engine, previous: make(map[string]docker.ContainerStats)}
}

// Sample polls every running container. Containers that disappear or fail
// during the poll are skipped; their cached counters are pruned.
func (c *Collector) Sample(ctx context.Context) ([]Sample, error) {
	containers, err := c.engine.List(ctx)
	if err != nil {
		return nil, err
	}

	c.mu.Lock()
	defer c.mu.Unlock()

	active := make(map[string]struct{}, len(containers))
	samples := make([]Sample, 0, len(containers))

	for _, container := range containers {
		if container.State != "running" {
			continue
		}
		active[container.ID] = struct{}{}

		current, err := c.engine.Stats(ctx, container.ID)
		if err != nil {
			continue
		}

		previous, ok := c.previous[container.ID]
		sample := Sample{
			ContainerID:      container.ID,
			Timestamp:        current.Read,
			MemoryUsedBytes:  current.MemoryUsage,
			MemoryLimitBytes: current.MemoryLimit,
			PIDs:             current.PIDs,
		}
		if current.MemoryLimit > 0 {
			sample.MemoryPercent = math.Min(
				100,
				float64(current.MemoryUsage)/float64(current.MemoryLimit)*100,
			)
		}
		if ok {
			sample.CPUPercent = cpuPercent(previous, current)
			sample.NetworkRxBytesPerSecond, sample.NetworkTxBytesPerSecond = networkRates(previous, current)
		}

		c.previous[container.ID] = current
		samples = append(samples, sample)
	}

	for id := range c.previous {
		if _, ok := active[id]; !ok {
			delete(c.previous, id)
		}
	}

	sort.Slice(samples, func(i, j int) bool {
		return samples[i].ContainerID < samples[j].ContainerID
	})
	return samples, nil
}

func cpuPercent(previous, current docker.ContainerStats) float64 {
	if current.CPUUsage < previous.CPUUsage || current.SystemUsage <= previous.SystemUsage {
		return 0
	}
	cpuDelta := current.CPUUsage - previous.CPUUsage
	systemDelta := current.SystemUsage - previous.SystemUsage
	if systemDelta == 0 {
		return 0
	}
	return float64(cpuDelta) / float64(systemDelta) * float64(current.OnlineCPUs) * 100
}

func networkRates(previous, current docker.ContainerStats) (rx, tx float64) {
	seconds := current.Read.Sub(previous.Read).Seconds()
	if seconds <= 0 {
		return 0, 0
	}
	if current.NetworkRx >= previous.NetworkRx {
		rx = float64(current.NetworkRx-previous.NetworkRx) / seconds
	}
	if current.NetworkTx >= previous.NetworkTx {
		tx = float64(current.NetworkTx-previous.NetworkTx) / seconds
	}
	return rx, tx
}

// Store keeps the most recent stats sample per container.
type Store struct {
	mu     sync.RWMutex
	latest map[string]Sample
}

// NewStore creates an empty stats store.
func NewStore() *Store {
	return &Store{latest: make(map[string]Sample)}
}

// Set replaces the current snapshot with samples.
func (s *Store) Set(samples []Sample) {
	next := make(map[string]Sample, len(samples))
	for _, sample := range samples {
		next[sample.ContainerID] = sample
	}

	s.mu.Lock()
	s.latest = next
	s.mu.Unlock()
}

// Snapshot returns the latest samples sorted by container ID.
func (s *Store) Snapshot() []Sample {
	s.mu.RLock()
	defer s.mu.RUnlock()

	samples := make([]Sample, 0, len(s.latest))
	for _, sample := range s.latest {
		samples = append(samples, sample)
	}
	sort.Slice(samples, func(i, j int) bool {
		return samples[i].ContainerID < samples[j].ContainerID
	})
	return samples
}
