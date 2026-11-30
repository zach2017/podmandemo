package main

import (
	"context"
	"crypto/sha256"
	"crypto/tls"
	"crypto/x509"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"sort"
	"strings"
	"time"
)

// maxBodyBytes stops us from reading a giant answer into memory.
const maxBodyBytes = 1 << 20 // 1 MiB

// Config is everything the program needs to know before it can start.
type Config struct {
	BaseURL  string        // where Keycloak lives, for example https://localhost:8443
	Realm    string        // which "school" inside Keycloak
	ClientID string        // the name Keycloak knows this app by
	CertFile string        // our ID card (public)
	KeyFile  string        // the secret that proves the ID card is ours (private)
	CAFile   string        // the stamp we trust when Keycloak shows us ITS card
	Timeout  time.Duration // how long we are willing to wait
}

// Client talks to Keycloak and shows a client certificate while doing so.
type Client struct {
	cfg        Config
	http       *http.Client
	thumbprint string            // fingerprint of our own certificate
	leaf       *x509.Certificate // our own certificate, parsed
}

// NewClient loads the certificate files and builds an HTTPS client that
//   - trusts ONLY our own CA (not every CA in the world), and
//   - shows our client certificate when the server asks for it.
func NewClient(cfg Config) (*Client, error) {
	base, err := url.Parse(cfg.BaseURL)
	if err != nil || base.Scheme != "https" || base.Host == "" {
		return nil, fmt.Errorf("the Keycloak address must start with https://, got %q", cfg.BaseURL)
	}
	if cfg.Realm == "" || cfg.ClientID == "" {
		return nil, errors.New("realm and client id must not be empty")
	}

	// Our ID card and its secret key.
	pair, err := tls.LoadX509KeyPair(cfg.CertFile, cfg.KeyFile)
	if err != nil {
		return nil, fmt.Errorf("could not load the client certificate and key: %w", err)
	}
	leaf, err := x509.ParseCertificate(pair.Certificate[0])
	if err != nil {
		return nil, fmt.Errorf("could not read the client certificate: %w", err)
	}

	// The one stamp we trust.
	caPEM, err := os.ReadFile(cfg.CAFile)
	if err != nil {
		return nil, fmt.Errorf("could not read the CA certificate: %w", err)
	}
	roots := x509.NewCertPool()
	if !roots.AppendCertsFromPEM(caPEM) {
		return nil, fmt.Errorf("no certificate found in %s", cfg.CAFile)
	}

	transport := &http.Transport{
		Proxy: http.ProxyFromEnvironment,
		TLSClientConfig: &tls.Config{
			MinVersion:   tls.VersionTLS12,
			RootCAs:      roots,
			Certificates: []tls.Certificate{pair},
		},
		ForceAttemptHTTP2:   true,
		TLSHandshakeTimeout: cfg.Timeout,
	}

	sum := sha256.Sum256(leaf.Raw)
	return &Client{
		cfg:        cfg,
		http:       &http.Client{Transport: transport, Timeout: cfg.Timeout},
		thumbprint: base64.RawURLEncoding.EncodeToString(sum[:]),
		leaf:       leaf,
	}, nil
}

// Close lets go of any open network connections.
func (c *Client) Close() { c.http.CloseIdleConnections() }

// tokenResponse is the JSON Keycloak sends back when it hands out a token.
type tokenResponse struct {
	AccessToken string `json:"access_token"`
	TokenType   string `json:"token_type"`
	ExpiresIn   int64  `json:"expires_in"`
	Scope       string `json:"scope"`
}

// oauthError is the JSON Keycloak sends back when it says "no".
type oauthError struct {
	Code        string `json:"error"`
	Description string `json:"error_description"`
}

// claims are the facts written inside the token (the hall pass).
type claims struct {
	Issuer    string `json:"iss"`
	Subject   string `json:"sub"`
	ClientID  string `json:"client_id"`
	Party     string `json:"azp"`
	Username  string `json:"preferred_username"`
	TokenID   string `json:"jti"`
	IssuedAt  int64  `json:"iat"`
	ExpiresAt int64  `json:"exp"`
	Confirm   struct {
		Thumbprint string `json:"x5t#S256"`
	} `json:"cnf"`
	RealmAccess struct {
		Roles []string `json:"roles"`
	} `json:"realm_access"`
}

// Report is what the program prints at the end. It never contains the token
// itself, because a token is like a key: you do not print keys.
type Report struct {
	OK       bool   `json:"ok"`
	Message  string `json:"message"`
	Keycloak string `json:"keycloak"`
	TLS      struct {
		Version           string `json:"version"`
		ServerCertSubject string `json:"server_cert_subject"`
		ClientCertSubject string `json:"client_cert_subject"`
		ClientCertExpires string `json:"client_cert_expires"`
	} `json:"tls"`
	Token struct {
		Type             string   `json:"type"`
		ExpiresInSeconds int64    `json:"expires_in_seconds"`
		Scope            string   `json:"scope,omitempty"`
		ID               string   `json:"id,omitempty"`
		Issuer           string   `json:"issuer,omitempty"`
		ClientID         string   `json:"client_id,omitempty"`
		Username         string   `json:"username,omitempty"`
		Roles            []string `json:"roles"`
		IssuedAt         string   `json:"issued_at,omitempty"`
		ExpiresAt        string   `json:"expires_at,omitempty"`
	} `json:"token"`
	CertificateBinding struct {
		OurThumbprint   string `json:"our_certificate_thumbprint"`
		TokenThumbprint string `json:"thumbprint_inside_token,omitempty"`
		Bound           bool   `json:"token_is_tied_to_our_certificate"`
	} `json:"certificate_binding"`
}

