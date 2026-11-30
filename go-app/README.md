# go-app/ : the test program

A small program written in Go. It does one thing:

1. walk up to Keycloak,
2. show a client certificate (an ID card),
3. ask for a token (a hall pass),
4. print what it learned.

It is a quick way to check that Keycloak and the certificates are set up
right. Think of a store manager who sends one test truck to the back door
before the real deliveries start.

New to the words? Read the word list in the [main README](../README.md#6-words-you-will-meet) first.

## Files

| File | What it does |
|---|---|
| `main.go` | Reads the settings, runs the check, prints the result |
| `keycloak.go` | Loads the certificate files and talks to Keycloak |
| `keycloak_test.go` | Tests. They start a pretend Keycloak, so no real one is needed. |
| `go.mod` | Names the project. There are no outside libraries: everything used comes with Go. |
| `Containerfile` | The recipe for the container image |
| `.containerignore` | Keeps the private key out of the image |
| `certs/` | Made by `../keycloak/make-certs.sh`: `ca.crt`, `client.crt`, `client.key` |

---

## Run it

Keycloak must be running first (`../demo.sh up`).

### In a container

```bash
# build
podman build -t localhost/hallpass-go-app:latest .

# hand over the private key as a sealed envelope (a podman secret)
podman secret create hallpass-go-key certs/client.key

# run once inside the pod, then throw the container away (--rm)
podman run --rm --pod hallpass \
  --secret hallpass-go-key,target=client.key,uid=65532,mode=0400 \
  localhost/hallpass-go-app:latest
```

Or simply: `../demo.sh test`

`uid=65532` is the user the program runs as inside the container.
`mode=0400` means only that user may read the key.

### Straight on your computer (needs Go 1.24 or newer)

```bash
go run .
```

This works because Keycloak's door 8443 is also open on your own computer,
and the program looks for its files in `certs/` by default.

---

## What it prints

```json
{
  "ok": true,
  "message": "Keycloak accepted the client certificate and handed out a token.",
  "keycloak": "https://localhost:8443/realms/school",
  "tls": {
    "version": "TLS 1.3",
    "server_cert_subject": "CN=localhost,O=Maple Street School",
    "client_cert_subject": "CN=go-app,O=Maple Street School",
    "client_cert_expires": "2027-11-30T22:46:09Z"
  },
  "token": {
    "type": "Bearer",
    "expires_in_seconds": 300,
    "scope": "profile email",
    "id": "trrtcc:95e7cabe-56a0-41fb-bce8-a59f45702c11",
    "issuer": "https://localhost:8443/realms/school",
    "client_id": "go-app",
    "username": "service-account-go-app",
    "issued_at": "2026-11-30T22:51:20Z",
    "expires_at": "2026-11-30T22:56:20Z"
  },
  "certificate_binding": {
    "our_certificate_thumbprint": "2vHuAV1MJm2tr-Nu9gLNLbPWdYYfSYM4-ia0ZMfI5_g",
    "thumbprint_inside_token": "2vHuAV1MJm2tr-Nu9gLNLbPWdYYfSYM4-ia0ZMfI5_g",
    "token_is_tied_to_our_certificate": true
  }
}
```

Your dates, ids and fingerprints will be different.

| Part | In plain words |
|---|---|
| `ok` | Did it work? |
| `tls.version` | How strong the lock on the line is. TLS 1.3 is the newest. |
| `tls.server_cert_subject` | The name on Keycloak's door sign |
| `tls.client_cert_subject` | The name on our ID card |
| `tls.client_cert_expires` | When our ID card runs out |
| `token.type` | `Bearer` means "whoever carries this may use it", like a movie ticket |
| `token.expires_in_seconds` | How long the pass works: 300 seconds is five minutes |
| `token.issuer` | Who made the pass |
| `token.client_id` | Who the pass is for |
| `token.username` | Keycloak makes a small helper account for each app that logs in as itself. This is its name. |
| `certificate_binding` | See below |

**The token itself is never printed.** A token is like a key. You can tell a
friend "I have a key to the gym", but you do not hand out copies.

### The fingerprint check

A **fingerprint** (also called thumbprint) is a short code worked out from a
file. Change one letter of the file and the code is completely different.
It is like the barcode on a cereal box: that barcode means that product and
nothing else.

Keycloak works out the fingerprint of the certificate we showed and writes it
*into* the token. Our program works out the fingerprint of its own
certificate. If the two are equal, `token_is_tied_to_our_certificate` is
`true`.

Why bother? Imagine a hall pass with your student number written on it. If
someone finds your pass on the floor, a teacher who checks both the pass and
the ID card will catch them.

### Exit codes

When a program ends it leaves a number behind. Scripts read that number.

| Code | Meaning |
|---|---|
| 0 | It worked |
| 1 | It did not work (the reason is printed) |
| 2 | The program was started with a wrong option |

---

## Settings

Each setting can be given as an option or as an environment variable. An
option wins over an environment variable.

| Option | Environment variable | Default | Meaning |
|---|---|---|---|
| `-url` | `KEYCLOAK_URL` | `https://localhost:8443` | Where Keycloak is |
| `-realm` | `KEYCLOAK_REALM` | `school` | Which realm |
| `-client-id` | `KEYCLOAK_CLIENT_ID` | `go-app` | The name this app is known by |
| `-cert` | `CLIENT_CERT_FILE` | `certs/client.crt` | Our ID card |
| `-key` | `CLIENT_KEY_FILE` | `certs/client.key` | The card's secret |
| `-ca` | `CA_CERT_FILE` | `certs/ca.crt` | The stamp we trust |
| `-timeout` | (none) | `10s` | How long to wait |

Show the list any time with `go run . -h`.

---

## How the code works

### `main.go`

`main` hands everything to a function named `run` and exits with the number
`run` gives back. `run` gets its inputs passed in (the options, a way to read
environment variables, where to print). That makes it easy to test: a test
can call `run` with pretend inputs and look at what it printed.

### `keycloak.go`

**`NewClient`** gets everything ready:

1. `tls.LoadX509KeyPair` loads `client.crt` and `client.key`. It also checks
   that the two belong together.
2. It reads `ca.crt` and puts it in a brand-new, empty trust list. This
   matters. By default a program trusts every well-known CA in the world.
   We want to trust exactly one.
3. It builds an HTTPS client with those two things and a timeout. A timeout
   is important: without one, a program can wait for ever.

**`Check`** does the work:

1. It sends a small form to Keycloak's token address:

   ```
   grant_type=client_credentials
   client_id=go-app
   ```

   Look closely: **no password**. While the HTTPS line was being set up,
   Go showed our certificate, and that was the proof.
2. If Keycloak says no, the program reads the reason from the answer and
   stops.
3. If Keycloak says yes, the program takes the token and reads the facts
   inside it.

**`readClaims`** opens the token. A token has three parts with dots between:

```
header.payload.signature
```

The middle part holds the facts ("claims"). It is ordinary JSON, packed in a
letter code called Base64. The function unpacks it.

It does **not** check the signature, and here that is fine. We received the
token directly from Keycloak, over a line where Keycloak had already proved
who it is. If you buy milk at the store's own checkout you do not doubt that
it came from that store. A program that *receives* tokens from strangers is
different: it must check the signature every time.

---

## Tests

```bash
go test ./...
```

The tests need no Keycloak and no certificate files. Each test:

1. makes a throw-away CA and certificates in memory,
2. starts a pretend Keycloak that asks for a client certificate,
3. runs the real code against it.

| Test | What it proves |
|---|---|
| Success | With the right card you get a token, and the fingerprints match |
| Wrong name | A card that says `go-app` cannot get a pass for `java-app` |
| Card from another CA | A card with a stranger's stamp is refused |
| Server not trusted | The program refuses to talk to a server whose stamp it does not know |
| Bad settings | `http://` addresses and missing files are refused at once |
| Output | The output is valid JSON and never contains the token |
| Exit code | A failure gives code 1 and a clear message |
| Garbage token | Text that is not a real token is refused, not guessed at |

The container build runs these tests too. If one fails, no image is built.

---

## Try to break it

Good ways to learn. Run these from this folder while the demo is up.

```bash
# Pretend to be the Java app. Our card says "go-app", so: refused.
go run . -client-id java-app

# Show the Java app's card but keep our own name: refused.
go run . -cert ../java-app/certs/client.crt -key ../java-app/certs/client.key

# Ask for a realm that does not exist.
go run . -realm playground

# Use plain http. The program stops before it sends anything.
go run . -url http://localhost:8443
```

---

## What the Containerfile does

Two stages. Picture a kitchen with two tables.

**Table 1, "build".** A big image with the Go compiler. It checks the code
(`go vet`), runs the tests and builds one program file.

**Table 2, the final image.** It starts from `scratch`, which means
*completely empty*. Then it gets three files: the program, `ca.crt` and
`client.crt`. There is no shell and there are no other tools inside. An
empty lunchbox with only a sandwich in it: nothing extra to spill.

The private key is not in the image. It arrives as a podman secret at
`/run/secrets/client.key` when the container starts.

---

## Problems and fixes

| What you see | Why | Fix |
|---|---|---|
| `could not load the client certificate and key` | Files missing, or the `.crt` and `.key` do not belong together | `../keycloak/make-certs.sh` |
| `could not reach Keycloak ... connection refused` | Keycloak is not running | `../demo.sh up` |
| `certificate signed by unknown authority` | `ca.crt` here is not the CA that signed Keycloak's certificate | Did you make new certs? Rebuild and restart everything |
| `Keycloak said no (HTTP 401): invalid_client` | The name or stamp on the card does not match Keycloak's list | Same fix, or check `-client-id` |
| `Keycloak said no (HTTP 404)` | Wrong realm name | Check `-realm` |
| In a container: `permission denied` on the key | The secret was given to the wrong user | Use `uid=65532,mode=0400` |
