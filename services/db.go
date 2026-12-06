// Package services — db.go: PostgreSQL pool and the transaction registry.
// This is the only package in the whole backend that talks to Postgres.
package services

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"fmt"
	"sync"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// Pool is the shared pgx pool wrapper.
type Pool struct{ *pgxpool.Pool }

// Connect creates a pool with sensible defaults and pings the database.
func Connect(ctx context.Context, url string) (*Pool, error) {
	cfg, err := pgxpool.ParseConfig(url)
	if err != nil {
		return nil, fmt.Errorf("parse database url: %w", err)
	}
	cfg.MaxConns = 20
	cfg.MinConns = 2
	cfg.MaxConnLifetime = 30 * time.Minute
	cfg.HealthCheckPeriod = time.Minute

	pool, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		return nil, fmt.Errorf("connect: %w", err)
	}
	if err := pool.Ping(ctx); err != nil {
		pool.Close()
		return nil, fmt.Errorf("ping: %w", err)
	}
	return &Pool{pool}, nil
}

// txEntry is one open organization transaction plus a mutex (pgx.Tx is not
// concurrency-safe) and an idle expiry.
type txEntry struct {
	tx      pgx.Tx
	mu      sync.Mutex
	expires time.Time
}

// Registry tracks open transactions started by logic services so a
// multi-statement organization transaction can span several HTTP calls.
type Registry struct {
	pool *Pool
	mu   sync.Mutex
	txs  map[string]*txEntry
	idle time.Duration
	stop chan struct{}
}

// NewRegistry creates a registry and starts the idle-transaction reaper.
func NewRegistry(pool *Pool, idle time.Duration) *Registry {
	r := &Registry{pool: pool, txs: map[string]*txEntry{}, idle: idle, stop: make(chan struct{})}
	go r.reap()
	return r
}

// Close stops the reaper and rolls back every open transaction.
func (r *Registry) Close() {
	close(r.stop)
	r.mu.Lock()
	defer r.mu.Unlock()
	for id, e := range r.txs {
		_ = e.tx.Rollback(context.Background())
		delete(r.txs, id)
	}
}

func newTxID() string {
	b := make([]byte, 16)
	_, _ = rand.Read(b)
	return hex.EncodeToString(b)
}

// Begin opens a transaction, sets the organization context GUCs used by
// row-level security, and registers it. orgID/userID may be empty.
func (r *Registry) Begin(ctx context.Context, orgID, userID string) (string, error) {
	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return "", err
	}
	if orgID != "" {
		if _, err := tx.Exec(ctx,
			`SELECT set_config('app.org_id', $1, true), set_config('app.user_id', $2, true)`,
			orgID, userID); err != nil {
			_ = tx.Rollback(ctx)
			return "", fmt.Errorf("set organization context: %w", err)
		}
	}
	id := newTxID()
	r.mu.Lock()
	r.txs[id] = &txEntry{tx: tx, expires: time.Now().Add(r.idle)}
	r.mu.Unlock()
	return id, nil
}

// WithTx locks the transaction for id and passes it to fn, refreshing its
// idle deadline. Returns false when the transaction is unknown or expired.
func (r *Registry) WithTx(id string, fn func(pgx.Tx)) bool {
	r.mu.Lock()
	e, ok := r.txs[id]
	if ok {
		e.expires = time.Now().Add(r.idle)
	}
	r.mu.Unlock()
	if !ok {
		return false
	}
	e.mu.Lock()
	defer e.mu.Unlock()
	fn(e.tx)
	return true
}

// Commit commits and removes the transaction.
func (r *Registry) Commit(ctx context.Context, id string) error {
	e, ok := r.take(id)
	if !ok {
		return fmt.Errorf("unknown or expired transaction %q", id)
	}
	return e.tx.Commit(ctx)
}

// Rollback rolls back and removes the transaction.
func (r *Registry) Rollback(ctx context.Context, id string) error {
	e, ok := r.take(id)
	if !ok {
		return nil // already gone — nothing to roll back
	}
	return e.tx.Rollback(ctx)
}

func (r *Registry) take(id string) (*txEntry, bool) {
	r.mu.Lock()
	defer r.mu.Unlock()
	e, ok := r.txs[id]
	if ok {
		delete(r.txs, id)
	}
	return e, ok
}

// reap rolls back transactions that have been idle too long.
func (r *Registry) reap() {
	t := time.NewTicker(r.idle / 2)
	defer t.Stop()
	for {
		select {
		case <-r.stop:
			return
		case now := <-t.C:
			r.mu.Lock()
			for id, e := range r.txs {
				if now.After(e.expires) {
					_ = e.tx.Rollback(context.Background())
					delete(r.txs, id)
				}
			}
			r.mu.Unlock()
		}
	}
}
