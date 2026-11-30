# go-app/ : the test program

A small program written in Go. It does one thing:

1. walk up to Keycloak,
2. show a client certificate (an ID card),
3. ask for a token (a hall pass),
4. print what it learned, including the **role** on the pass.

It can show its own card, or any of the web app's four cards: admin,
teacher, student, parent. So it is a quick way to check that Keycloak, the
certificates, the users and the roles are all set up right. Think of a store
manager who tries every staff badge on every door before the store opens.

New to the words? Read the word list in the [main README](../README.md#7-words-you-will-meet) first.

## Files

| File | What it does |
|---|---|
| `main.go` | Reads the settings, runs the check, prints the result |
| `keycloak.go` | Loads the certificate files and talks to Keycloak |
| `keycloak_test.go` | Tests. They start a pretend Keycloak, so no real one is needed. |
| `go.mod` | Names the project. There are no outside libraries: everything used comes with Go. |
| `Containerfile` | The recipe for the container image |
| `.containerignore` | Keeps the private key out of the image |
| `certs/` | Made by `../keycloak/make-certs.sh` |

What is in `certs/`:

| File | What it is |
|---|---|
| `ca.crt` | The stamp we trust |
| `client.crt`, `client.key` | This program's own ID card (`go-app`) and its secret |
| `admin.crt`, `teacher.crt`, `student.crt`, `parent.crt` | Copies of the web app's four cards. Cards are public. Their keys are **not** copied here. They stay in `../java-app/certs/`. |

---

## Run it

Keycloak must be running first (`../demo.sh up`).

### The easy way

```bash
../demo.sh test            # one line for every card
../demo.sh test teacher    # the full report for one card
```

The first command prints:

```
  go-app   ok  client=go-app  roles=(none)  tied-to-card=yes  expires-in=300s
  admin    ok  client=admin-card  roles=admin  tied-to-card=yes  expires-in=300s
  teacher  ok  client=teacher-card  roles=teacher  tied-to-card=yes  expires-in=300s
  student  ok  client=student-card  roles=student  tied-to-card=yes  expires-in=300s
  parent   ok  client=parent-card  roles=parent  tied-to-card=yes  expires-in=300s
  cheat    refused  (the student card asked for an admin pass, and Keycloak said no)
```

The `cheat` line is a test that is *supposed* to fail. A good test checks
both things: that the right card gets in, and that the wrong card does not.

### In a container, by hand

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

`uid=65532` is the user the program runs as inside the container.
`mode=0400` means only that user may read the key.

To show the **teacher** card instead, hand over the teacher's key and say
which certificate and which name go with it:

```bash
podman run --rm --pod hallpass \
  --secret hallpass-card-teacher,target=client.key,uid=65532,mode=0400 \
  --env KEYCLOAK_CLIENT_ID=teacher-card \
  --env CLIENT_CERT_FILE=/certs/teacher.crt \
  localhost/hallpass-go-app:latest
```

(The secret `hallpass-card-teacher` is made by `../demo.sh up`.)

### Straight on your computer (needs Go 1.24 or newer)

```bash
# its own card
go run .

# the teacher card: certificate from here, key from the web app's folder
go run . -client-id teacher-card -cert certs/teacher.crt -key ../java-app/certs/teacher.key

# the same, as one short line
go run . -brief -client-id teacher-card -cert certs/teacher.crt -key ../java-app/certs/teacher.key
```

This works because Keycloak's door 8443 is also open on your own computer.

---

## What it prints

The full report for the teacher card:

```json
{
  "ok": true,
  "message": "Keycloak accepted the client certificate and handed out a token.",
  "keycloak": "https://localhost:8443/realms/school",
  "tls": {
    "version": "TLS 1.3",
    "server_cert_subject": "CN=localhost,O=Maple Street School",
    "client_cert_subject": "CN=teacher-card,O=Maple Street School",
    "client_cert_expires": "2027-11-30T23:43:23Z"
  },
  "token": {
    "type": "Bearer",
    "expires_in_seconds": 300,
    "scope": "profile",
    "id": "trrtcc:06b361cf-49b2-44d9-b7da-273ebc8b672f",
    "issuer": "https://localhost:8443/realms/school",
    "client_id": "teacher-card",
    "username": "service-account-teacher-card",
    "roles": [
      "teacher"
    ],
    "issued_at": "2026-11-30T23:50:31Z",
    "expires_at": "2026-11-30T23:55:31Z"
  },
  "certificate_binding": {
    "our_certificate_thumbprint": "14ZPS5CIxKQuXYSVbcwhWg_b-QHl7SebgHyWt0UEErc",
    "thumbprint_inside_token": "14ZPS5CIxKQuXYSVbcwhWg_b-QHl7SebgHyWt0UEErc",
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
| `tls.client_cert_subject` | The name on the ID card we showed |
| `tls.client_cert_expires` | When that ID card runs out |
| `token.type` | `Bearer` means "whoever carries this may use it", like a movie ticket |
| `token.expires_in_seconds` | How long the pass works: 300 seconds is five minutes |
| `token.issuer` | Who made the pass |
| `token.client_id` | The name Keycloak knows the card by |
| `token.username` | The user in Keycloak that belongs to the card |
| `token.roles` | **The roles of that user.** `[]` means "no role". |
| `certificate_binding` | See below |

**The token itself is never printed.** A token is like a key. You can tell a
friend "I have a key to the gym", but you do not hand out copies.

### Where the role comes from

The program does not know any roles. It only reads what Keycloak wrote into
the token:

```json
"realm_access": { "roles": ["teacher"] }
```

Keycloak found the role like this: the card `teacher-card` belongs to the
user `service-account-teacher-card`, and that user has the role `teacher`.
All of that is set up in `../keycloak/realm/school-realm.json`.

The program's own card, `go-app`, has a user with no role. Its report says
`"roles": []`. It gets a pass, but the pass opens nothing.

### The fingerprint check

A **fingerprint** (also called thumbprint) is a short code worked out from a
file. Change one letter of the file and the code is completely different.
It is like the barcode on a cereal box: that barcode means that product and
nothing else.

Keycloak works out the fingerprint of the certificate we showed and writes it
*into* the token. Our program works out the fingerprint of the same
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

`demo.sh` uses this for the `cheat` line: there, code 1 is the *good* answer.

---

## Settings

Each setting can be given as an option or as an environment variable. An
option wins over an environment variable.

| Option | Environment variable | Default | Meaning |
|---|---|---|---|
| `-url` | `KEYCLOAK_URL` | `https://localhost:8443` | Where Keycloak is |
| `-realm` | `KEYCLOAK_REALM` | `school` | Which realm |
| `-client-id` | `KEYCLOAK_CLIENT_ID` | `go-app` | The name Keycloak knows the card by |
| `-cert` | `CLIENT_CERT_FILE` | `certs/client.crt` | The ID card |
| `-key` | `CLIENT_KEY_FILE` | `certs/client.key` | The card's secret |
| `-ca` | `CA_CERT_FILE` | `certs/ca.crt` | The stamp we trust |
| `-timeout` | (none) | `10s` | How long to wait |
| `-brief` | (none) | off | Print one short line instead of the full report |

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

1. `tls.LoadX509KeyPair` loads the certificate and the key. It also checks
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
   client_id=teacher-card
   ```

   Look closely: **no password**. While the HTTPS line was being set up,
   Go showed the certificate, and that was the proof.
2. If Keycloak says no, the program reads the reason from the answer and
   stops.
3. If Keycloak says yes, the program takes the token and reads the facts
   inside it: who it is for, which roles, when it ends.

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

**`Brief`** squeezes the report into one line.

---

## Tests

```bash
go test ./...
```

The tests need no Keycloak and no certificate files. Each test:

1. makes a throw-away CA and certificates in memory,
2. starts a pretend Keycloak that asks for a client certificate and knows
   the four roles,
3. runs the real code against it.

| Test | What it proves |
|---|---|
| Success | With the right card you get a token, and the fingerprints match |
| Each card gets its own role | The admin card reports `admin`, the teacher card `teacher`, and so on |
| Card without a role | The report says `"roles": []`, not something broken |
| Student cannot get an admin pass | The student's card asking for the admin's pass is refused |
| Brief output | `-brief` prints exactly one line, with the role in it |
| Wrong name | A card that says `go-app` cannot get a pass under another name |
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
# The student's card asks for the admin's pass: refused.
go run . -client-id admin-card -cert certs/student.crt -key ../java-app/certs/student.key

# The teacher's card with the PARENT's key. The two do not belong together,
# so the program stops before it even calls Keycloak.
go run . -client-id teacher-card -cert certs/teacher.crt -key ../java-app/certs/parent.key

# Ask for a realm that does not exist.
go run . -realm playground

# Use plain http. The program stops before it sends anything.
go run . -url http://localhost:8443
```

The second one is worth a thought. A card is public. Anyone may copy
`teacher.crt`. But without `teacher.key` the copy is useless, the same way
knowing someone's locker number does not open the locker.

---

## What the Containerfile does

Two stages. Picture a kitchen with two tables.

**Table 1, "build".** A big image with the Go compiler. It checks the code
(`go vet`), runs the tests and builds one program file.

**Table 2, the final image.** It starts from `scratch`, which means
*completely empty*. Then it gets the program, `ca.crt`, its own card
`client.crt`, and copies of the four other cards. There is no shell and
there are no other tools inside. An empty lunchbox with only a sandwich in
it: nothing extra to spill.

No private key is in the image. The key for the card being shown arrives as
a podman secret at `/run/secrets/client.key` when the container starts.

---

## Problems and fixes

| What you see | Why | Fix |
|---|---|---|
| `could not load the client certificate and key` | Files missing, or the `.crt` and `.key` do not belong together | Check `-cert` and `-key`, or run `../keycloak/make-certs.sh --force` and rebuild |
| `could not reach Keycloak ... connection refused` | Keycloak is not running | `../demo.sh up` |
| `certificate signed by unknown authority` | `ca.crt` here is not the CA that signed Keycloak's certificate | Did you make new certs? Rebuild and restart everything |
| `Keycloak said no (HTTP 401): invalid_client` | The name or stamp on the card does not match Keycloak's list | Same fix, or check `-client-id` |
| `Keycloak said no (HTTP 404)` | Wrong realm name | Check `-realm` |
| `roles=(none)` for one of the four cards | Keycloak sent no role | Check `users` and `scopeMappings` in `../keycloak/realm/school-realm.json` |
| In a container: `permission denied` on the key | The secret was given to the wrong user | Use `uid=65532,mode=0400` |
