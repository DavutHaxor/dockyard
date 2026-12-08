package main

import (
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"log/slog"
	"net"
	"net/http"
	"os"
	"os/signal"
	"reflect"
	"syscall"
	"time"

	"github.com/DavutHaxor/dockyard/daemon/internal/api"
	"github.com/DavutHaxor/dockyard/daemon/internal/auth"
	"github.com/DavutHaxor/dockyard/daemon/internal/config"
	"github.com/DavutHaxor/dockyard/daemon/internal/docker"
	"github.com/DavutHaxor/dockyard/daemon/internal/metrics"
	"github.com/DavutHaxor/dockyard/daemon/internal/processes"
	"github.com/DavutHaxor/dockyard/daemon/internal/stats"
	"github.com/DavutHaxor/dockyard/daemon/internal/store"
	"github.com/DavutHaxor/dockyard/daemon/internal/ws"
)

func main() {
	healthcheck := flag.Bool("healthcheck", false, "probe the local daemon and exit")
	flag.Parse()
	if *healthcheck {
		os.Exit(runHealthcheck())
	}
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, "dockyardd:", err)
		os.Exit(1)
	}
}

func run() error {
	logger := slog.New(slog.NewJSONHandler(os.Stdout, &slog.HandlerOptions{Level: slog.LevelInfo}))
	slog.SetDefault(logger)

	cfg, err := config.Load()
	if err != nil {
		return err
	}

	engine, err := docker.New(cfg.DockerHost)
	if err != nil {
		return err
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	authManager := auth.New(cfg.AdminToken, cfg.TokenTTL)
	samples := store.New(cfg.HistorySize)
	collector := metrics.NewCollector(cfg.ProcPath, cfg.DiskPath)
	processCollector := processes.NewCollector(cfg.ProcPath)
	processStore := processes.NewStore()
	statsStore := stats.NewStore()
	statsCollector := stats.NewCollector(engine)
	hub := ws.NewHub(logger, cfg.AllowedOrigins...)
	defer hub.Close()

	pingCtx, cancelPing := context.WithTimeout(ctx, 5*time.Second)
	if err := engine.Ping(pingCtx); err != nil {
		logger.Warn("docker engine is not reachable; Docker-based features will stay empty until it is", "error", err)
	} else {
		logger.Info("docker engine connected", "host", cfg.DockerHost)
	}
	cancelPing()

	if sample, err := collector.Sample(); err != nil {
		logger.Warn("initial metrics sample failed", "error", err)
	} else {
		samples.Add(sample)
	}
	if snapshot, err := processCollector.Sample(); err != nil {
		logger.Warn("initial process sample failed", "error", err)
	} else {
		processStore.Set(snapshot)
	}

	go collectMetrics(ctx, logger, collector, samples, hub, cfg.MetricsInterval)
	go collectProcesses(ctx, logger, processCollector, processStore, hub, cfg.MetricsInterval)
	go watchContainers(ctx, logger, engine, hub, cfg.ContainerPollInterval)
	go watchDockerEvents(ctx, logger, engine, hub)
	go collectContainerStats(ctx, logger, statsCollector, statsStore, hub, cfg.StatsInterval)

	server := &http.Server{
		Addr:              cfg.Addr,
		Handler:           api.New(engine, authManager, samples, statsStore, processStore, hub, logger).Handler(),
		ReadHeaderTimeout: 10 * time.Second,
		IdleTimeout:       120 * time.Second,
		// WriteTimeout stays zero: WebSocket writes carry their own deadlines.
	}

	serverErr := make(chan error, 1)
	go func() {
		logger.Info("dockyardd listening", "addr", cfg.Addr)
		if cfg.TLSCertFile != "" {
			serverErr <- server.ListenAndServeTLS(cfg.TLSCertFile, cfg.TLSKeyFile)
			return
		}
		serverErr <- server.ListenAndServe()
	}()

	select {
	case err := <-serverErr:
		if err != nil && !errors.Is(err, http.ErrServerClosed) {
			return err
		}
		return nil
	case <-ctx.Done():
		logger.Info("shutting down")
	}

	hub.Close()
	shutdownCtx, cancelShutdown := context.WithTimeout(context.Background(), cfg.ShutdownTimeout)
	defer cancelShutdown()
	if err := server.Shutdown(shutdownCtx); err != nil {
		_ = server.Close()
		return fmt.Errorf("shutdown: %w", err)
	}
	return nil
}

func collectProcesses(ctx context.Context, logger *slog.Logger, collector *processes.Collector, processStore *processes.Store, hub *ws.Hub, interval time.Duration) {
	ticker := time.NewTicker(interval)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			snapshot, err := collector.Sample()
			if err != nil {
				logger.Warn("collect processes", "error", err)
				continue
			}
			processStore.Set(snapshot)
			hub.Broadcast("processes", snapshot)
		}
	}
}

