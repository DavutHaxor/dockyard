package docker

import (
	"bytes"
	"context"
	"encoding/binary"
	"errors"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"strings"
	"testing"
)

func TestList(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/containers/json" || r.URL.Query().Get("all") != "true" {
			t.Errorf("unexpected request: %s %s", r.Method, r.URL.String())
			http.NotFound(w, r)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		_, _ = w.Write([]byte(`[
			{
				"Id": "abc123def4567890",
				"Names": ["/web"],
				"Image": "nginx:latest",
				"State": "running",
				"Status": "Up 2 hours",
				"Created": 1700000000,
				"Ports": [
					{"IP": "0.0.0.0", "PrivatePort": 80, "PublicPort": 8080, "Type": "tcp"}
				]
			},
			{
				"Id": "fedcba9876543210",
				"Names": [],
				"Image": "redis:7",
				"State": "exited",
				"Status": "Exited (0) 3 hours ago",
				"Created": 1690000000,
				"Ports": []
			}
		]`))
	}))
	defer server.Close()

	client := newClient(server.URL, server.Client())
	containers, err := client.List(context.Background())
	if err != nil {
		t.Fatalf("List() error = %v", err)
	}
	if len(containers) != 2 {
		t.Fatalf("List() returned %d containers, want 2", len(containers))
	}

	web := containers[0]
	if web.Name != "web" || web.Image != "nginx:latest" || web.State != "running" {
		t.Errorf("unexpected container: %+v", web)
	}
	if len(web.Ports) != 1 || web.Ports[0].PublicPort != 8080 || web.Ports[0].PrivatePort != 80 {
		t.Errorf("unexpected ports: %+v", web.Ports)
	}
	if containers[1].Name != "fedcba987654" {
		t.Errorf("fallback name = %q, want short id", containers[1].Name)
	}
	if containers[1].Ports == nil {
		t.Error("Ports is nil, want empty slice")
	}
}

func TestActions(t *testing.T) {
	tests := []struct {
		name       string
		status     int
		wantErr    bool
		wantStatus int
	}{
		{"accepted", http.StatusNoContent, false, http.StatusNoContent},
		{"already in state", http.StatusNotModified, false, http.StatusNotModified},
		{"docker error", http.StatusInternalServerError, true, http.StatusInternalServerError},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				if r.Method != http.MethodPost {
					t.Errorf("method = %s, want POST", r.Method)
				}
				w.WriteHeader(tt.status)
				if tt.status >= 400 {
					_, _ = w.Write([]byte(`{"message":"boom"}`))
				}
			}))
			defer server.Close()

			client := newClient(server.URL, server.Client())
			err := client.Start(context.Background(), "web")
			if tt.wantErr && err == nil {
				t.Fatal("Start() error = nil, want error")
			}
			if !tt.wantErr && err != nil {
				t.Fatalf("Start() error = %v", err)
			}
			if tt.wantErr {
				var apiErr *APIError
				if !errors.As(err, &apiErr) || apiErr.StatusCode != tt.wantStatus {
					t.Fatalf("error = %v, want APIError %d", err, tt.wantStatus)
				}
			}
		})
	}
}

func TestLogsRequest(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/containers/web/logs" {
			t.Errorf("path = %q", r.URL.Path)
		}
		query := r.URL.Query()
		if query.Get("stdout") != "1" || query.Get("stderr") != "1" ||
			query.Get("timestamps") != "1" || query.Get("tail") != "42" ||
			query.Get("follow") != "1" {
			t.Errorf("query = %v", query)
		}
		_, _ = w.Write([]byte("2026-10-31T12:00:00Z hello\n"))
	}))
	defer server.Close()

	client := newClient(server.URL, server.Client())
	body, err := client.Logs(context.Background(), "web", LogOptions{Tail: 42, Follow: true})
	if err != nil {
		t.Fatalf("Logs() error = %v", err)
	}
	defer body.Close()

	data, err := io.ReadAll(body)
	if err != nil {
		t.Fatalf("read logs: %v", err)
	}
	if string(data) != "2026-10-31T12:00:00Z hello\n" {
		t.Errorf("body = %q", data)
	}
}

