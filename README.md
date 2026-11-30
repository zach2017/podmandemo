# Hall Pass: logging in with a certificate instead of a password

This project shows how a program can prove who it is **without a password**.
It shows an ID card instead. The grown-up name for that card is a
**client certificate**.

There are **four ID cards**: admin, teacher, student and parent. Each card
belongs to its own user in the login server, and each user has its own
**role**. The role decides which doors open.

There are three parts, one folder each:

| Folder | What it is | Job |
|---|---|---|
| [`keycloak/`](keycloak/README.md) | Keycloak, a login server | Checks ID cards, looks up the user and role, hands out passes |
| [`java-app/`](java-app/README.md) | A web app (Java 25, Spring Boot, Tailwind CSS, JavaScript) | Has four buttons, one per ID card. Press one and the app gets a pass with that card and shows it |
| [`go-app/`](go-app/README.md) | A small test program (Go) | Tries every card and prints what Keycloak answered |

Each part is built into a container image with `podman build`.

---

## 1. The story

### At school

Four people need to get around the school: the principal, a teacher, a
student and a parent. Each has an **ID card**.

1. You walk to the **front office**. First **you check the sign on the
   door**. Is this the real office, and not a prank? The sign has the
   principal's stamp on it, so you believe it.
2. Then **the office checks you**. You hold up your ID card. The secretary
   checks two things: the card has the principal's stamp, and the name on
   the card is on the list.
3. The secretary looks you up in the big book. Next to your name is your
   **role**: admin, teacher, student or parent.
4. The secretary gives you a **hall pass** with your role written on it. It
   has a time on it. After five minutes it is no good any more.

Nobody asked for a password. The ID card was enough. And the pass does not
open every door: a student's pass opens the classroom, but not the staff room.

### At the grocery store

Everybody who works in the store wears a **badge**: the manager, a cashier,
a shelf stocker. Customers get a loyalty card.

1. **You check the sign** on the staff door. Right store? Good.
2. **The door scanner checks your badge.** The badge was printed by head
   office, and your name is on the staff list.
3. The list says what you are. That is your **role**.
4. The manager's badge opens the cash office. The stocker's badge opens the
   stock room. A customer's card opens neither.

### In this project

| In the story | School | Grocery store | The real thing |
|---|---|---|---|
| The place that checks you | Front office | Door scanner | **Keycloak** |
| The one stamp everybody trusts | Principal's stamp | Head office seal | **CA** (certificate authority) |
| Sign on the door | Office door sign | Store sign | Keycloak's **server certificate** |
| Your ID | ID card | Staff badge | **Client certificate** |
| The secret that proves the ID is yours | Your locker combination | The PIN of a bank card | **Private key** |
| Your line in the big book | Your entry in the school records | Your line on the staff list | A **user** in Keycloak |
| What you are | Principal, teacher, student, parent | Manager, cashier, stocker, customer | A **role** |
| What you get | Hall pass | A door that opens | **Token** (access token) |
| It stops working | After 5 minutes | Like milk past its date | Token **expiry** |

When **both** sides show a certificate, it is called **mutual TLS**
(short: **mTLS**). "Mutual" means "both ways". That is steps 1 and 2 above.

---

## 2. Who is who

This table is the heart of the demo. Read one line from left to right:
the **card** leads to the **user**, the user has a **role**, and the role
opens **doors**.

| ID card (name on the certificate) | Keycloak knows the card as | User in Keycloak | Role | Doors the web app opens |
|---|---|---|---|---|
| `CN=admin-card` | `admin-card` | `service-account-admin-card` | `admin` | Classroom, staff room, parent meeting room, records room |
| `CN=teacher-card` | `teacher-card` | `service-account-teacher-card` | `teacher` | Classroom, staff room, parent meeting room |
| `CN=student-card` | `student-card` | `service-account-student-card` | `student` | Classroom |
| `CN=parent-card` | `parent-card` | `service-account-parent-card` | `parent` | Parent meeting room |
| `CN=go-app` | `go-app` | `service-account-go-app` | none | none. This is the test program's own card. |

