package main

import (
	"bytes"
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/base64"
	"encoding/json"
	"encoding/pem"
	"math/big"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// ---------------------------------------------------------------------------
// Test helpers: a tiny certificate printer and a pretend Keycloak.
// ---------------------------------------------------------------------------

// testCA is a throw-away certificate authority that lives only in memory.
type testCA struct {
	cert *x509.Certificate
	key  *ecdsa.PrivateKey
	pem  []byte
}

func newTestCA(t *testing.T, name string) *testCA {
	t.Helper()
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	tmpl := &x509.Certificate{
		SerialNumber:          big.NewInt(1),
		Subject:               pkix.Name{CommonName: name},
		NotBefore:             time.Now().Add(-time.Minute),
		NotAfter:              time.Now().Add(time.Hour),
		IsCA:                  true,
		BasicConstraintsValid: true,
		KeyUsage:              x509.KeyUsageCertSign,
	}
	der, err := x509.CreateCertificate(rand.Reader, tmpl, tmpl, &key.PublicKey, key)
	if err != nil {
		t.Fatal(err)
	}
	cert, err := x509.ParseCertificate(der)
	if err != nil {
		t.Fatal(err)
	}
	return &testCA{cert: cert, key: key, pem: pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: der})}
}

// issue makes a certificate signed by this CA and returns it as PEM text.
func (ca *testCA) issue(t *testing.T, commonName string, usage x509.ExtKeyUsage) (certPEM, keyPEM []byte) {
	t.Helper()
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	serial, err := rand.Int(rand.Reader, big.NewInt(1<<62))
	if err != nil {
		t.Fatal(err)
	}
	tmpl := &x509.Certificate{
		SerialNumber: serial,
		Subject:      pkix.Name{CommonName: commonName},
		NotBefore:    time.Now().Add(-time.Minute),
		NotAfter:     time.Now().Add(time.Hour),
		KeyUsage:     x509.KeyUsageDigitalSignature,
		ExtKeyUsage:  []x509.ExtKeyUsage{usage},
	}
	if usage == x509.ExtKeyUsageServerAuth {
		tmpl.IPAddresses = []net.IP{net.ParseIP("127.0.0.1")}
		tmpl.DNSNames = []string{"localhost"}
	}
	der, err := x509.CreateCertificate(rand.Reader, tmpl, ca.cert, &key.PublicKey, ca.key)
	if err != nil {
		t.Fatal(err)
	}
	keyDER, err := x509.MarshalPKCS8PrivateKey(key)
	if err != nil {
		t.Fatal(err)
	}
	return pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: der}),
		pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: keyDER})
}

func writeFile(t *testing.T, dir, name string, data []byte) string {
	t.Helper()
	path := filepath.Join(dir, name)
	if err := os.WriteFile(path, data, 0o600); err != nil {
		t.Fatal(err)
	}
	return path
}

// fakeToken builds a JWT-shaped string. The signature part is nonsense on
// purpose: the program under test must not depend on it.
func fakeToken(t *testing.T, payload map[string]any) string {
	t.Helper()
	body, err := json.Marshal(payload)
	if err != nil {
		t.Fatal(err)
	}
	enc := base64.RawURLEncoding.EncodeToString
	return enc([]byte(`{"alg":"RS256","typ":"JWT"}`)) + "." + enc(body) + "." + enc([]byte("not-a-real-signature"))
}

// rolesOnTheList is the pretend Keycloak's list: which card has which role.
// A card that is not listed here (like go-app) has no role.
var rolesOnTheList = map[string][]string{
	"admin-card":   {"admin"},
	"teacher-card": {"teacher"},
	"student-card": {"student"},
	"parent-card":  {"parent"},
}