func TestLogReaderMultiplexed(t *testing.T) {
	var stream bytes.Buffer
	stream.Write(logFrame(1, "2026-10-31T12:00:00Z hello\n"))
	stream.Write(logFrame(2, "2026-10-31T12:00:01Z oops\n"))
	stream.Write(logFrame(1, "2026-10-31T12:00:02Z split "))
	stream.Write(logFrame(1, "line\n"))

	reader := NewLogReader(&stream)
	var lines []LogLine
	for {
		line, err := reader.Next()
		if errors.Is(err, io.EOF) {
			break
		}
		if err != nil {
			t.Fatalf("Next() error = %v", err)
		}
		lines = append(lines, line)
	}

	if len(lines) != 3 {
		t.Fatalf("lines = %+v", lines)
	}
	if lines[0].Stream != "stdout" || lines[0].Message != "hello" {
		t.Errorf("first line = %+v", lines[0])
	}
	if lines[1].Stream != "stderr" || lines[1].Message != "oops" {
		t.Errorf("second line = %+v", lines[1])
	}
	if lines[2].Message != "split line" {
		t.Errorf("third line = %+v", lines[2])
	}
}

func TestLogReaderRawTTY(t *testing.T) {
	reader := NewLogReader(strings.NewReader(
		"2026-10-31T12:00:00Z first\nwithout timestamp\n",
	))

	first, err := reader.Next()
	if err != nil {
		t.Fatalf("first Next() error = %v", err)
	}
	if first.Timestamp != "2026-10-31T12:00:00Z" || first.Message != "first" {
		t.Errorf("first = %+v", first)
	}

	second, err := reader.Next()
	if err != nil {
		t.Fatalf("second Next() error = %v", err)
	}
	if second.Timestamp != "" || second.Message != "without timestamp" {
		t.Errorf("second = %+v", second)
	}

	if _, err := reader.Next(); !errors.Is(err, io.EOF) {
		t.Errorf("final Next() error = %v, want EOF", err)
	}
}

func logFrame(stream byte, payload string) []byte {
	header := make([]byte, 8)
	header[0] = stream
	binary.BigEndian.PutUint32(header[4:], uint32(len(payload)))
	return append(header, payload...)
}

func TestActionNotFound(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusNotFound)
		_, _ = w.Write([]byte(`{"message":"No such container: missing"}`))
	}))
	defer server.Close()

	client := newClient(server.URL, server.Client())
	err := client.Stop(context.Background(), "missing")
	if !IsNotFound(err) {
		t.Fatalf("IsNotFound(%v) = false, want true", err)
	}
	var apiErr *APIError
	if !errors.As(err, &apiErr) || apiErr.Message != "No such container: missing" {
		t.Errorf("unexpected error: %v", err)
	}
}

func TestUnixSocket(t *testing.T) {
	socket := filepath.Join(t.TempDir(), "docker.sock")
	listener, err := net.Listen("unix", socket)
	if err != nil {
		t.Fatalf("listen unix: %v", err)
	}

	server := &http.Server{Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_, _ = w.Write([]byte(`[]`))
	})}
	go func() { _ = server.Serve(listener) }()
	t.Cleanup(func() { _ = server.Close() })

	client, err := New("unix://" + socket)
	if err != nil {
		t.Fatalf("New() error = %v", err)
	}
	containers, err := client.List(context.Background())
	if err != nil {
		t.Fatalf("List() over unix socket error = %v", err)
	}
	if len(containers) != 0 {
		t.Errorf("List() = %v, want empty", containers)
	}
}

func TestNewRejectsUnsupportedHost(t *testing.T) {
	for _, host := range []string{"", "ssh://server", "unix://"} {
		if _, err := New(host); err == nil {
			t.Errorf("New(%q) error = nil, want error", host)
		}
	}
}
