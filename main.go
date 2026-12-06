// Dataservice: the ONLY backend service that connects to PostgreSQL.
// All logic services (identity, project, tracking, expense, analytics,
// notification) send their SQL here over the internal HTTP API instead of
// holding a database connection. To swap database engines, only this
// service changes.
//
// Standalone microservice — build & host independently.
package main

import (
	"context"
	"log/slog"
	"net/http"
	"os"
	"time"

	"dataservice/config"
	"dataservice/handler"
	"dataservice/routes"
	"dataservice/services"
)

func main() {
	cfg := config.Load()
	ctx := context.Background()

	pool, err := services.Connect(ctx, cfg.DatabaseURL)
	if err != nil {
		slog.Error("db connect failed", "err", err)
		os.Exit(1)
	}
	defer pool.Close()

	reg := services.NewRegistry(pool, cfg.TxIdleTimeout)
	defer reg.Close()

	h := &handler.Handler{Pool: pool, Reg: reg, Token: cfg.InternalToken}

	srv := &http.Server{
		Addr:              cfg.Addr(),
		Handler:           routes.New(h),
		ReadHeaderTimeout: 5 * time.Second,
	}
	slog.Info("dataservice listening", "addr", cfg.Addr())
	if err := srv.ListenAndServe(); err != nil && err != http.ErrServerClosed {
		slog.Error("serve failed", "err", err)
		os.Exit(1)
	}
}