Two things to know about the users:

- The long names start with `service-account-`. That is how Keycloak names
  the user it keeps for a program that logs in with its own certificate.
- **Keycloak** decides who has which role. **The web app** decides which
  doors a role opens. Head office prints "manager" on the badge. Each store
  decides which doors a manager's badge opens.

---

## 3. The picture

```
        your browser
             |
             |  (1) you press one of four buttons     http://localhost:8080
             v
   +--------------------+   (2) "Here is the teacher card."  +----------------------+
   |      java-app      | ---------------------------------> |       Keycloak       |
   | holds four ID cards|      HTTPS + client certificate    |   the "front office" |
   |                    | <--------------------------------- |                      |
   +--------------------+   (3) "OK. Here is a pass.         |  card  -> user       |
                                 Role: teacher."             |  user  -> role       |
                                                             |                      |
   +--------------------+   same steps, any card             |  https://localhost   |
   |       go-app       | <--------------------------------> |        :8443         |
   |  small test tool   |                                    +----------------------+
   +--------------------+

   All three run in one podman "pod" named hallpass.
```

Step by step, this is what happens when you press the **Teacher** button:

1. Your browser tells the Java app: "the Teacher button was pressed".
2. The Java app opens a locked (HTTPS) line to Keycloak.
   - Keycloak shows **its** certificate. The app checks the stamp on it.
   - The app shows the **teacher card**. Keycloak checks the stamp, then
     looks the name up on its list.
3. The app asks: "A token for `teacher-card`, please." There is no password
   in that message. The certificate was the proof.
4. Keycloak finds the user that belongs to the card, sees the role
   `teacher`, and sends back a token with that role written in it. The
   token works for five minutes.
5. The app reads the token and shows it to you as a hall pass, with the
   list of doors a teacher may open.

---

## 4. What you need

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

## 5. Quick start

```bash
./demo.sh certs     # 1. print the ID cards (certificates)
./demo.sh build     # 2. build the three images (first time: several minutes)
./demo.sh up        # 3. start Keycloak and the web app
./demo.sh test      # 4. try every card with the Go test program
```

Or all four in one go: `./demo.sh all`

Did you run an older version of this demo? Then start with
`./demo.sh down` and `./demo.sh certs --force`. The old certificates do not
fit any more.

Then open **http://localhost:8080** and press one of the four cards. You
should see a yellow hall pass with the role on it, a red "Office checked"
stamp, a clock counting down from five minutes, and a list of doors.

`./demo.sh test` prints one line per card, like this:

```
  go-app   ok  client=go-app  roles=(none)  tied-to-card=yes  expires-in=300s
  admin    ok  client=admin-card  roles=admin  tied-to-card=yes  expires-in=300s
  teacher  ok  client=teacher-card  roles=teacher  tied-to-card=yes  expires-in=300s
  student  ok  client=student-card  roles=student  tied-to-card=yes  expires-in=300s
  parent   ok  client=parent-card  roles=parent  tied-to-card=yes  expires-in=300s
  cheat    refused  (the student card asked for an admin pass, and Keycloak said no)
```

The last line is a test that is *supposed* to fail: the student's card asks
for the admin's pass, and Keycloak must say no.

For everything about one card: `./demo.sh test teacher`

When you are done:

```bash
./demo.sh down      # stop and remove the containers and secrets
```

`demo.sh` prints the `podman` commands it runs, so you can see exactly what
it does. Each folder's README also shows the commands to type by hand.

---

## 6. What is in each folder

