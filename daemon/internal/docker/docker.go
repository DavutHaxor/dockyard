// Package docker is a small client for the Docker Engine HTTP API.
//
// Only the operations Dockyard needs are implemented: listing containers and
// starting, stopping or restarting them. Talking HTTP directly keeps the
// daemon dependency-free and makes it easy to test with a fake socket.
package docker

import (
	"bufio"
	"context"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"
)

const userAgent = "dockyard/0.1"

// Container is the subset of container state the UI needs.
type Container struct {
	ID      string `json:"id"`
	Name    string `json:"name"`
	Image   string `json:"image"`
	State   string `json:"state"`
	Status  string `json:"status"`
	Created int64  `json:"created"`
	Ports   []Port `json:"ports"`
}

// Port describes a published or exposed container port.
type Port struct {
	IP          string `json:"ip,omitempty"`
	PrivatePort uint16 `json:"private_port"`
	PublicPort  uint16 `json:"public_port,omitempty"`
	Type        string `json:"type"`
}

// ContainerStats is one raw Docker stats sample. CPU and network counters are
// cumulative, so callers derive percentages and rates from consecutive
// samples.
type ContainerStats struct {
	ContainerID string
	Read        time.Time
	CPUUsage    uint64
	SystemUsage uint64
	OnlineCPUs  uint32
	MemoryUsage uint64
	MemoryLimit uint64
	NetworkRx   uint64
	NetworkTx   uint64
	PIDs        uint64
}

// LogOptions controls which part of a container's output is requested.
type LogOptions struct {
	// Tail is the number of lines to include before following.
	Tail int
	// Follow keeps the stream open for new output.
	Follow bool
}

// LogLine is one decoded line of container output.
type LogLine struct {
	Stream    string `json:"stream"`
	Timestamp string `json:"timestamp,omitempty"`
	Message   string `json:"message"`
}

// Event is one Docker Engine event from the events API.
type Event struct {
	Type     string     `json:"Type"`
	Action   string     `json:"Action"`
	Time     int64      `json:"time"`
	TimeNano int64      `json:"timeNano"`
	Actor    EventActor `json:"Actor"`
}

// EventActor identifies the object that produced an Engine event.
type EventActor struct {
	ID         string            `json:"ID"`
	Attributes map[string]string `json:"Attributes"`
}

// Engine is the container control surface used by the API and the watcher.
type Engine interface {
	List(ctx context.Context) ([]Container, error)
	Stats(ctx context.Context, id string) (ContainerStats, error)
	Events(ctx context.Context) (io.ReadCloser, error)
	Start(ctx context.Context, id string) error
	Stop(ctx context.Context, id string) error
	Restart(ctx context.Context, id string) error
	Logs(ctx context.Context, id string, options LogOptions) (io.ReadCloser, error)
	Ping(ctx context.Context) error
}

// APIError is a non-2xx response from the Docker Engine.
type APIError struct {
	StatusCode int
	Message    string
}

func (e *APIError) Error() string {
	if e.Message == "" {
		return fmt.Sprintf("docker: HTTP %d", e.StatusCode)
	}
	return fmt.Sprintf("docker: HTTP %d: %s", e.StatusCode, e.Message)
}

// IsNotFound reports whether err is a Docker "no such container" response.
func IsNotFound(err error) bool {
	var apiErr *APIError
	return errors.As(err, &apiErr) && apiErr.StatusCode == http.StatusNotFound
}

// IsUnavailable reports whether err means the Docker Engine could not be
// reached at all, for example because the socket or host is missing. Read-only
// callers treat this as "no containers" so the daemon can keep serving metrics
// and processes on hosts without Docker.
func IsUnavailable(err error) bool {
	var apiErr *APIError
	return err != nil && !errors.As(err, &apiErr)
}

// Client speaks the Docker Engine API over a Unix socket or verified HTTPS.
type Client struct {
	httpClient *http.Client
	baseURL    string
}

