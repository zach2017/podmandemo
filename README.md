# Hall Pass: logging in with a certificate instead of a password

This project shows how a program can prove who it is **without a password**.
It shows an ID card instead. The grown-up name for that card is a
**client certificate**.

There are three parts, one folder each:

| Folder | What it is | Job |
|---|---|---|
| [`keycloak/`](keycloak/README.md) | Keycloak, a login server | Checks ID cards and hands out passes |
| [`java-app/`](java-app/README.md) | A web app (Java 25, Spring Boot, Tailwind CSS, JavaScript) | Has a button. Press it and the app gets a pass and shows it to you |
| [`go-app/`](go-app/README.md) | A small test program (Go) | Gets a pass too, then prints what it learned |

Each part is built into a container image with `podman build`.

---

## 1. The story

### At school

You need to leave class, so you walk to the **front office**.

1. First **you check the sign on the door**. Is this the real office, and not
   a prank? The sign has the principal's stamp on it, so you believe it.
2. Then **the office checks you**. You hold up your **student ID card**. The
   secretary checks two things: the card has the principal's stamp, and your
   name is on the class list.
3. The secretary gives you a **hall pass**. It has a time on it. After five
   minutes it is no good any more.

Nobody asked you for a password. Your ID card was enough.

### At the grocery store

A bread truck pulls up to the back door of the store.

1. **The driver checks the sign** on the door. Right store? Good.
2. **The store clerk checks the driver's badge.** The badge was printed by
   head office, and the bakery is on the list of approved suppliers.
3. The clerk hands over a **delivery slip** for today. Tomorrow it is worth
   nothing, like a coupon after its end date.

### In this project

| In the story | School | Grocery store | The real thing |
|---|---|---|---|
| The place that checks you | Front office | Back-door clerk | **Keycloak** |
| The one stamp everybody trusts | Principal's stamp | Head office seal | **CA** (certificate authority) |
| Sign on the door | Office door sign | Store sign | Keycloak's **server certificate** |
| Your ID | Student ID card | Driver's badge | **Client certificate** |
| The secret that proves the ID is yours | Your locker combination | The PIN of a bank card | **Private key** |
| The list of who is allowed | Class list | Approved supplier list | The **realm** and its **clients** |
| What you get | Hall pass | Delivery slip | **Token** (access token) |
| It stops working | After 5 minutes | Like milk past its date | Token **expiry** |

When **both** sides show a certificate, it is called **mutual TLS**
(short: **mTLS**). "Mutual" means "both ways". That is steps 1 and 2 above.

---

## 2. The picture

```
        your browser
             |
             |  (1) you press the button            http://localhost:8080
             v
   +--------------------+   (2) "Here is my ID card."      +----------------------+
   |      java-app      | -------------------------------> |       Keycloak       |
   | Spring Boot, Java  |      HTTPS + client certificate  |   the "front office" |
   |                    | <------------------------------- |                      |
   +--------------------+   (3) "OK. Here is your pass."   |  https://localhost   |
                                                           |        :8443         |
   +--------------------+   same two steps                 |                      |
   |       go-app       | <------------------------------> |                      |
   |  small test tool   |                                  +----------------------+
   +--------------------+

   All three run in one podman "pod" named hallpass.
```

Step by step, this is what happens when you press the button:

1. Your browser tells the Java app: "the button was pressed".
2. The Java app opens a locked (HTTPS) line to Keycloak.
   - Keycloak shows **its** certificate. The app checks the stamp on it.
   - The app shows **its own** certificate. Keycloak checks the stamp, then
     looks the name up on its list.
3. The app asks: "A token for `java-app`, please." There is no password in
   that message. The certificate was the proof.
4. Keycloak sends back a token that works for five minutes.
5. The app reads the facts inside the token and shows them to you as a hall pass.

---

## 3. What you need

- **Podman 4 or newer.** On a Mac or on Windows, start the Podman machine
  first: `podman machine init` (one time), then `podman machine start`.
- **bash**, **openssl** and **curl**. Macs and Linux have them. On Windows,
  use WSL or Git Bash.
- About **2 GB of free memory** and an **internet connection** for the first
  build. The build downloads Keycloak, Java, Go and some libraries.

You do **not** need Java, Go, Maven or Node on your computer. They live
inside the build containers. Think of a meal kit from the grocery store:
everything needed is already in the box.

---

## 4. Quick start

