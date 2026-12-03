package stats

import (
	"context"
	"io"
	"strings"
	"testing"
	"time"

	"github.com/DavutHaxor/dockyard/daemon/internal/docker"
)

type fakeEngine struct {
	containers []docker.Container
	stats      map[string]docker.ContainerStats
	listErr    error
}

func (f *fakeEngine) List(context.Context) ([]docker.Container, error) {
	return f.containers, f.listErr
}

func (f *fakeEngine) Stats(_ context.Context, id string) (docker.ContainerStats, error) {
	return f.stats[id], nil
}

func (f *fakeEngine) Events(context.Context) (io.ReadCloser, error) {
	return io.NopCloser(strings.NewReader("")), nil
}

func (f *fakeEngine) Start(context.Context, string) error   { return nil }
func (f *fakeEngine) Stop(context.Context, string) error    { return nil }
func (f *fakeEngine) Restart(context.Context, string) error { return nil }
func (f *fakeEngine) Ping(context.Context) error            { return nil }

func (f *fakeEngine) Logs(context.Context, string, docker.LogOptions) (io.ReadCloser, error) {
	return io.NopCloser(strings.NewReader("")), nil
}

func TestCollectorComputesRates(t *testing.T) {
	base := time.Date(2026, 12, 1, 12, 0, 0, 0, time.UTC)
	engine := &fakeEngine{
		containers: []docker.Container{
			{ID: "a", State: "running"},
			{ID: "b", State: "exited"},
		},
		stats: map[string]docker.ContainerStats{
			"a": {
				ContainerID: "a",
				Read:        base,
				CPUUsage:    100,
				SystemUsage: 1000,
				OnlineCPUs:  2,
				MemoryUsage: 512,
				MemoryLimit: 1024,
				NetworkRx:   100,
				NetworkTx:   200,
				PIDs:        3,
			},
		},
	}
	collector := NewCollector(engine)

	first, err := collector.Sample(context.Background())
	if err != nil {
		t.Fatalf("Sample() error = %v", err)
	}
	if len(first) != 1 {
		t.Fatalf("Sample() returned %d samples, want 1 (stopped containers excluded)", len(first))
	}
	if first[0].ContainerID != "a" {
		t.Errorf("ContainerID = %q", first[0].ContainerID)
	}
	if first[0].CPUPercent != 0 || first[0].NetworkRxBytesPerSecond != 0 || first[0].NetworkTxBytesPerSecond != 0 {
		t.Errorf("first sample should have zero rates: %+v", first[0])
	}
	if first[0].MemoryPercent != 50 {
		t.Errorf("MemoryPercent = %v, want 50", first[0].MemoryPercent)
	}
	if first[0].PIDs != 3 || !first[0].Timestamp.Equal(base) {
		t.Errorf("unexpected sample: %+v", first[0])
	}

	engine.stats["a"] = docker.ContainerStats{
		ContainerID: "a",
		Read:        base.Add(time.Second),
		CPUUsage:    200,
		SystemUsage: 2000,
		OnlineCPUs:  2,
		MemoryUsage: 512,
		MemoryLimit: 1024,
		NetworkRx:   2148,
		NetworkTx:   1224,
		PIDs:        4,
	}

	second, err := collector.Sample(context.Background())
	if err != nil {
		t.Fatalf("Sample() error = %v", err)
	}
	if len(second) != 1 {
		t.Fatalf("Sample() returned %d samples, want 1", len(second))
	}
	if second[0].CPUPercent != 20 {
		t.Errorf("CPUPercent = %v, want 20", second[0].CPUPercent)
	}
	if second[0].NetworkRxBytesPerSecond != 2048 || second[0].NetworkTxBytesPerSecond != 1024 {
		t.Errorf("network rates = %v/%v, want 2048/1024", second[0].NetworkRxBytesPerSecond, second[0].NetworkTxBytesPerSecond)
	}
	if second[0].PIDs != 4 {
		t.Errorf("PIDs = %d, want 4", second[0].PIDs)
	}
}

func TestCollectorHandlesCounterReset(t *testing.T) {
	base := time.Date(2026, 12, 1, 12, 0, 0, 0, time.UTC)
	engine := &fakeEngine{
		containers: []docker.Container{{ID: "a", State: "running"}},
		stats: map[string]docker.ContainerStats{
			"a": {
				ContainerID: "a",
				Read:        base,
				CPUUsage:    1000,
				SystemUsage: 10000,
				OnlineCPUs:  1,
				NetworkRx:   5000,
				NetworkTx:   5000,
			},
		},
	}
	collector := NewCollector(engine)
	if _, err := collector.Sample(context.Background()); err != nil {
		t.Fatal(err)
	}

	engine.stats["a"] = docker.ContainerStats{
		ContainerID: "a",
		Read:        base.Add(time.Second),
		CPUUsage:    10,
		SystemUsage: 100,
		OnlineCPUs:  1,
		NetworkRx:   10,
		NetworkTx:   20,
	}
	samples, err := collector.Sample(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	if samples[0].CPUPercent != 0 {
		t.Errorf("CPUPercent = %v, want 0 after counter reset", samples[0].CPUPercent)
	}
	if samples[0].NetworkRxBytesPerSecond != 0 || samples[0].NetworkTxBytesPerSecond != 0 {
		t.Errorf("network rates = %v/%v, want zero after counter reset", samples[0].NetworkRxBytesPerSecond, samples[0].NetworkTxBytesPerSecond)
	}
}

func TestCollectorPrunesStoppedContainers(t *testing.T) {
	base := time.Date(2026, 12, 1, 12, 0, 0, 0, time.UTC)
	engine := &fakeEngine{
		containers: []docker.Container{{ID: "a", State: "running"}},
		stats: map[string]docker.ContainerStats{
			"a": {
				ContainerID: "a",
				Read:        base,
				CPUUsage:    100,
				SystemUsage: 1000,
				OnlineCPUs:  1,
				NetworkRx:   100,
				NetworkTx:   200,
			},
		},
	}
	collector := NewCollector(engine)
	if _, err := collector.Sample(context.Background()); err != nil {
		t.Fatal(err)
	}

	engine.containers = nil
	if samples, err := collector.Sample(context.Background()); err != nil || len(samples) != 0 {
		t.Fatalf("Sample() after stop = %v, %v; want empty", samples, err)
	}

	engine.containers = []docker.Container{{ID: "a", State: "running"}}
	engine.stats["a"] = docker.ContainerStats{
		ContainerID: "a",
		Read:        base.Add(2 * time.Second),
		CPUUsage:    300,
		SystemUsage: 3000,
		OnlineCPUs:  1,
		NetworkRx:   400,
		NetworkTx:   600,
	}
	samples, err := collector.Sample(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	if samples[0].CPUPercent != 0 || samples[0].NetworkRxBytesPerSecond != 0 {
		t.Errorf("previous counters were not pruned: %+v", samples[0])
	}
}

func TestStore(t *testing.T) {
	store := NewStore()
	store.Set([]Sample{
		{ContainerID: "b", CPUPercent: 20},
		{ContainerID: "a", CPUPercent: 10},
	})

	snapshot := store.Snapshot()
	if len(snapshot) != 2 || snapshot[0].ContainerID != "a" || snapshot[1].ContainerID != "b" {
		t.Fatalf("Snapshot() = %+v, want sorted by id", snapshot)
	}

	store.Set([]Sample{{ContainerID: "c", CPUPercent: 30}})
	snapshot = store.Snapshot()
	if len(snapshot) != 1 || snapshot[0].ContainerID != "c" {
		t.Fatalf("Snapshot() after replace = %+v", snapshot)
	}
}