// New creates a client for a Unix socket or an HTTPS Docker endpoint.
func New(host string) (*Client, error) {
	switch {
	case strings.HasPrefix(host, "unix://"):
		socket := strings.TrimPrefix(host, "unix://")
		if socket == "" {
			return nil, errors.New("docker: unix socket path is empty")
		}
		transport := &http.Transport{
			DialContext: func(ctx context.Context, _, _ string) (net.Conn, error) {
				var dialer net.Dialer
				return dialer.DialContext(ctx, "unix", socket)
			},
			MaxIdleConns:    4,
			IdleConnTimeout: 90 * time.Second,
		}
		return newClient("http://docker", &http.Client{Transport: transport}), nil

	case strings.HasPrefix(host, "https://"):
		parsed, err := url.Parse(host)
		if err != nil || parsed.Hostname() == "" || parsed.User != nil {
			return nil, fmt.Errorf("docker: invalid HTTPS host %q", host)
		}
		return newClient(strings.TrimRight(host, "/"), &http.Client{}), nil

	default:
		return nil, fmt.Errorf("docker: unsupported or insecure host %q (use unix:// or https://)", host)
	}
}

func newClient(baseURL string, httpClient *http.Client) *Client {
	return &Client{httpClient: httpClient, baseURL: baseURL}
}

// List returns all containers, running or not.
func (c *Client) List(ctx context.Context) ([]Container, error) {
	resp, err := c.do(ctx, http.MethodGet, "/containers/json?all=true")
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()

	if err := check(resp); err != nil {
		return nil, err
	}

	var raw []apiContainer
	if err := json.NewDecoder(io.LimitReader(resp.Body, 8<<20)).Decode(&raw); err != nil {
		return nil, fmt.Errorf("docker: decode container list: %w", err)
	}

	containers := make([]Container, 0, len(raw))
	for _, item := range raw {
		containers = append(containers, item.container())
	}
	return containers, nil
}

// Stats returns one Docker stats sample for a container. Docker's counters
// are cumulative; use a stats collector to turn them into percentages and
// rates.
func (c *Client) Stats(ctx context.Context, id string) (ContainerStats, error) {
	if strings.TrimSpace(id) == "" {
		return ContainerStats{}, errors.New("docker: container id is required")
	}

	resp, err := c.do(ctx, http.MethodGet, "/containers/"+url.PathEscape(id)+"/stats?stream=false")
	if err != nil {
		return ContainerStats{}, err
	}
	defer resp.Body.Close()

	if err := check(resp); err != nil {
		return ContainerStats{}, err
	}

	var raw apiStats
	if err := json.NewDecoder(io.LimitReader(resp.Body, 8<<20)).Decode(&raw); err != nil {
		return ContainerStats{}, fmt.Errorf("docker: decode container stats: %w", err)
	}
	return raw.stats(id), nil
}

// Start starts a stopped container.
func (c *Client) Start(ctx context.Context, id string) error {
	return c.action(ctx, id, "start")
}

// Stop stops a running container.
func (c *Client) Stop(ctx context.Context, id string) error {
	return c.action(ctx, id, "stop")
}

// Restart restarts a container.
func (c *Client) Restart(ctx context.Context, id string) error {
	return c.action(ctx, id, "restart")
}

// Logs opens the container's stdout/stderr stream. The caller must close the
// returned reader.
func (c *Client) Logs(ctx context.Context, id string, options LogOptions) (io.ReadCloser, error) {
	if strings.TrimSpace(id) == "" {
		return nil, errors.New("docker: container id is required")
	}
	tail := options.Tail
	if tail <= 0 {
		tail = 200
	}

	query := url.Values{
		"stdout":     {"1"},
		"stderr":     {"1"},
		"timestamps": {"1"},
		"tail":       {strconv.Itoa(tail)},
		"follow":     {"0"},
	}
	if options.Follow {
		query.Set("follow", "1")
	}

	resp, err := c.do(ctx, http.MethodGet, "/containers/"+url.PathEscape(id)+"/logs?"+query.Encode())
	if err != nil {
		return nil, err
	}
	if err := check(resp); err != nil {
		_ = resp.Body.Close()
		return nil, err
	}
	return resp.Body, nil
}

// Ping checks that the Docker daemon is reachable.
func (c *Client) Ping(ctx context.Context) error {
	resp, err := c.do(ctx, http.MethodGet, "/_ping")
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	return check(resp)
}

// Events opens a filtered stream of container lifecycle events.
// The caller must close the returned reader.
func (c *Client) Events(ctx context.Context) (io.ReadCloser, error) {
	filters, err := json.Marshal(map[string][]string{
		"type":  {"container"},
		"event": {"start", "stop", "die"},
	})
	if err != nil {
		return nil, fmt.Errorf("docker: encode event filters: %w", err)
	}

	query := url.Values{"filters": {string(filters)}}
	resp, err := c.do(ctx, http.MethodGet, "/events?"+query.Encode())
	if err != nil {
		return nil, err
	}
	if err := check(resp); err != nil {
		_ = resp.Body.Close()
		return nil, err
	}
	return resp.Body, nil
}

