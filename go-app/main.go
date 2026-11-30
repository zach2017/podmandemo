// kc-cert-check is a tiny test program.
//
// It walks up to Keycloak, shows a client certificate (an ID card), asks for
// a token (a hall pass), and prints what it learned as JSON: who the pass is
// for, which roles it carries, and when it runs out.
//
// Exit code 0 means "it worked". Anything else means "it did not".
package main

import (
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"os/signal"
	"syscall"
	"time"
)

func main() {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	code := run(ctx, os.Args[1:], os.Getenv, os.Stdout, os.Stderr)
	stop()
	os.Exit(code)
}

// run is the real main. It is a separate function so the tests can call it.
func run(ctx context.Context, args []string, getenv func(string) string, stdout, stderr io.Writer) int {
	cfg, brief, err := parseConfig(args, getenv, stderr)
	if err != nil {
		if errors.Is(err, flag.ErrHelp) {
			return 0
		}
		fmt.Fprintln(stderr, "error:", err)
		return 2
	}

	client, err := NewClient(cfg)
	if err != nil {
		fmt.Fprintln(stderr, "error:", err)
		return 1
	}
	defer client.Close()

	ctx, cancel := context.WithTimeout(ctx, cfg.Timeout)
	defer cancel()

	report, err := client.Check(ctx)
	if err != nil {
		fmt.Fprintln(stderr, "error:", err)
		return 1
	}

	if brief {
		fmt.Fprintln(stdout, report.Brief())
		return 0
	}

	enc := json.NewEncoder(stdout)
	enc.SetIndent("", "  ")
	if err := enc.Encode(report); err != nil {
		fmt.Fprintln(stderr, "error:", err)
		return 1
	}
	return 0
}

// parseConfig reads settings. A command-line flag wins over an environment
// variable, and an environment variable wins over the built-in default.
// The second result says whether to print one short line instead of JSON.
func parseConfig(args []string, getenv func(string) string, stderr io.Writer) (Config, bool, error) {
	env := func(key, fallback string) string {
		if v := getenv(key); v != "" {
			return v
		}
		return fallback
	}

	var cfg Config
	var brief bool
	fs := flag.NewFlagSet("kc-cert-check", flag.ContinueOnError)
	fs.SetOutput(stderr)
	fs.StringVar(&cfg.BaseURL, "url", env("KEYCLOAK_URL", "https://localhost:8443"), "Keycloak address (env KEYCLOAK_URL)")
	fs.StringVar(&cfg.Realm, "realm", env("KEYCLOAK_REALM", "school"), "realm name (env KEYCLOAK_REALM)")
	fs.StringVar(&cfg.ClientID, "client-id", env("KEYCLOAK_CLIENT_ID", "go-app"), "client id (env KEYCLOAK_CLIENT_ID)")
	fs.StringVar(&cfg.CertFile, "cert", env("CLIENT_CERT_FILE", "certs/client.crt"), "client certificate file (env CLIENT_CERT_FILE)")
	fs.StringVar(&cfg.KeyFile, "key", env("CLIENT_KEY_FILE", "certs/client.key"), "client private key file (env CLIENT_KEY_FILE)")
	fs.StringVar(&cfg.CAFile, "ca", env("CA_CERT_FILE", "certs/ca.crt"), "CA certificate file (env CA_CERT_FILE)")
	fs.DurationVar(&cfg.Timeout, "timeout", 10*time.Second, "how long to wait before giving up")
	fs.BoolVar(&brief, "brief", false, "print one short line instead of the full JSON report")

	if err := fs.Parse(args); err != nil {
		return Config{}, false, err
	}
	if fs.NArg() > 0 {
		return Config{}, false, fmt.Errorf("unexpected argument: %s", fs.Arg(0))
	}
	if cfg.Timeout <= 0 {
		return Config{}, false, errors.New("timeout must be more than zero")
	}
	return cfg, brief, nil
}
