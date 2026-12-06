// Package routes wires the internal data API.
package routes

import (
	"net/http"

	"dataservice/handler"
)

// New returns the dataservice HTTP handler.
func New(h *handler.Handler) http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", h.Healthz)
	mux.HandleFunc("GET /openapi.yaml", OpenAPI)

	api := http.NewServeMux()
	api.HandleFunc("POST /v1/query", h.Query)
	api.HandleFunc("POST /v1/exec", h.Exec)
	api.HandleFunc("POST /v1/tx/begin", h.TxBegin)
	api.HandleFunc("POST /v1/tx/commit", h.TxCommit)
	api.HandleFunc("POST /v1/tx/rollback", h.TxRollback)

	mux.Handle("/v1/", h.Auth(api))
	return mux
}