```bash
./demo.sh certs     # 1. print the ID cards (certificates)
./demo.sh build     # 2. build the three images (first time: several minutes)
./demo.sh up        # 3. start Keycloak and the web app
./demo.sh test      # 4. run the Go test program
```

Or all four in one go: `./demo.sh all`

Then open **http://localhost:8080** and press the button. You should see a
yellow hall pass with a red "Office checked" stamp, and a clock counting down
from five minutes.

The Go test prints a report. These are the lines to look for (the full
report is longer and is explained in [go-app/README.md](go-app/README.md)):

```
"ok": true,
"message": "Keycloak accepted the client certificate and handed out a token.",
"client_id": "go-app",
"expires_in_seconds": 300,
"token_is_tied_to_our_certificate": true
```

When you are done:

```bash
./demo.sh down      # stop and remove the containers and secrets
```

`demo.sh` prints every `podman` command before it runs it, so you can see
exactly what it does. Each folder's README also shows the commands to type
by hand.

---

## 5. What is in each folder

```
.
├── README.md              you are here
├── demo.sh                helper script (certs, build, up, test, down)
│
├── keycloak/
│   ├── Containerfile      recipe for the Keycloak image
│   ├── make-certs.sh      makes the CA and all certificates
│   ├── realm/school-realm.json   the list of who is allowed in
│   └── certs/             made by make-certs.sh (never share the .key files)
│
├── java-app/
│   ├── Containerfile      recipe for the web app image
│   ├── pom.xml            list of Java libraries (Maven reads this)
│   ├── package.json       list of CSS tools (npm reads this)
│   ├── src/main/java/     the Java code
│   ├── src/main/resources/templates/   the two HTML pages
│   ├── src/main/resources/static/js/   the JavaScript for the pages
│   ├── src/main/frontend/ the Tailwind CSS source
│   ├── src/test/java/     tests
│   └── certs/             made by make-certs.sh
│
└── go-app/
    ├── Containerfile      recipe for the test program image
    ├── main.go            reads settings, prints the result
    ├── keycloak.go        talks to Keycloak
    ├── keycloak_test.go   tests (with a pretend Keycloak)
    └── certs/             made by make-certs.sh
```

---

## 6. Words you will meet

**Certificate.** A small file that says "this is who I am", with a stamp from
someone trusted. Like a student ID card. It is **public**: showing it to
people is the whole point. Files ending in `.crt`.

**Private key.** The secret half that belongs to a certificate. Anyone can
*see* your ID card, but only you know your locker combination. During the
handshake the computer proves it knows the key without ever sending it.
Files ending in `.key`. **Never share these.**

**CA (certificate authority).** Whoever puts the stamp on certificates. In
this demo we make our own CA, the way a school prints its own ID cards. On
the real internet, well-known companies do this job.

**Trust store.** The list of stamps you accept. Our apps accept exactly one:
our own CA. A cashier does the same with coupons: only the store's own
coupons count.

**TLS / HTTPS.** A locked line between two computers. Nobody in the middle can
read or change what is sent. The "S" in HTTPS means it uses TLS.

**Mutual TLS (mTLS).** Normal HTTPS: only the server shows a certificate.
Mutual TLS: the client shows one too.

**Keycloak.** A ready-made login server. Instead of every app checking IDs
itself, they all ask Keycloak. One front office for the whole school.

**Realm.** One separate area inside Keycloak, with its own list of users and
apps. One school in a school district. Ours is named `school`.

**Client.** An app that is registered in a realm. Ours are `java-app` and
`go-app`. Careful: this meaning of "client" is about being on Keycloak's
list. A *client certificate* is the ID card such an app shows.

**Token (access token).** The pass Keycloak hands out. It is a long string of
letters. Inside are facts: who it is for, who made it, when it ends.

**Client credentials.** The name of the way our apps ask for a token: the app
logs in *as itself*, not for a person. Like the chess club getting a pass for
the club, not for one student.

**Container image.** A box with a program and everything it needs. Like a
packed lunchbox: open it anywhere and lunch is the same.

**Containerfile.** The recipe that says how to pack the box. (Docker calls
the same thing a Dockerfile.)

**Pod.** A group of containers that share one network. Inside the pod they
all reach each other at `localhost`. Like kids at one lunch table: they can
pass things across without leaving the table.

**Podman secret.** A sealed envelope that podman hands to a container when it
starts. We use it for private keys, so the keys are never baked into an image.

**Port.** A numbered door on a computer. Keycloak listens at door 8443, the
web app at door 8080. Like checkout lanes: lane 3 and lane 5 are in the same
store but serve different lines.