// startFakeKeycloak starts an HTTPS server that behaves like Keycloak's token
// endpoint with "https-client-auth=request":
//   - it asks for a client certificate but lets you connect without one,
//   - a certificate from an unknown CA is refused during the TLS handshake,
//   - the certificate's name (CN) must equal the client_id in the form,
//   - the token carries the roles of that client.
func startFakeKeycloak(t *testing.T, ca *testCA) *httptest.Server {
	t.Helper()

	mux := http.NewServeMux()
	mux.HandleFunc("POST /realms/school/protocol/openid-connect/token", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		deny := func(status int, code, description string) {
			w.WriteHeader(status)
			_ = json.NewEncoder(w).Encode(map[string]string{"error": code, "error_description": description})
		}

		if err := r.ParseForm(); err != nil {
			deny(http.StatusBadRequest, "invalid_request", "bad form")
			return
		}
		if r.PostForm.Get("grant_type") != "client_credentials" {
			deny(http.StatusBadRequest, "unsupported_grant_type", "only client_credentials is supported")
			return
		}
		if r.PostForm.Has("client_secret") {
			deny(http.StatusBadRequest, "invalid_request", "the test expects no client secret")
			return
		}
		clientID := r.PostForm.Get("client_id")
		if len(r.TLS.PeerCertificates) == 0 || r.TLS.PeerCertificates[0].Subject.CommonName != clientID {
			deny(http.StatusUnauthorized, "invalid_client", "Invalid client or Invalid client credentials")
			return
		}

		sum := sha256.Sum256(r.TLS.PeerCertificates[0].Raw)
		now := time.Now().Unix()
		payload := map[string]any{
			"iss":                "https://" + r.Host + "/realms/school",
			"sub":                "11111111-2222-3333-4444-555555555555",
			"azp":                clientID,
			"client_id":          clientID,
			"preferred_username": "service-account-" + clientID,
			"jti":                "test-token-id",
			"iat":                now,
			"exp":                now + 300,
			"cnf":                map[string]string{"x5t#S256": base64.RawURLEncoding.EncodeToString(sum[:])},
		}
		// Like Keycloak, leave the whole "realm_access" part out when there is no role.
		if roles, ok := rolesOnTheList[clientID]; ok {
			payload["realm_access"] = map[string]any{"roles": roles}
		}
		token := fakeToken(t, payload)
		_ = json.NewEncoder(w).Encode(map[string]any{
			"access_token": token,
			"token_type":   "Bearer",
			"expires_in":   300,
			"scope":        "profile email",
		})
	})

	serverCert, serverKey := ca.issue(t, "localhost", x509.ExtKeyUsageServerAuth)
	pair, err := tls.X509KeyPair(serverCert, serverKey)
	if err != nil {
		t.Fatal(err)
	}
	clientCAs := x509.NewCertPool()
	clientCAs.AddCert(ca.cert)

	srv := httptest.NewUnstartedServer(mux)
	srv.TLS = &tls.Config{
		Certificates: []tls.Certificate{pair},
		ClientAuth:   tls.VerifyClientCertIfGiven,
		ClientCAs:    clientCAs,
		MinVersion:   tls.VersionTLS12,
	}
	srv.StartTLS()
	t.Cleanup(srv.Close)
	return srv
}

// testSetup holds one fake Keycloak plus matching certificate files on disk.
type testSetup struct {
	cfg Config
	dir string
	ca  *testCA
}

func newTestSetup(t *testing.T) *testSetup {
	t.Helper()
	ca := newTestCA(t, "Test School CA")
	srv := startFakeKeycloak(t, ca)
	dir := t.TempDir()
	s := &testSetup{
		ca:  ca,
		dir: dir,
		cfg: Config{
			BaseURL: srv.URL,
			Realm:   "school",
			CAFile:  writeFile(t, dir, "ca.crt", ca.pem),
			Timeout: 5 * time.Second,
		},
	}
	s.useCard(t, "go-app")
	return s
}

// useCard makes a fresh certificate with the given name and switches the
// settings over to it, the way demo.sh switches between ID cards.
func (s *testSetup) useCard(t *testing.T, clientID string) {
	t.Helper()
	cert, key := s.ca.issue(t, clientID, x509.ExtKeyUsageClientAuth)
	s.cfg.ClientID = clientID
	s.cfg.CertFile = writeFile(t, s.dir, clientID+".crt", cert)
	s.cfg.KeyFile = writeFile(t, s.dir, clientID+".key", key)
}

