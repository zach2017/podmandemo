# java-app/ : the web app with four buttons

A small web app made with **Java 25** and **Spring Boot**. The pages use
**Tailwind CSS** for looks and a little **JavaScript** for the buttons.

The app holds **four ID cards** (client certificates): admin, teacher,
student and parent.

What you see:

1. A start page with four buttons, one for each ID card.
2. You press one, say **Teacher**.
3. The app logs in to Keycloak **with the teacher's certificate** (no password).
4. A second page opens: the hall pass, filled in. It shows the user Keycloak
   found for that card, the **role** of that user, a countdown, and which
   doors the role opens.

New to the words? Read the word list in the [main README](../README.md#7-words-you-will-meet) first.

---

## Who talks to whom

```
 browser                      java-app                           Keycloak
    |                            |                                   |
    |  GET /                     |                                   |
    |--------------------------->|                                   |
    |  four buttons + CSRF token |                                   |
    |<---------------------------|                                   |
    |                            |                                   |
    |  POST /api/hall-pass/teacher                                   |
    |  (Teacher button pressed)  |   HTTPS + the TEACHER certificate |
    |--------------------------->|---------------------------------->|
    |                            |   "token for teacher-card, please"|
    |                            |<----------------------------------|
    |  204 "it worked"           |   token: role teacher, 5 minutes  |
    |<---------------------------|                                   |
    |                            |                                   |
    |  GET /pass                 |                                   |
    |--------------------------->|                                   |
    |  the filled-in hall pass   |                                   |
    |<---------------------------|                                   |
```

One thing to notice: **your browser never talks to Keycloak**, and it never
sees a certificate or a token. The app does the talking. You are the student
waiting on the bench. The app is the helper who walks to the office with the
card you pointed at.

---

## Run it

Keycloak must be running first. The easy way is `../demo.sh up`, which
starts both. By hand:

```bash
# build
podman build -t localhost/hallpass-java-app:latest .

# one sealed envelope (podman secret) for each private key
for card in admin teacher student parent; do
  podman secret create hallpass-card-$card certs/$card.key
done

# start it in the same pod as Keycloak and hand over the four envelopes
podman run --detach --pod hallpass --name hallpass-java-app \
  --secret hallpass-card-admin,target=admin.key,uid=10001,mode=0400 \
  --secret hallpass-card-teacher,target=teacher.key,uid=10001,mode=0400 \
  --secret hallpass-card-student,target=student.key,uid=10001,mode=0400 \
  --secret hallpass-card-parent,target=parent.key,uid=10001,mode=0400 \
  localhost/hallpass-java-app:latest
```

Open **http://localhost:8080**.

| Word | Meaning |
|---|---|
| `target=teacher.key` | Put the envelope's content at `/run/secrets/teacher.key` inside the container |
| `uid=10001` | The file belongs to user 10001. That is the user the app runs as. |
| `mode=0400` | Only that user may read it |

### On your own computer (for changing the code)

You need Java 25, Maven and Node.js for this.

```bash
npm ci               # get the CSS tools (one time)
npm run build        # make the CSS file and copy the font
mvn spring-boot:run  # start the app
```

If the container version is already using door 8080, pick another door:
`PORT=8081 mvn spring-boot:run`.

While you change the HTML, run `npm run watch` in a second window. It
rebuilds the CSS every time you save.

---

## Files

### The Java code (`src/main/java/com/example/hallpass/`)

| File | Its one job |
|---|---|
| `HallPassApplication.java` | Starts the app |
| `config/KeycloakProperties.java` | Holds the settings (Keycloak's address, the list of cards) and checks them at startup |
| `config/SecurityConfig.java` | Browser safety rules |
| `config/ClockConfig.java` | Gives the app a clock (tests can swap it) |
| `card/IdCard.java` | One ID card: its name, its label, its certificate |
| `card/CardWallet.java` | The wallet: all the ID cards the app holds |
| `card/ClientCertificate.java` | Works out the fingerprint of a certificate |
| `keycloak/TokenClient.java` | A promise: "something that can fetch a token with a card" |
| `keycloak/KeycloakTokenClient.java` | Keeps that promise by calling Keycloak. One HTTPS client per card. |
| `keycloak/TokenResponse.java` | The shape of Keycloak's answer |
| `keycloak/TokenClaimsReader.java` | Opens a token and reads the facts inside |
| `keycloak/TokenClaims.java` | The shape of those facts, including the roles |
| `keycloak/KeycloakException.java` | The error used when Keycloak says no or cannot be reached |
| `pass/HallPassService.java` | Puts it together: pick the card, fetch a token, read it, build a hall pass |
| `pass/HallPass.java` | Everything shown on the pass page |
| `pass/Door.java` | The doors of the school and which roles may open each one |
| `pass/DoorAccess.java` | The answer for one door: opens or stays shut |
| `pass/UnknownCardException.java` | The error used when someone asks for a card the app does not hold |
| `web/PageController.java` | Serves the two HTML pages |
| `web/HallPassApiController.java` | The address the buttons call |
| `web/ApiExceptionHandler.java` | Turns errors into small, tidy answers |

Each file has one job. A grocery store works the same way: the baker bakes,
the cashier takes payment, the stocker fills shelves. When something breaks,
you know where to look.

### Everything else

| File | What it is |
|---|---|
| `src/main/resources/application.yaml` | Settings |
| `src/main/resources/templates/index.html` | The start page |
| `src/main/resources/templates/pass.html` | The hall pass page |
| `src/main/resources/static/js/app.js` | The JavaScript for both pages |
| `src/main/frontend/app.css` | Tailwind input: our colours, font and a few special styles |
| `src/main/frontend/copy-fonts.mjs` | Copies the handwriting font into the app |
| `src/test/java/...` | Tests |
| `pom.xml` | Which Java libraries to use (read by Maven) |
| `package.json`, `package-lock.json` | Which CSS tools to use, and their exact versions (read by npm) |
| `Containerfile`, `.containerignore` | The image recipe, and what to keep out of it |
| `certs/` | Made by `../keycloak/make-certs.sh`: `ca.crt`, and a `.crt` and `.key` for each of the four cards |

---

## Settings

Change these with environment variables, for example
`podman run --env KEYCLOAK_REALM=other ...`.

| Variable | Default | Meaning |
|---|---|---|
| `KEYCLOAK_URL` | `https://localhost:8443` | Where Keycloak is. Must start with `https://`. |
| `KEYCLOAK_REALM` | `school` | Which realm |
| `CERT_DIR` | `certs` | Folder with the public files: `ca.crt`, `admin.crt`, `teacher.crt`, ... |
| `KEY_DIR` | `certs` | Folder with the private keys: `admin.key`, `teacher.key`, ... (in the container: `/run/secrets`) |
| `PORT` | `8080` | The door the web app listens at |

An environment variable is like a sticky note on the lunchbox: "no nuts".
The lunchbox is the same, the note changes how it is handled.

The list of cards itself is in `application.yaml` under `keycloak.cards`.

---

## Follow one button press through the code

Say you press **Teacher**.

### 1. The page (`index.html`)

The server builds one button for every card in the wallet:

```html
<button type="button" th:each="card : ${cards}"
        th:attr="data-card=${card.id},data-label=${card.label}" ...>
```

The `th:` parts are filled in by the server (the tool is called Thymeleaf)
before the page is sent. `th:each` means "repeat this for every card". The
finished Teacher button carries `data-card="teacher"`.

The page also has two hidden notes in its `<head>`:

```html
<meta name="csrf-token" th:content="${_csrf.token}">
<meta name="csrf-header" th:content="${_csrf.headerName}">
```

The token is a random secret word, new for every visitor. More about it
under "Safety" below.

### 2. The script (`app.js`)

When you press a card, the script:

1. reads `data-card` from the button to learn which card it stands for,
2. switches **all four** buttons off, so only one card is shown at a time,
3. sends `POST /api/hall-pass/teacher` with the secret word in a header,
4. waits for the answer:
   - **worked:** open `/pass`,
   - **did not work:** show a short message and switch the buttons back on.

It uses `fetch`, which is built into every browser. No libraries.

The script puts messages on the page with `textContent`, never `innerHTML`.
`textContent` treats everything as plain text, so a strange message can never
turn into working code on the page.

### 3. The address the buttons call (`HallPassApiController.java`)

```java
@PostMapping("/{cardId}")
ResponseEntity<Void> create(@PathVariable("cardId") String cardId, HttpServletRequest request) {
    HallPass pass = hallPassService.requestPass(cardId);   // go to the office with that card
    HttpSession session = request.getSession(true);
    request.changeSessionId();                              // fresh session number
    session.setAttribute(PageController.PASS_SESSION_KEY, pass);
    return ResponseEntity.noContent().build();              // 204 = "done, nothing to add"
}
```

`{cardId}` is the last part of the address, here `teacher`.

The **session** is the app's memory of one visitor. The pass is kept there,
on the server. The browser only gets a cookie with a random number, like a
coat-check ticket: the ticket is not the coat.

### 4. Picking the card (`HallPassService.java`, `CardWallet.java`)

```java
IdCard card = wallet.find(cardId).orElseThrow(UnknownCardException::new);
```

The service looks in the wallet. If someone asks for a card that is not
there (say `/api/hall-pass/janitor`), the answer is error 404, "no such ID
card". The app never builds file names from what the browser sends. It only
picks from the cards it already knows.

### 5. Calling Keycloak (`KeycloakTokenClient.java`)

This is the whole message to Keycloak:

```java
form.add("grant_type", "client_credentials");   // "I am logging in as myself"
form.add("client_id", card.clientId());         // "the name on my card is teacher-card"
```

**There is no password and no secret in it.** So how does Keycloak know it
is really the teacher's card? Because of how the HTTPS client was built.

### 6. One HTTPS client per card (`KeycloakTokenClient.java` and `application.yaml`)

`application.yaml` describes four boxes of certificate files. Spring calls
such a box an **SSL bundle**. Here is the teacher's:

```yaml
spring:
  ssl:
    bundle:
      pem:
        teacher:                      # the name of the box
          keystore:
            certificate: file:${CERT_DIR:certs}/teacher.crt   # the ID card
            private-key: file:${KEY_DIR:certs}/teacher.key    # its secret
          truststore:
            certificate: file:${CERT_DIR:certs}/ca.crt        # the stamp we trust
```

`${CERT_DIR:certs}` means: use the environment variable `CERT_DIR` if there
is one, otherwise use `certs`.

A little further down, the same file lists the cards and says which box
belongs to which card:

```yaml
keycloak:
  cards:
    - id: teacher
      label: Teacher
      description: "A teacher's card"
      client-id: teacher-card
      ssl-bundle: teacher
```

When the app starts, `KeycloakTokenClient` builds **one HTTPS client for
each card**, each from its own box:

```java
HttpClientSettings settings = HttpClientSettings.ofSslBundle(bundle)
        .withConnectTimeout(properties.connectTimeout())   // 3 seconds to pick up
        .withReadTimeout(properties.readTimeout())         // 5 seconds to answer
        .withRedirects(HttpRedirects.DONT_FOLLOW);         // never get sent elsewhere
```

Why four clients and not one? So the cards can never get mixed up. The
teacher's client only knows the teacher's certificate. It could not show
the student's card if it tried. Think of four separate wallets instead of
one wallet with four cards loose in it.

Every call made with the teacher's client:

- checks Keycloak's certificate against our CA (**keystore** and
  **truststore** are just the Java words for "my own card" and "stamps I
  trust"), and
- shows the teacher's client certificate when Keycloak asks.

The timeouts matter. Without them, a button press could wait for ever if
Keycloak hangs. Like deciding "I will wait in this line for five minutes,
then I leave".

### 7. Reading the token (`TokenClaimsReader.java`, `TokenClaims.java`)

A token has three parts with dots between: `header.payload.signature`. The
middle part holds the facts, written as JSON and packed in a letter code
called Base64. The reader unpacks the middle part. Among the facts:

```json
"preferred_username": "service-account-teacher-card",
"realm_access": { "roles": ["teacher"] }
```

That is the user Keycloak keeps for the teacher's card, and that user's role.

The reader does not check the signature, and here that is fine: the token
came straight from Keycloak over a line where Keycloak already proved who it
is. A program that *receives* tokens from others must always check the
signature.

### 8. Roles and doors (`Door.java`)

```java
CLASSROOM("Classroom", "student", "teacher", "admin"),
STAFF_ROOM("Staff room", "teacher", "admin"),
MEETING_ROOM("Parent meeting room", "parent", "teacher", "admin"),
RECORDS_ROOM("Records room", "admin");
```

Each door lists the roles that may open it. The service takes the roles
**from the token** and tries every door.

This is the important idea: the app does not think "the Teacher button was
pressed, so this is a teacher". It thinks "Keycloak wrote `teacher` into the
pass, so this is a teacher". The button only chose which card to show.
Keycloak decided what that card's user is.

The fancy name for "a role decides what you may do" is **role-based access
control**. The grocery store does it too: the stock room door does not care
about your name, only whether your badge says "staff".

### 9. The fingerprint check (`HallPassService.java`)

Keycloak writes the fingerprint of the certificate it saw into the token.
The app works out the fingerprint of the card it showed
(`ClientCertificate.java`). If they are equal, the pass page says "Tied to
this ID card: Yes".

### 10. The pass page (`PageController.java`, `pass.html`)

`/pass` only shows a pass if there is one in the session. No pass? You are
sent back to the start page.

The page is filled in on the server with `th:text`. `th:text` escapes
everything it prints, so a value can never turn into HTML or script.

Then `app.js` does two small things: it rewrites the end time in your own
time zone, and it counts down. At zero the pass fades and the stamp changes
to "Expired".

---

## Tailwind CSS

With Tailwind you style a page by putting small, ready-made class names on
the HTML:

```html
<h1 class="font-hand text-5xl leading-none">Need a hall pass?</h1>
```

| Class | Meaning |
|---|---|
| `font-hand` | Use our handwriting font |
| `text-5xl` | Very large text |
| `leading-none` | Tight line spacing |

It is like LEGO: small standard bricks, snapped together.

**Our own colours.** `app.css` defines a few names in a `@theme` block:

```css
--color-board: #1e4638;   /* chalkboard green */
--color-slip:  #f4bd3a;   /* goldenrod paper  */
```

Each name creates classes: `bg-board`, `text-slip`, and so on.

**The four card buttons.** They sit in a grid with two columns
(`grid grid-cols-2 gap-4`). Each card has a coloured stripe. The stripe
colour is chosen in `app.css` by the button's `data-card` value:

```css
.id-card[data-card="teacher"] { --card-color: var(--color-ink); }
```

The colour is only decoration. The word on the card says which one it is,
so the page also works for people who cannot tell the colours apart.

**The build step.** `npm run build` runs the Tailwind tool. It reads the HTML
and JavaScript, collects the class names that are really used, and writes one
small file: `static/css/app.css`. Classes nobody uses are left out. That is
why the file stays small.

**Why not load Tailwind from a website (a "CDN")?** Two reasons. The page
would then depend on another company's server. And our safety rules tell the
browser to load styles, scripts and fonts **only from this app**. The
handwriting font is copied into the app for the same reason
(`copy-fonts.mjs`).

**Small touches.** The page is built for phones first. A person who uses the
keyboard can reach every card with the Tab key and gets a clear yellow
outline on it. And for people who have asked their device for less motion,
the stamp appears without the "thump".

---

## Safety

### CSRF: only our own page may press the buttons

Imagine someone forges a note: "Please let Sam out of class. Signed, Sam's
mum." The office needs a way to spot fakes.

On the web, a different website could try to make your browser send
`POST /api/hall-pass/admin` to our app. That trick is called **CSRF**. The
defence: our server puts a random secret word into our own page. The button
sends the word back. Another website cannot read our page, so it does not
know the word, and its request is refused (error 403).

Spring Security does this for every POST. We did not have to write it.

### Content Security Policy: what the browser may load

`SecurityConfig.java` sends a rule list with every page:

```
default-src 'self'; script-src 'self'; style-src 'self'; font-src 'self'; ...
```

`'self'` means "only from this app". If someone ever managed to sneak a
`<script src="https://bad.example/...">` into the page, the browser would
refuse to run it. Like a school that only lets in visitors who are on the
list at the front desk.

### The session cookie

Set in `application.yaml`:

| Setting | Meaning |
|---|---|
| `http-only: true` | Scripts on the page cannot read the cookie |
| `same-site: lax` | Other websites cannot send the cookie along with a POST |
| `tracking-modes: cookie` | The session number is never put in the web address |
| `timeout: 15m` | After 15 quiet minutes the session is forgotten |

### The token stays in the back room

The token is used once, to read the facts, and then dropped. It is not
stored in the session, not sent to the browser, and not written to the log.
`TokenResponse.toString()` even hides it on purpose, in case someone logs
the object by accident.

### Errors: friendly outside, detailed inside

If Keycloak says no, the visitor sees one short sentence
("Keycloak did not accept the Teacher card."). The technical details go
to the server log, where only the people running the app can read them. A
cashier says "this coupon is not valid", not the whole rule book.

### One honest warning

This app lets **anyone who opens the page** use any of the four cards,
including the admin's. That is on purpose: it is a teaching toy, and the
point is to watch four different cards at work. A real app would never hand
the principal's card to whoever clicks a button. See "What is demo only" in
the [main README](../README.md#9-what-is-demo-only).

---

## Tests

```bash
mvn test
```

The tests need no Keycloak and no certificate files. They check the parts
that do the thinking:

| Test | What it proves |
|---|---|
| `TokenClaimsReaderTest` | Facts and roles are read from a token correctly. Unknown facts are skipped. No roles gives an empty list. Text that is not a token is refused. |
| `DoorTest` | Admin opens every door, a teacher three, a student only the classroom, a parent only the meeting room, and no role opens nothing. |
| `HallPassServiceTest` | The service shows the card that belongs to the button. The doors follow the role **in the token**, even if a different button was pressed. A token without roles opens no door. A card that is not in the wallet is refused. "Tied to this ID card" is only true when the fingerprints are equal. The token never shows up when a `TokenResponse` is printed. |

`HallPassServiceTest` uses a **pretend Keycloak**: one line of code that
hands back whatever token the test wants. That is possible because the
service only asks for "something that can fetch a token" (`TokenClient`),
not for the real thing. Like practising a fire drill without a fire.

The container build runs these tests. If one fails, no image is built.

---

## What the Containerfile does

Four stages. Picture a kitchen with four work tables. Only the plate from
the last table leaves the kitchen.

| Stage | Tools on the table | What it makes |
|---|---|---|
| 1 `css` | Node.js, Tailwind | The CSS file and the font |
| 2 `build` | Java 25 (full kit), Maven | Compiles the code, runs the tests, makes one `.jar` file |
| 3 `extract` | Java | Splits the jar into layers: libraries, and our own code |
| 4 final | Java (run-only) | The image we run |

**Why split into layers?** The libraries are big and change rarely. Our own
code is small and changes often. Kept apart, a rebuild only replaces the
small part. Like restocking only the milk shelf instead of the whole store.

**Why is the final image smaller?** It has Java to *run* programs, but no
compiler, no Maven, no Node. Fewer tools means fewer things that can be
misused.

**The cards are in the image, the keys are not.** The four `.crt` files and
`ca.crt` are copied in. They are public. The four `.key` files arrive as
podman secrets in `/run/secrets/` when the container starts.

---

## Things to try

1. **Press each card** and compare the passes: the user, the role, the doors.
2. **Stop Keycloak** (`podman stop hallpass-keycloak`) and press a card.
   You get "Could not reach Keycloak". Start it again with
   `podman start hallpass-keycloak`.
3. **Wait five minutes** on the pass page and watch the pass expire.
4. **Open the browser's developer tools** (F12), choose the Network tab and
   press a card. Find the request and look at its headers. You will see the
   CSRF header. You will not find any token or certificate.
5. **Change a door.** In `Door.java`, let `student` into the staff room and
   rebuild. The build stops: `DoorTest` still says a student opens only the
   classroom. That is the test doing its job. It caught a change to who may
   go where. Change the test too, rebuild, restart, press Student, and see
   the door open. Keycloak did not change. The app's own rule did.
6. **Read the log** while you press a card: `podman logs --follow hallpass-java-app`.

---

## Problems and fixes

| What you see | Why | Fix |
|---|---|---|
| The app stops at startup and the log names a file such as `teacher.crt` or `/run/secrets/teacher.key` | A certificate file or a key is missing | Run `../keycloak/make-certs.sh --force` and rebuild. In a container, check that all four `--secret` lines are there. |
| Startup error `keycloak.base-url must start with https://` | `KEYCLOAK_URL` is wrong | Use an `https://` address |
| Startup error about `keycloak.cards` | A card entry in `application.yaml` is missing a line, or two cards have the same `id` | Compare with the four entries that came with the project |
| Page: "Could not reach Keycloak. Is it running?" | Keycloak is down, still starting, or its certificate is not signed by our CA | `../demo.sh status`, `../demo.sh logs keycloak` |
| Page: "Keycloak did not accept the Teacher card." | The name or stamp on that card does not match Keycloak's list | New certs need new images: `../demo.sh down`, `build`, `up` |
| The pass says "Role: none" | Keycloak sent no role for that card | Check `users` and `scopeMappings` in `../keycloak/realm/school-realm.json` |
| Page: "This page has been open too long." | The session ended, so the secret word is no longer known | Reload the page |
| The page has no colours or layout (running with `mvn`) | The CSS file was not built | `npm ci && npm run build` |
| Build stops at `COPY certs/...` | Certificates are missing or from an older version | `../keycloak/make-certs.sh --force` |