---

## 7. Safety rules this project follows

These are habits worth copying into real projects.

1. **Private keys never go into an image.** Images get copied around. Each
   folder has a `.containerignore` file that keeps `*.key` out of the build,
   and the key arrives at start time as a podman secret. You would not print
   your locker combination in the yearbook.
2. **Trust one stamp, not every stamp.** Keycloak only accepts client
   certificates signed by our CA. The apps only trust a Keycloak whose
   certificate was signed by our CA.
3. **Check the name, not only the stamp.** A card with the right stamp but
   the wrong name is turned away. Keycloak compares the exact name on the
   certificate with the name in `school-realm.json`.
4. **Passes run out.** A token lasts five minutes. A stolen token is only
   useful for a short time.
5. **Passes are tied to the card.** Keycloak writes the certificate's
   fingerprint into the token. A token alone, without the matching
   certificate, is not accepted by services that check this.
6. **Never print a token.** A token is a key. Both apps show facts *about*
   the token but never the token itself, not even in logs.
7. **Nothing runs as root.** Every container runs as a normal user with few
   rights. If a program is tricked, the damage stays small.
8. **Small images.** The final images hold only what is needed to run. The
   compilers and build tools stay behind in earlier build stages.
9. **Exact versions.** The Containerfiles and lock files name exact versions,
   so the build gives the same result next month.
10. **The web page protects itself.** The button only works from our own page
    (CSRF protection), and the browser is told to load scripts, styles and
    fonts only from our app (Content Security Policy).

---

## 8. What is "demo only"

Some shortcuts are fine for learning but not for a real service:

| Shortcut here | In real life |
|---|---|
| We make our own CA with a script | A proper CA run by your company, with the CA key locked away |
| Keycloak stores data in a small built-in file database | A real database such as PostgreSQL |
| Keycloak's address is `https://localhost:8443` | A real name such as `https://login.example.com` |
| The web app uses plain `http://` on localhost | HTTPS for the web app too |
| Certificates last one year | Shorter, and renewed automatically |
| One admin user with a starter password | Proper admin accounts; remove the starter one |

---

## 9. When something goes wrong

| What you see | What it means | What to do |
|---|---|---|
| `permission denied` when you type `./demo.sh` | The file lost its "may be run" mark while it was unpacked | `chmod +x demo.sh keycloak/make-certs.sh` (or type `bash demo.sh ...`) |
| `no certificates yet` | The certificates were not made | `./demo.sh certs` |
| `image ... not found` | The images were not built | `./demo.sh build` |
| `the pod 'hallpass' already exists` | The demo is already running | `./demo.sh down`, then `./demo.sh up` |
| Build fails at `COPY certs/...` | Same as the first row | `./demo.sh certs`, then build again |
| `address already in use` | Another program uses door 8080 or 8443 | Stop that program, or change the `--publish` numbers in `demo.sh` |
| Web page says "Could not reach Keycloak" | Keycloak is not up (yet) | `./demo.sh status` and `./demo.sh logs keycloak` |
| Web page says "Keycloak did not accept this app's certificate" | The name or stamp on the card does not match the list | Did you make new certs but not rebuild? Run `./demo.sh down`, `./demo.sh build`, `./demo.sh up` |
| Go test says `invalid_client` | Same as the row above, for the Go app | Same fix |
| Go test says `certificate signed by unknown authority` | The app's `ca.crt` is not the CA that signed Keycloak's certificate | Same fix |
| Browser warns about `https://localhost:8443` | Your browser has never heard of our home-made CA | Expected. Choose "continue" for this demo |
| It worked last year, now `certificate has expired` | Certificates have an end date, like milk | `./demo.sh down`, `./demo.sh certs --force`, `./demo.sh build`, `./demo.sh up` |

After making **new** certificates you must always **rebuild** and **restart**.
The public certificates are copied into the images when they are built, and
the old ones would no longer match.

---

## 10. Versions used

| Thing | Version |
|---|---|
| Keycloak | 26.8.2 |
| Java | 25 |
| Spring Boot | 4.2.0 |
| Tailwind CSS | 4.3 |
| Go | 1.27 in the build image (the code needs 1.24 or newer) |
| Node.js (only to build the CSS) | 24 |

To learn more, read the three folder READMEs in this order:
[keycloak](keycloak/README.md), then [go-app](go-app/README.md) (the shortest
code), then [java-app](java-app/README.md).
# podmandemo