func mustCheck(t *testing.T, cfg Config) (*Report, error) {
	t.Helper()
	client, err := NewClient(cfg)
	if err != nil {
		t.Fatalf("NewClient: %v", err)
	}
	defer client.Close()
	return client.Check(context.Background())
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

func TestCheckSucceedsWithTrustedClientCertificate(t *testing.T) {
	s := newTestSetup(t)

	report, err := mustCheck(t, s.cfg)
	if err != nil {
		t.Fatalf("expected success, got error: %v", err)
	}

	if !report.OK {
		t.Error("report.OK should be true")
	}
	if report.Token.Type != "Bearer" || report.Token.ExpiresInSeconds != 300 {
		t.Errorf("unexpected token facts: %+v", report.Token)
	}
	if report.Token.ClientID != "go-app" || report.Token.Username != "service-account-go-app" {
		t.Errorf("unexpected identity facts: %+v", report.Token)
	}
	if !strings.HasSuffix(report.Token.Issuer, "/realms/school") {
		t.Errorf("unexpected issuer: %q", report.Token.Issuer)
	}
	if !report.CertificateBinding.Bound {
		t.Errorf("token should be tied to our certificate: %+v", report.CertificateBinding)
	}
	if report.TLS.ClientCertSubject != "CN=go-app" || report.TLS.ServerCertSubject != "CN=localhost" {
		t.Errorf("unexpected TLS facts: %+v", report.TLS)
	}
	if report.TLS.Version != "TLS 1.3" {
		t.Errorf("expected TLS 1.3, got %q", report.TLS.Version)
	}
}

func TestEachCardGetsItsOwnRole(t *testing.T) {
	s := newTestSetup(t)

	for clientID, wantRoles := range rolesOnTheList {
		s.useCard(t, clientID)
		report, err := mustCheck(t, s.cfg)
		if err != nil {
			t.Fatalf("%s: expected success, got error: %v", clientID, err)
		}
		if strings.Join(report.Token.Roles, ",") != strings.Join(wantRoles, ",") {
			t.Errorf("%s: roles = %v, want %v", clientID, report.Token.Roles, wantRoles)
		}
		if report.Token.ClientID != clientID {
			t.Errorf("%s: token is for %q", clientID, report.Token.ClientID)
		}
	}
}

func TestCardWithoutRoleReportsAnEmptyList(t *testing.T) {
	s := newTestSetup(t) // go-app has no role

	report, err := mustCheck(t, s.cfg)
	if err != nil {
		t.Fatalf("expected success, got error: %v", err)
	}
	if report.Token.Roles == nil || len(report.Token.Roles) != 0 {
		t.Errorf("roles should be an empty list, got %#v", report.Token.Roles)
	}
	out, err := json.Marshal(report)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(out), `"roles":[]`) {
		t.Errorf("JSON should say \"roles\":[] and not null: %s", out)
	}
}

func TestStudentCardCannotGetAnAdminPass(t *testing.T) {
	s := newTestSetup(t)
	s.useCard(t, "student-card")
	s.cfg.ClientID = "admin-card" // the card says student, the request says admin

	_, err := mustCheck(t, s.cfg)
	if err == nil || !strings.Contains(err.Error(), "invalid_client") {
		t.Fatalf("expected an invalid_client error, got: %v", err)
	}
}

func TestBriefOutputIsOneLineWithTheRole(t *testing.T) {
	s := newTestSetup(t)
	s.useCard(t, "teacher-card")
	args := []string{
		"-brief",
		"-url", s.cfg.BaseURL,
		"-client-id", s.cfg.ClientID,
		"-cert", s.cfg.CertFile,
		"-key", s.cfg.KeyFile,
		"-ca", s.cfg.CAFile,
	}
	var stdout, stderr bytes.Buffer

	code := run(context.Background(), args, func(string) string { return "" }, &stdout, &stderr)
	if code != 0 {
		t.Fatalf("exit code %d, stderr: %s", code, stderr.String())
	}
	want := "ok  client=teacher-card  roles=teacher  tied-to-card=yes  expires-in=300s\n"
	if stdout.String() != want {
		t.Errorf("brief output = %q, want %q", stdout.String(), want)
	}
}

func TestCheckFailsWhenCertificateNameDoesNotMatchClientID(t *testing.T) {
	s := newTestSetup(t)
	s.cfg.ClientID = "java-app" // our card says "go-app"

	_, err := mustCheck(t, s.cfg)
	if err == nil || !strings.Contains(err.Error(), "invalid_client") {
		t.Fatalf("expected an invalid_client error, got: %v", err)
	}
}

