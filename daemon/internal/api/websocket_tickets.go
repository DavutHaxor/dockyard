package api

import (
	"crypto/rand"
	"encoding/base64"
	"errors"
	"sync"
	"time"
)

const (
	websocketTicketTTL  = 30 * time.Second
	maxWebsocketTickets = 4096
)

var errWebSocketTicketLimit = errors.New("too many unused websocket tickets")

type websocketTicket struct {
	origin    string
	expiresAt time.Time
}

type websocketTicketStore struct {
	mu      sync.Mutex
	tickets map[string]websocketTicket
}

func newWebSocketTicketStore() *websocketTicketStore {
	return &websocketTicketStore{tickets: make(map[string]websocketTicket)}
}

func (s *websocketTicketStore) issue(origin string) (string, time.Time, error) {
	var raw [32]byte
	if _, err := rand.Read(raw[:]); err != nil {
		return "", time.Time{}, err
	}

	token := base64.RawURLEncoding.EncodeToString(raw[:])
	expiresAt := time.Now().Add(websocketTicketTTL)

	s.mu.Lock()
	defer s.mu.Unlock()
	now := time.Now()
	for ticket, entry := range s.tickets {
		if !now.Before(entry.expiresAt) {
			delete(s.tickets, ticket)
		}
	}
	if len(s.tickets) >= maxWebsocketTickets {
		return "", time.Time{}, errWebSocketTicketLimit
	}
	s.tickets[token] = websocketTicket{origin: origin, expiresAt: expiresAt}
	return token, expiresAt, nil
}

func (s *websocketTicketStore) consume(token, origin string) bool {
	s.mu.Lock()
	defer s.mu.Unlock()

	entry, ok := s.tickets[token]
	if !ok || !time.Now().Before(entry.expiresAt) || entry.origin != origin {
		return false
	}
	delete(s.tickets, token)
	return true
}