func (c *Client) action(ctx context.Context, id, action string) error {
	if strings.TrimSpace(id) == "" {
		return errors.New("docker: container id is required")
	}
	resp, err := c.do(ctx, http.MethodPost, "/containers/"+url.PathEscape(id)+"/"+action)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	return check(resp)
}

func (c *Client) do(ctx context.Context, method, path string) (*http.Response, error) {
	req, err := http.NewRequestWithContext(ctx, method, c.baseURL+path, nil)
	if err != nil {
		return nil, fmt.Errorf("docker: build request: %w", err)
	}
	req.Header.Set("User-Agent", userAgent)
	resp, err := c.httpClient.Do(req)
	if err != nil {
		return nil, fmt.Errorf("docker: %w", err)
	}
	return resp, nil
}

// check converts Docker's status codes into errors. A 304 means the requested
// state was already in effect (for example, starting a running container), so
// it is treated as success.
func check(resp *http.Response) error {
	if resp.StatusCode >= 200 && resp.StatusCode < 300 {
		return nil
	}
	if resp.StatusCode == http.StatusNotModified {
		return nil
	}

	message := ""
	var body struct {
		Message string `json:"message"`
	}
	if err := json.NewDecoder(io.LimitReader(resp.Body, 8<<10)).Decode(&body); err == nil {
		message = body.Message
	}
	if message == "" {
		message = http.StatusText(resp.StatusCode)
	}
	return &APIError{StatusCode: resp.StatusCode, Message: message}
}

type apiContainer struct {
	ID      string    `json:"Id"`
	Names   []string  `json:"Names"`
	Image   string    `json:"Image"`
	State   string    `json:"State"`
	Status  string    `json:"Status"`
	Created int64     `json:"Created"`
	Ports   []apiPort `json:"Ports"`
}

type apiPort struct {
	IP          string `json:"IP"`
	PrivatePort uint16 `json:"PrivatePort"`
	PublicPort  uint16 `json:"PublicPort"`
	Type        string `json:"Type"`
}

func (c apiContainer) container() Container {
	name := c.ID
	if len(name) > 12 {
		name = name[:12]
	}
	if len(c.Names) > 0 {
		name = strings.TrimPrefix(c.Names[0], "/")
	}
	ports := make([]Port, 0, len(c.Ports))
	for _, p := range c.Ports {
		ports = append(ports, Port{
			IP:          p.IP,
			PrivatePort: p.PrivatePort,
			PublicPort:  p.PublicPort,
			Type:        p.Type,
		})
	}
	return Container{
		ID:      c.ID,
		Name:    name,
		Image:   c.Image,
		State:   c.State,
		Status:  c.Status,
		Created: c.Created,
		Ports:   ports,
	}
}

type apiStats struct {
	Read        string      `json:"read"`
	CPUStats    apiCPUStats `json:"cpu_stats"`
	MemoryStats struct {
		Usage uint64 `json:"usage"`
		Limit uint64 `json:"limit"`
		Stats struct {
			Cache uint64 `json:"cache"`
		} `json:"stats"`
	} `json:"memory_stats"`
	Networks map[string]struct {
		RxBytes uint64 `json:"rx_bytes"`
		TxBytes uint64 `json:"tx_bytes"`
	} `json:"networks"`
	PIDsStats struct {
		Current uint64 `json:"current"`
	} `json:"pids_stats"`
}

type apiCPUStats struct {
	CPUUsage struct {
		TotalUsage  uint64   `json:"total_usage"`
		PercpuUsage []uint64 `json:"percpu_usage"`
	} `json:"cpu_usage"`
	SystemCPUUsage uint64 `json:"system_cpu_usage"`
	OnlineCPUs     uint32 `json:"online_cpus"`
}