func TestCheckFailsWhenClientCertificateIsFromAnotherCA(t *testing.T) {
	s := newTestSetup(t)
	stranger := newTestCA(t, "Some Other School CA")
	cert, key := stranger.issue(t, "go-app", x509.ExtKeyUsageClientAuth)
	s.cfg.CertFile = writeFile(t, s.dir, "stranger.crt", cert)
	s.cfg.KeyFile = writeFile(t, s.dir, "stranger.key", key)

	_, err := mustCheck(t, s.cfg)
	if err == nil {
		t.Fatal("expected the TLS handshake to fail for a certificate from an unknown CA")
	}
}

func TestCheckFailsWhenServerIsNotTrusted(t *testing.T) {
	s := newTestSetup(t)
	stranger := newTestCA(t, "Some Other School CA")
	s.cfg.CAFile = writeFile(t, s.dir, "other-ca.crt", stranger.pem)

	_, err := mustCheck(t, s.cfg)
	if err == nil || !strings.Contains(err.Error(), "could not reach Keycloak") {
		t.Fatalf("expected a trust error, got: %v", err)
	}
}

func TestNewClientRejectsBadSettings(t *testing.T) {
	s := newTestSetup(t)

	plainHTTP := s.cfg
	plainHTTP.BaseURL = "http://localhost:8080"
	if _, err := NewClient(plainHTTP); err == nil {
		t.Error("expected an error for a non-https address")
	}

	missingKey := s.cfg
	missingKey.KeyFile = filepath.Join(s.dir, "does-not-exist.key")
	if _, err := NewClient(missingKey); err == nil {
		t.Error("expected an error for a missing key file")
	}

	emptyCA := s.cfg
	emptyCA.CAFile = writeFile(t, s.dir, "empty.crt", []byte("not a certificate"))
	if _, err := NewClient(emptyCA); err == nil {
		t.Error("expected an error for a CA file without a certificate")
	}
}

func TestRunPrintsJSONAndNeverTheToken(t *testing.T) {
	s := newTestSetup(t)
	args := []string{
		"-url", s.cfg.BaseURL,
		"-cert", s.cfg.CertFile,
		"-key", s.cfg.KeyFile,
		"-ca", s.cfg.CAFile,
	}
	var stdout, stderr bytes.Buffer

	code := run(context.Background(), args, func(string) string { return "" }, &stdout, &stderr)
	if code != 0 {
		t.Fatalf("exit code %d, stderr: %s", code, stderr.String())
	}

	var report Report
	if err := json.Unmarshal(stdout.Bytes(), &report); err != nil {
		t.Fatalf("output is not valid JSON: %v\n%s", err, stdout.String())
	}
	if !report.OK {
		t.Error("report.OK should be true")
	}
	if strings.Contains(stdout.String(), "not-a-real-signature") || strings.Contains(stdout.String(), "access_token") {
		t.Error("the output must not contain the token itself")
	}
}

func TestRunReturnsNonZeroOnFailure(t *testing.T) {
	s := newTestSetup(t)
	env := map[string]string{
		"KEYCLOAK_URL":       s.cfg.BaseURL,
		"KEYCLOAK_CLIENT_ID": "nobody",
		"CLIENT_CERT_FILE":   s.cfg.CertFile,
		"CLIENT_KEY_FILE":    s.cfg.KeyFile,
		"CA_CERT_FILE":       s.cfg.CAFile,
	}
	var stdout, stderr bytes.Buffer

	code := run(context.Background(), nil, func(k string) string { return env[k] }, &stdout, &stderr)
	if code != 1 {
		t.Fatalf("expected exit code 1, got %d", code)
	}
	if stdout.Len() != 0 {
		t.Errorf("nothing should be printed to stdout on failure, got: %s", stdout.String())
	}
	if !strings.Contains(stderr.String(), "invalid_client") {
		t.Errorf("stderr should explain the problem, got: %s", stderr.String())
	}
}

func TestReadClaimsRejectsGarbage(t *testing.T) {
	for _, bad := range []string{"", "only.two", "a.b.c.d", "aaa.!!!.ccc", "aaa.bm90LWpzb24.ccc"} {
		if _, err := readClaims(bad); err == nil {
			t.Errorf("expected an error for token %q", bad)
		}
	}
}