// Check does the whole job:
//  1. connect to Keycloak over HTTPS and show our client certificate,
//  2. ask for a token (the "client credentials" way: the app logs in as itself),
//  3. read the facts inside the token and build a report.
func (c *Client) Check(ctx context.Context) (*Report, error) {
	realmURL := strings.TrimRight(c.cfg.BaseURL, "/") + "/realms/" + url.PathEscape(c.cfg.Realm)
	tokenURL := realmURL + "/protocol/openid-connect/token"

	// No password and no client secret in this form. The certificate is the proof.
	form := url.Values{
		"grant_type": {"client_credentials"},
		"client_id":  {c.cfg.ClientID},
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, tokenURL, strings.NewReader(form.Encode()))
	if err != nil {
		return nil, err
	}
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	req.Header.Set("Accept", "application/json")

	resp, err := c.http.Do(req)
	if err != nil {
		return nil, fmt.Errorf("could not reach Keycloak: %w", err)
	}
	defer resp.Body.Close()

	body, err := io.ReadAll(io.LimitReader(resp.Body, maxBodyBytes))
	if err != nil {
		return nil, fmt.Errorf("could not read Keycloak's answer: %w", err)
	}

	if resp.StatusCode != http.StatusOK {
		var oe oauthError
		if json.Unmarshal(body, &oe) == nil && oe.Code != "" {
			return nil, fmt.Errorf("Keycloak said no (HTTP %d): %s: %s", resp.StatusCode, oe.Code, oe.Description)
		}
		return nil, fmt.Errorf("Keycloak said no (HTTP %d)", resp.StatusCode)
	}

	var tok tokenResponse
	if err := json.Unmarshal(body, &tok); err != nil {
		return nil, fmt.Errorf("Keycloak's answer was not valid JSON: %w", err)
	}
	if tok.AccessToken == "" {
		return nil, errors.New("Keycloak's answer did not contain a token")
	}

	cl, err := readClaims(tok.AccessToken)
	if err != nil {
		return nil, err
	}

	report := &Report{OK: true, Keycloak: realmURL}
	report.Message = "Keycloak accepted the client certificate and handed out a token."

	if resp.TLS != nil {
		report.TLS.Version = tls.VersionName(resp.TLS.Version)
		if len(resp.TLS.PeerCertificates) > 0 {
			report.TLS.ServerCertSubject = resp.TLS.PeerCertificates[0].Subject.String()
		}
	}
	report.TLS.ClientCertSubject = c.leaf.Subject.String()
	report.TLS.ClientCertExpires = c.leaf.NotAfter.UTC().Format(time.RFC3339)

	report.Token.Type = tok.TokenType
	report.Token.ExpiresInSeconds = tok.ExpiresIn
	report.Token.Scope = tok.Scope
	report.Token.ID = cl.TokenID
	report.Token.Issuer = cl.Issuer
	report.Token.ClientID = firstNonEmpty(cl.ClientID, cl.Party)
	report.Token.Username = cl.Username
	// The roles Keycloak wrote into the token. An empty list means "no role".
	report.Token.Roles = append([]string{}, cl.RealmAccess.Roles...)
	sort.Strings(report.Token.Roles)
	report.Token.IssuedAt = unixToRFC3339(cl.IssuedAt)
	report.Token.ExpiresAt = unixToRFC3339(cl.ExpiresAt)

	report.CertificateBinding.OurThumbprint = c.thumbprint
	report.CertificateBinding.TokenThumbprint = cl.Confirm.Thumbprint
	report.CertificateBinding.Bound = cl.Confirm.Thumbprint != "" && cl.Confirm.Thumbprint == c.thumbprint

	return report, nil
}

// readClaims opens the middle part of a JWT and reads the facts inside.
//
// A JWT looks like  header.payload.signature  (three parts, dots between).
// We do not check the signature here. We do not need to: we got the token
// straight from Keycloak over a connection we already proved is the real
// Keycloak. We only read the facts so we can show them.
func readClaims(token string) (*claims, error) {
	parts := strings.Split(token, ".")
	if len(parts) != 3 {
		return nil, errors.New("the token does not look like a JWT (expected three parts)")
	}
	payload, err := base64.RawURLEncoding.DecodeString(strings.TrimRight(parts[1], "="))
	if err != nil {
		return nil, fmt.Errorf("could not decode the token: %w", err)
	}
	var cl claims
	if err := json.Unmarshal(payload, &cl); err != nil {
		return nil, fmt.Errorf("could not read the facts inside the token: %w", err)
	}
	return &cl, nil
}

// Brief squeezes the report into one line, for quick checks of many cards.
func (r *Report) Brief() string {
	roles := "(none)"
	if len(r.Token.Roles) > 0 {
		roles = strings.Join(r.Token.Roles, ",")
	}
	tied := "no"
	if r.CertificateBinding.Bound {
		tied = "yes"
	}
	return fmt.Sprintf("ok  client=%s  roles=%s  tied-to-card=%s  expires-in=%ds",
		r.Token.ClientID, roles, tied, r.Token.ExpiresInSeconds)
}

func firstNonEmpty(values ...string) string {
	for _, v := range values {
		if v != "" {
			return v
		}
	}
	return ""
}

func unixToRFC3339(seconds int64) string {
	if seconds <= 0 {
		return ""
	}
	return time.Unix(seconds, 0).UTC().Format(time.RFC3339)
}
