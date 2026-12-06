// Package handler — internal data API: execute SQL on behalf of the logic
// services. Every request must carry the shared X-Internal-Token header.
//
// Wire protocol
//
//	POST /v1/query      {sql, args, tx_id?} → {columns:[{name,oid}], rows:[[text|null]]}
//	POST /v1/exec       {sql, args, tx_id?} → {command_tag:"UPDATE 3"}
//	POST /v1/tx/begin   {org_id, user_id} → {tx_id}   (sets RLS GUCs)
//	POST /v1/tx/commit  {tx_id}
//	POST /v1/tx/rollback {tx_id}
//	GET  /healthz
//
// Result values are encoded in PostgreSQL text format with the column OID,
// so clients can decode with pgx's pgtype.Map exactly as if pgx had read
// them off the wire.
package handler

import (
	"context"
	"crypto/subtle"
	"encoding/json"
	"fmt"
	"math"
	"net/http"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"

	"dataservice/services"
)

// Handler holds the pool, transaction registry and shared token.
type Handler struct {
	Pool  *services.Pool
	Reg   *services.Registry
	Token string
}

type queryRequest struct {
	SQL  string `json:"sql"`
	Args []any  `json:"args"`
	TxID string `json:"tx_id"`
}

type columnInfo struct {
	Name string `json:"name"`
	OID  uint32 `json:"oid"`
}

type queryResponse struct {
	Columns []columnInfo `json:"columns"`
	Rows    [][]*string  `json:"rows"`
}

// Querier is satisfied by *services.Pool and a locked transaction entry.
type Querier interface {
	Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error)
	Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error)
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

func writeErr(w http.ResponseWriter, status int, err error) {
	writeJSON(w, status, map[string]string{"error": err.Error()})
}

// Auth enforces the shared internal token on every request.
func (h *Handler) Auth(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if h.Token != "" {
			got := r.Header.Get("X-Internal-Token")
			if subtle.ConstantTimeCompare([]byte(got), []byte(h.Token)) != 1 {
				writeErr(w, http.StatusUnauthorized, fmt.Errorf("invalid internal token"))
				return
			}
		}
		next.ServeHTTP(w, r)
	})
}

// Healthz reports database liveness.
func (h *Handler) Healthz(w http.ResponseWriter, r *http.Request) {
	if err := h.Pool.Ping(r.Context()); err != nil {
		writeErr(w, http.StatusServiceUnavailable, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
}

// querierFor resolves the target of a request: the pool, or one open
// transaction (exclusively locked for the duration of the call).
func (h *Handler) withQuerier(w http.ResponseWriter, txID string, fn func(q Querier)) {
	if txID == "" {
		fn(h.Pool)
		return
	}
	ok := h.Reg.WithTx(txID, func(tx pgx.Tx) { fn(txQuerier{tx}) })
	if !ok {
		writeErr(w, http.StatusGone, fmt.Errorf("unknown or expired transaction %q", txID))
	}
}

type txQuerier struct{ pgx.Tx }

// Query executes a SELECT-like statement and returns text-encoded rows.
func (h *Handler) Query(w http.ResponseWriter, r *http.Request) {
	var req queryRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	h.withQuerier(w, req.TxID, func(q Querier) {
		resp, err := h.runQuery(r, q, req)
		if err != nil {
			writeErr(w, http.StatusBadRequest, err)
			return
		}
		writeJSON(w, http.StatusOK, resp)
	})
}

// Exec executes a statement and returns its command tag.
func (h *Handler) Exec(w http.ResponseWriter, r *http.Request) {
	var req queryRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	h.withQuerier(w, req.TxID, func(q Querier) {
		tag, err := q.Exec(r.Context(), req.SQL, normalizeArgs(req.Args)...)
		if err != nil {
			writeErr(w, http.StatusBadRequest, err)
			return
		}
		writeJSON(w, http.StatusOK, map[string]string{"command_tag": tag.String()})
	})
}

// TxBegin opens a organization transaction and returns its id.
func (h *Handler) TxBegin(w http.ResponseWriter, r *http.Request) {
	var req struct {
		OrgID string `json:"org_id"`
		UserID   string `json:"user_id"`
	}
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	id, err := h.Reg.Begin(r.Context(), req.OrgID, req.UserID)
	if err != nil {
		writeErr(w, http.StatusInternalServerError, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]string{"tx_id": id})
}

// TxCommit commits an open transaction.
func (h *Handler) TxCommit(w http.ResponseWriter, r *http.Request) {
	h.finishTx(w, r, true)
}

// TxRollback rolls back an open transaction.
func (h *Handler) TxRollback(w http.ResponseWriter, r *http.Request) {
	h.finishTx(w, r, false)
}

func (h *Handler) finishTx(w http.ResponseWriter, r *http.Request, commit bool) {
	var req struct {
		TxID string `json:"tx_id"`
	}
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeErr(w, http.StatusBadRequest, err)
		return
	}
	var err error
	if commit {
		err = h.Reg.Commit(r.Context(), req.TxID)
	} else {
		err = h.Reg.Rollback(r.Context(), req.TxID)
	}
	if err != nil {
		writeErr(w, http.StatusConflict, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
}

// runQuery executes the statement and encodes every value in PostgreSQL
// text format alongside the column OID.
func (h *Handler) runQuery(r *http.Request, q Querier, req queryRequest) (*queryResponse, error) {
	pgRows, err := q.Query(r.Context(), req.SQL, normalizeArgs(req.Args)...)
	if err != nil {
		return nil, err
	}
	defer pgRows.Close()

	descs := pgRows.FieldDescriptions()
	cols := make([]columnInfo, len(descs))
	for i, d := range descs {
		cols[i] = columnInfo{Name: string(d.Name), OID: d.DataTypeOID}
	}

	tm := pgtype.NewMap()
	out := [][]*string{}
	for pgRows.Next() {
		vals, err := pgRows.Values()
		if err != nil {
			return nil, err
		}
		row := make([]*string, len(vals))
		for i, v := range vals {
			if v == nil {
				continue // NULL stays JSON null
			}
			buf, err := tm.Encode(cols[i].OID, pgx.TextFormatCode, v, nil)
			if err != nil {
				return nil, fmt.Errorf("encode column %q (oid %d): %w", cols[i].Name, cols[i].OID, err)
			}
			s := string(buf)
			row[i] = &s
		}
		out = append(out, row)
	}
	if err := pgRows.Err(); err != nil {
		return nil, err
	}
	return &queryResponse{Columns: cols, Rows: out}, nil
}

// normalizeArgs converts JSON-decoded arguments back into Go values pgx can
// encode: integral floats become int64, string arrays become []string,
// objects become JSON text (for jsonb parameters).
func normalizeArgs(args []any) []any {
	out := make([]any, len(args))
	for i, a := range args {
		switch v := a.(type) {
		case float64:
			if v == math.Trunc(v) && !math.IsInf(v, 0) && math.Abs(v) < 1e15 {
				out[i] = int64(v)
			} else {
				out[i] = v
			}
		case []any:
			strs, ok := toStrings(v)
			if ok {
				out[i] = strs
			} else {
				out[i] = v
			}
		case map[string]any:
			if b, err := json.Marshal(v); err == nil {
				out[i] = string(b)
			} else {
				out[i] = v
			}
		default: // string, bool, nil pass through; Postgres casts as needed
			out[i] = a
		}
	}
	return out
}

func toStrings(v []any) ([]string, bool) {
	ss := make([]string, len(v))
	for i, e := range v {
		s, ok := e.(string)
		if !ok {
			return nil, false
		}
		ss[i] = s
	}
	return ss, true
}