func collectMetrics(ctx context.Context, logger *slog.Logger, collector *metrics.Collector, samples *store.Store, hub *ws.Hub, interval time.Duration) {
	ticker := time.NewTicker(interval)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			sample, err := collector.Sample()
			if err != nil {
				logger.Warn("collect metrics", "error", err)
				continue
			}
			samples.Add(sample)
			hub.Broadcast("metrics", sample)
		}
	}
}

func collectContainerStats(ctx context.Context, logger *slog.Logger, collector *stats.Collector, statsStore *stats.Store, hub *ws.Hub, interval time.Duration) {
	var lastErr string

	refresh := func() {
		// Docker can take a moment per container; cap the whole pass so a
		// stalled engine cannot block collection forever.
		reqCtx, cancel := context.WithTimeout(ctx, 30*time.Second)
		samples, err := collector.Sample(reqCtx)
		cancel()
		if err != nil {
			// Log repeated failures once, not every poll.
			if err.Error() == lastErr {
				return
			}
			lastErr = err.Error()
			if docker.IsUnavailable(err) {
				logger.Warn("docker unavailable; container stats will stay empty", "error", err)
			} else {
				logger.Warn("collect container stats", "error", err)
			}
			// Drop stale samples so clients do not keep showing containers
			// that can no longer be reached.
			statsStore.Set(nil)
			hub.Broadcast("container_stats", []stats.Sample{})
			return
		}
		if lastErr != "" {
			logger.Info("docker container stats collection recovered")
			lastErr = ""
		}
		statsStore.Set(samples)
		hub.Broadcast("container_stats", samples)
	}

	refresh()
	ticker := time.NewTicker(interval)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			refresh()
		}
	}
}

func watchContainers(ctx context.Context, logger *slog.Logger, engine docker.Engine, hub *ws.Hub, interval time.Duration) {
	var (
		last    []docker.Container
		lastErr string
	)

	refresh := func() {
		reqCtx, cancel := context.WithTimeout(ctx, 10*time.Second)
		containers, err := engine.List(reqCtx)
		cancel()
		if err != nil {
			// Log repeated failures once, not every poll.
			if err.Error() != lastErr {
				if docker.IsUnavailable(err) {
					logger.Warn("docker unavailable; container list will stay empty", "error", err)
				} else {
					logger.Warn("watch containers", "error", err)
				}
				lastErr = err.Error()
				if docker.IsUnavailable(err) && len(last) > 0 {
					last = []docker.Container{}
					hub.Broadcast("containers", last)
				}
			}
			return
		}
		if lastErr != "" {
			logger.Info("docker container list recovered")
			lastErr = ""
		}
		if reflect.DeepEqual(containers, last) {
			return
		}
		last = containers
		hub.Broadcast("containers", containers)
	}

	refresh()
	ticker := time.NewTicker(interval)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			refresh()
		}
	}
}

func watchDockerEvents(ctx context.Context, logger *slog.Logger, engine docker.Engine, hub *ws.Hub) {
	var lastErr string

	for {
		if ctx.Err() != nil {
			return
		}

		stream, err := engine.Events(ctx)
		if err != nil {
			if err.Error() != lastErr {
				if docker.IsUnavailable(err) {
					logger.Info("docker unavailable; container events are disabled", "error", err)
				} else {
					logger.Warn("watch Docker events", "error", err)
				}
				lastErr = err.Error()
			}
		} else {
			decoder := json.NewDecoder(stream)
			for {
				var event docker.Event
				if err := decoder.Decode(&event); err != nil {
					if !errors.Is(err, io.EOF) && ctx.Err() == nil && err.Error() != lastErr {
						logger.Warn("read Docker event", "error", err)
						lastErr = err.Error()
					}
					break
				}
				lastErr = ""

				if event.Type != "container" {
					continue
				}
				switch event.Action {
				case "start", "stop", "die":
				default:
					continue
				}

				timestamp := time.Unix(event.Time, 0).UTC()
				if event.TimeNano > 0 {
					timestamp = time.Unix(0, event.TimeNano).UTC()
				}
				name := event.Actor.Attributes["name"]
				hub.Broadcast("container_event", map[string]any{
					"timestamp":      timestamp,
					"action":         event.Action,
					"container_id":   event.Actor.ID,
					"container_name": name,
				})
			}
			_ = stream.Close()
		}

		timer := time.NewTimer(2 * time.Second)
		select {
		case <-ctx.Done():
			timer.Stop()
			return
		case <-timer.C:
		}
	}
}

func runHealthcheck() int {
	addr := os.Getenv("DOCKYARD_ADDR")
	if addr == "" {
		addr = "127.0.0.1:8080"
	}
	host, port, err := net.SplitHostPort(addr)
	if err != nil {
		fmt.Fprintln(os.Stderr, "healthcheck: invalid DOCKYARD_ADDR:", err)
		return 1
	}
	if host == "" || host == "0.0.0.0" || host == "::" {
		host = "127.0.0.1"
	}

	conn, err := net.DialTimeout("tcp", net.JoinHostPort(host, port), 3*time.Second)
	if err != nil {
		fmt.Fprintln(os.Stderr, "healthcheck:", err)
		return 1
	}
	_ = conn.Close()
	return 0
}
