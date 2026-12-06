// Package config loads service configuration from environment variables.
package config

import (
	"bufio"
	"fmt"
	"os"
	"strconv"
	"strings"
	"time"
)

// loadDotEnv populates environment variables from a .env file in the working
// directory when present. Real environment variables always win.
func loadDotEnv() {
	f, err := os.Open(".env")
	if err != nil {
		return // no .env — use process environment only
	}
	defer f.Close()
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		line := strings.TrimSpace(sc.Text())
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		k, v, ok := strings.Cut(line, "=")
		if !ok {
			continue
		}
		k = strings.TrimSpace(k)
		v = strings.Trim(strings.TrimSpace(v), `"'`)
		if k == "" {
			continue
		}
		if _, exists := os.LookupEnv(k); !exists {
			_ = os.Setenv(k, v)
		}
	}
}

// Config is the configuration for the dataservice.
type Config struct {
	Env          string // dev | staging | prod
	ServiceName  string
	HTTPPort     int
	DatabaseURL  string // the ONLY database connection string in the whole backend
	InternalToken string // shared secret required on every request (X-Internal-Token)
	TxIdleTimeout time.Duration // an open transaction idle longer than this is rolled back
}

func getenv(key, def string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return def
}

func getint(key string, def int) int {
	if v := os.Getenv(key); v != "" {
		if n, err := strconv.Atoi(v); err == nil {
			return n
		}
	}
	return def
}

func getdur(key string, def time.Duration) time.Duration {
	if v := os.Getenv(key); v != "" {
		if d, err := time.ParseDuration(v); err == nil {
			return d
		}
	}
	return def
}

// Load reads configuration for the dataservice.
func Load() Config {
	loadDotEnv()
	return Config{
		Env:           getenv("APP_ENV", "dev"),
		ServiceName:   "dataservice",
		HTTPPort:      getint("HTTP_PORT", 8000),
		DatabaseURL:   getenv("DATABASE_URL", "postgres://saportal:saportal@localhost:5432/saportal?sslmode=disable"),
		InternalToken: getenv("INTERNAL_TOKEN", "dev-internal-token"),
		TxIdleTimeout: getdur("TX_IDLE_TIMEOUT", 60*time.Second),
	}
}

// Addr returns the listen address for the HTTP server.
func (c Config) Addr() string { return fmt.Sprintf(":%d", c.HTTPPort) }