func (s apiStats) stats(id string) ContainerStats {
	read := time.Now().UTC()
	if parsed, err := time.Parse(time.RFC3339Nano, s.Read); err == nil {
		read = parsed.UTC()
	}

	onlineCPUs := s.CPUStats.OnlineCPUs
	if onlineCPUs == 0 {
		onlineCPUs = uint32(len(s.CPUStats.CPUUsage.PercpuUsage))
	}
	if onlineCPUs == 0 {
		onlineCPUs = 1
	}

	// Docker's CLI reports memory without the page cache.
	usage := s.MemoryStats.Usage
	if s.MemoryStats.Stats.Cache < usage {
		usage -= s.MemoryStats.Stats.Cache
	}

	var rx, tx uint64
	for _, network := range s.Networks {
		rx += network.RxBytes
		tx += network.TxBytes
	}

	return ContainerStats{
		ContainerID: id,
		Read:        read,
		CPUUsage:    s.CPUStats.CPUUsage.TotalUsage,
		SystemUsage: s.CPUStats.SystemCPUUsage,
		OnlineCPUs:  onlineCPUs,
		MemoryUsage: usage,
		MemoryLimit: s.MemoryStats.Limit,
		NetworkRx:   rx,
		NetworkTx:   tx,
		PIDs:        s.PIDsStats.Current,
	}
}

const maxLogFrame = 16 << 20

// LogReader decodes Docker's log stream. Containers with a TTY send raw text;
// the rest use the multiplexed stdout/stderr framing. Both are handled.
type LogReader struct {
	reader  *bufio.Reader
	mux     bool
	checked bool
	pending string
	stream  string
	eof     bool
}

// NewLogReader wraps a Docker log stream.
func NewLogReader(r io.Reader) *LogReader {
	return &LogReader{reader: bufio.NewReader(r)}
}

// Next returns the next line. It returns io.EOF when the stream is exhausted.
func (l *LogReader) Next() (LogLine, error) {
	for {
		if index := strings.IndexByte(l.pending, '\n'); index >= 0 {
			line := strings.TrimSuffix(l.pending[:index], "\r")
			l.pending = l.pending[index+1:]
			stream := l.stream
			if l.pending == "" {
				l.stream = ""
			}
			return parseLogLine(line, stream), nil
		}

		if l.eof {
			if l.pending == "" {
				return LogLine{}, io.EOF
			}
			line := strings.TrimSuffix(l.pending, "\r")
			l.pending = ""
			return parseLogLine(line, l.stream), nil
		}

		chunk, stream, err := l.readChunk()
		if err != nil {
			if errors.Is(err, io.EOF) {
				l.eof = true
				continue
			}
			return LogLine{}, err
		}
		if l.pending == "" {
			l.stream = stream
		}
		l.pending += chunk
	}
}

func (l *LogReader) readChunk() (string, string, error) {
	if !l.checked {
		l.checked = true
		first, err := l.reader.Peek(1)
		if err != nil && !errors.Is(err, io.EOF) {
			return "", "", err
		}
		// Timestamped TTY output starts with a digit, so it is detected without
		// waiting for a full multiplexed header.
		if len(first) == 0 || first[0] > 2 {
			l.mux = false
		} else {
			header, err := l.reader.Peek(8)
			if err != nil && !errors.Is(err, io.EOF) {
				return "", "", err
			}
			l.mux = len(header) == 8 && validLogHeader(header)
		}
	}

	if !l.mux {
		line, err := l.reader.ReadString('\n')
		if err != nil {
			if errors.Is(err, io.EOF) && line != "" {
				return line, "stdout", nil
			}
			return "", "", err
		}
		return line, "stdout", nil
	}

	header := make([]byte, 8)
	if _, err := io.ReadFull(l.reader, header); err != nil {
		return "", "", err
	}
	if !validLogHeader(header) {
		return "", "", errors.New("docker: invalid log frame")
	}
	size := binary.BigEndian.Uint32(header[4:])
	if size > maxLogFrame {
		return "", "", errors.New("docker: log frame too large")
	}
	payload := make([]byte, size)
	if _, err := io.ReadFull(l.reader, payload); err != nil {
		return "", "", err
	}

	stream := "stdout"
	if header[0] == 2 {
		stream = "stderr"
	}
	return string(payload), stream, nil
}

func validLogHeader(header []byte) bool {
	if len(header) < 8 || header[0] > 2 {
		return false
	}
	if header[1] != 0 || header[2] != 0 || header[3] != 0 {
		return false
	}
	return binary.BigEndian.Uint32(header[4:]) <= maxLogFrame
}

func parseLogLine(line, stream string) LogLine {
	timestamp := ""
	if index := strings.IndexByte(line, ' '); index > 0 {
		candidate := line[:index]
		if _, err := time.Parse(time.RFC3339Nano, candidate); err == nil {
			timestamp = candidate
			line = line[index+1:]
		}
	}
	return LogLine{Stream: stream, Timestamp: timestamp, Message: line}
}