```
.
├── README.md              you are here
├── demo.sh                helper script (certs, build, up, test, down)
│
├── keycloak/
│   ├── Containerfile      recipe for the Keycloak image
│   ├── make-certs.sh      makes the CA and all certificates
│   ├── realm/school-realm.json   roles, cards and users: who is allowed in, and as what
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
│   └── certs/             made by make-certs.sh: the four ID cards and their keys
│
└── go-app/
    ├── Containerfile      recipe for the test program image
    ├── main.go            reads settings, prints the result
    ├── keycloak.go        talks to Keycloak
    ├── keycloak_test.go   tests (with a pretend Keycloak)
    └── certs/             made by make-certs.sh
```

---

## 7. Words you will meet

**Certificate.** A small file that says "this is who I am", with a stamp from
someone trusted. Like an ID card. It is **public**: showing it to people is
the whole point. Files ending in `.crt`.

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

**Client.** An entry on Keycloak's list for something that may log in. We
have one for each ID card, for example `teacher-card`. Careful: this meaning
of "client" is about being on the list. A *client certificate* is the ID
card itself.

**User.** An account in Keycloak. Roles are given to users.

**Service account.** The kind of user Keycloak keeps for a program that logs
in by itself, with no person typing anything. Every one of our cards has
one. Keycloak names it `service-account-` plus the client's name.

**Role.** A word that says what kind of user you are: `admin`, `teacher`,
`student`, `parent`. On its own a role does nothing. It matters because
apps read it and decide what you may do. A badge that says "cashier" only
matters because the stock room door checks for it.

**Token (access token).** The pass Keycloak hands out. It is a long string of
letters. Inside are facts: who it is for, which roles, who made it, when it
ends.

**Client credentials.** The name of the way our cards ask for a token: the
card holder logs in *as itself*. Like the chess club getting a pass for the
club, not for one student.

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

## 8. Safety rules this project follows

These are habits worth copying into real projects.

1. **Private keys never go into an image.** Images get copied around. Each
   folder has a `.containerignore` file that keeps `*.key` out of the build,
   and the keys arrive at start time as podman secrets. You would not print
   your locker combination in the yearbook.
2. **Trust one stamp, not every stamp.** Keycloak only accepts client
   certificates signed by our CA. The apps only trust a Keycloak whose
   certificate was signed by our CA.
3. **Check the name, not only the stamp.** A card with the right stamp but
   the wrong name is turned away. Keycloak compares the exact name on the
   certificate with the name in `school-realm.json`. That is why the
   student's card cannot get the admin's pass.
4. **Each card carries only its own role.** The realm file says the teacher
   card may carry the role `teacher` and nothing else. Even if someone gave
   that user more roles by mistake, they would not show up in its tokens.
   Give out only what is needed.
5. **Roles come from the pass, not from the button.** The web app decides
   about doors by reading the role Keycloak wrote into the token. It does
   not trust "the teacher button was pressed".
6. **Passes run out.** A token lasts five minutes. A stolen token is only
   useful for a short time.
7. **Passes are tied to the card.** Keycloak writes the certificate's
   fingerprint into the token. A token alone, without the matching
   certificate, is not accepted by services that check this.
8. **Never print a token.** A token is a key. Both apps show facts *about*
   the token but never the token itself, not even in logs.
9. **Nothing runs as root.** Every container runs as a normal user with few
   rights. If a program is tricked, the damage stays small.
10. **Small images.** The final images hold only what is needed to run. The
    compilers and build tools stay behind in earlier build stages.
11. **Exact versions.** The Containerfiles and lock files name exact versions,
    so the build gives the same result next month.
12. **The web page protects itself.** The buttons only work from our own page
    (CSRF protection), and the browser is told to load scripts, styles and
    fonts only from our app (Content Security Policy).

---

## 9. What is "demo only"

Some shortcuts are fine for learning but not for a real service:

| Shortcut here | In real life |
|---|---|
| One web app holds four people's ID cards, so you can try them all | Each person or program holds only its own card and key |
| The users are service accounts: users for programs that log in by themselves | People usually log in through a browser. Keycloak can also let a *person* log in with a personal certificate (the feature is called "X.509 client certificate user authentication"). That is a different setup, and this demo does not include it. |
| We make our own CA with a script | A proper CA run by your company, with the CA key locked away |
| Keycloak stores data in a small built-in file database | A real database such as PostgreSQL |
| Keycloak's address is `https://localhost:8443` | A real name such as `https://login.example.com` |
| The web app uses plain `http://` on localhost | HTTPS for the web app too |
| Certificates last one year | Shorter, and renewed automatically |
| One Keycloak manager account (`kcadmin`) with a starter password | Proper accounts for the people who run Keycloak; remove the starter one |

About that last line: `kcadmin` is the person who looks after **Keycloak
itself**. It has nothing to do with the school's `admin` role. The janitor
who holds the keys to the building is not the principal.

---

## 10. Adding a fifth card

Say you want a `nurse` card. A card is mentioned in several places, because
each part needs to know about it:

1. **`keycloak/make-certs.sh`** and **`demo.sh`**: add `nurse` to the `CARDS=(...)` line.
2. **`keycloak/realm/school-realm.json`**: copy what exists for `teacher` in
   all four places: the role, the client `nurse-card`, the user
   `service-account-nurse-card`, and the scope mapping.
3. **`java-app/src/main/resources/application.yaml`**: add an SSL bundle
   named `nurse` and an entry under `keycloak.cards`.
4. **`java-app/Containerfile`** and **`go-app/Containerfile`**: add
   `certs/nurse.crt` to the `COPY` line.
5. **`java-app/.../pass/Door.java`**: decide which doors a nurse may open.
6. Then: `./demo.sh down`, `./demo.sh certs --force`, `./demo.sh build`,
   `./demo.sh up`.

---

## 11. When something goes wrong

| What you see | What it means | What to do |
|---|---|---|
| `permission denied` when you type `./demo.sh` | The file lost its "may be run" mark while it was unpacked | `chmod +x demo.sh keycloak/make-certs.sh` (or type `bash demo.sh ...`) |
| `no certificates yet` | The certificates were not made | `./demo.sh certs` |
| `the certificates are from an older version` | You have certificates from before the four cards existed | `./demo.sh certs --force`, then build again |
| `image ... not found` | The images were not built | `./demo.sh build` |
| `the pod 'hallpass' already exists` | The demo is already running | `./demo.sh down`, then `./demo.sh up` |
| Build fails at `COPY certs/...` | Certificates are missing or old | `./demo.sh certs --force`, then build again |
| `address already in use` | Another program uses door 8080 or 8443 | Stop that program, or change the `--publish` numbers in `demo.sh` |
| Web page says "Could not reach Keycloak" | Keycloak is not up (yet) | `./demo.sh status` and `./demo.sh logs keycloak` |
| Web page says "Keycloak did not accept the Teacher card" | The name or stamp on the card does not match the list | Did you make new certs but not rebuild? Run `./demo.sh down`, `./demo.sh build`, `./demo.sh up` |
| The pass says "Role: none" and no door opens | Keycloak sent no role for that card | Check the `users` and `scopeMappings` parts of `school-realm.json`, then rebuild and restart |
| Go test says `invalid_client` | The card's name or stamp does not match the list | Same fix as two rows up |
| Go test says `certificate signed by unknown authority` | The app's `ca.crt` is not the CA that signed Keycloak's certificate | Same fix |
| Browser warns about `https://localhost:8443` | Your browser has never heard of our home-made CA | Expected. Choose "continue" for this demo |
| It worked last year, now `certificate has expired` | Certificates have an end date, like milk | `./demo.sh down`, `./demo.sh certs --force`, `./demo.sh build`, `./demo.sh up` |

After making **new** certificates you must always **rebuild** and **restart**.
The public certificates are copied into the images when they are built, and
the old ones would no longer match.

---

## 12. Versions used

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
