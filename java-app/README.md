# java-app/ : the web app with the button

A small web app made with **Java 25** and **Spring Boot**. The pages use
**Tailwind CSS** for looks and a little **JavaScript** for the button.

What you see:

1. A start page with a blank hall pass and one button.
2. You press the button.
3. The app logs in to Keycloak **with its client certificate** (no password).
4. A second page opens: the hall pass, filled in, with a countdown.

New to the words? Read the word list in the [main README](../README.md#6-words-you-will-meet) first.

---

## Who talks to whom

```
 browser                      java-app                         Keycloak
    |                            |                                 |
    |  GET /                     |                                 |
    |--------------------------->|                                 |
    |  start page + CSRF token   |                                 |
    |<---------------------------|                                 |
    |                            |                                 |
    |  POST /api/hall-pass       |                                 |
    |  (button pressed)          |   HTTPS + client certificate    |
    |--------------------------->|-------------------------------->|
    |                            |   "token for java-app, please"  |
    |                            |<--------------------------------|
    |  204 "it worked"           |   token (good for 5 minutes)    |
    |<---------------------------|                                 |
    |                            |                                 |
    |  GET /pass                 |                                 |
    |--------------------------->|                                 |
    |  the filled-in hall pass   |                                 |
    |<---------------------------|                                 |
```

One thing to notice: **your browser never talks to Keycloak**, and it never
sees the certificate or the token. The app does the talking. You are the
student waiting on the bench. The app is the teacher who walks to the office.

---

## Run it

Keycloak must be running first. The easy way is `../demo.sh up`, which
starts both. By hand:

```bash
# build
podman build -t localhost/hallpass-java-app:latest .

# hand over the private key as a sealed envelope (a podman secret)
podman secret create hallpass-java-key certs/client.key

# start it in the same pod as Keycloak
podman run --detach --pod hallpass --name hallpass-java-app \
  --secret hallpass-java-key,target=client.key,uid=10001,mode=0400 \
  localhost/hallpass-java-app:latest
```

Open **http://localhost:8080**.

`uid=10001` is the user the app runs as inside the container.
`mode=0400` means only that user may read the key.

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
| `config/KeycloakProperties.java` | Holds the Keycloak settings and checks them at startup |
| `config/KeycloakClientConfig.java` | Builds the HTTPS client that shows our certificate |
| `config/SecurityConfig.java` | Browser safety rules |
| `keycloak/TokenClient.java` | A promise: "something that can fetch a token" |
| `keycloak/KeycloakTokenClient.java` | Keeps that promise by calling Keycloak |
| `keycloak/TokenResponse.java` | The shape of Keycloak's answer |
| `keycloak/TokenClaimsReader.java` | Opens a token and reads the facts inside |
| `keycloak/TokenClaims.java` | The shape of those facts |
| `keycloak/ClientCertificate.java` | Works out the fingerprint of our own certificate |
| `keycloak/KeycloakException.java` | The error used when Keycloak says no or cannot be reached |
| `pass/HallPassService.java` | Puts it together: fetch token, read it, build a hall pass |
| `pass/HallPass.java` | Everything shown on the pass page |
| `web/PageController.java` | Serves the two HTML pages |
| `web/HallPassApiController.java` | The address the button calls |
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

---

## Settings

Change these with environment variables, for example
`podman run --env KEYCLOAK_REALM=other ...`.

| Variable | Default | Meaning |
|---|---|---|
| `KEYCLOAK_URL` | `https://localhost:8443` | Where Keycloak is. Must start with `https://`. |
| `KEYCLOAK_REALM` | `school` | Which realm |
| `KEYCLOAK_CLIENT_ID` | `java-app` | The name this app is known by |
| `CLIENT_CERT_FILE` | `certs/client.crt` | Our ID card |
| `CLIENT_KEY_FILE` | `certs/client.key` | The card's secret |
| `CA_CERT_FILE` | `certs/ca.crt` | The stamp we trust |
| `PORT` | `8080` | The door the web app listens at |

An environment variable is like a sticky note on the lunchbox: "no nuts".
The lunchbox is the same, the note changes how it is handled.

---

## Follow one button press through the code

### 1. The page (`index.html`)

The page has a button and two hidden notes in its `<head>`:

```html
<meta name="csrf-token" th:content="${_csrf.token}">
<meta name="csrf-header" th:content="${_csrf.headerName}">
```

The `th:` parts are filled in by the server (the tool is called Thymeleaf)
before the page is sent. The token is a random secret word, new for every
visitor. More about it under "Safety" below.

### 2. The script (`app.js`)

When you press the button, the script:

1. switches the button off, so a double press only asks once,
2. sends `POST /api/hall-pass` with the secret word in a header,
3. waits for the answer:
   - **worked:** open `/pass`,
   - **did not work:** show a short message and switch the button back on.

It uses `fetch`, which is built into every browser. No libraries.

The script puts messages on the page with `textContent`, never `innerHTML`.
`textContent` treats everything as plain text, so a strange message can never
turn into working code on the page.

### 3. The address the button calls (`HallPassApiController.java`)

```java
@PostMapping
ResponseEntity<Void> create(HttpServletRequest request) {
    HallPass pass = hallPassService.requestPass();   // go to the office
    HttpSession session = request.getSession(true);
    request.changeSessionId();                        // fresh session number
    session.setAttribute(PageController.PASS_SESSION_KEY, pass);
    return ResponseEntity.noContent().build();        // 204 = "done, nothing to add"
}
```

The **session** is the app's memory of one visitor. The pass is kept there,
on the server. The browser only gets a cookie with a random number, like a
coat-check ticket: the ticket is not the coat.

### 4. Calling Keycloak (`KeycloakTokenClient.java`)

This is the whole message to Keycloak:

```java
form.add("grant_type", "client_credentials");   // "I am logging in as myself"
form.add("client_id", properties.clientId());   // "my name is java-app"
```

**There is no password and no secret in it.** So how does Keycloak know it
is really us? Because of how the HTTPS client was built.

### 5. The HTTPS client (`KeycloakClientConfig.java` and `application.yaml`)

`application.yaml` describes a box of certificate files. Spring calls the box
an **SSL bundle**:

```yaml
spring:
  ssl:
    bundle:
      pem:
        keycloak:                     # the name of the box
          keystore:
            certificate: file:${CLIENT_CERT_FILE:certs/client.crt}   # our ID card
            private-key: file:${CLIENT_KEY_FILE:certs/client.key}    # its secret
          truststore:
            certificate: file:${CA_CERT_FILE:certs/ca.crt}           # the stamp we trust
```

`${CLIENT_CERT_FILE:certs/client.crt}` means: use the environment variable
`CLIENT_CERT_FILE` if there is one, otherwise use `certs/client.crt`.

`KeycloakClientConfig.java` gives that box to the HTTPS client:

```java
HttpClientSettings settings = HttpClientSettings.ofSslBundle(bundle)
        .withConnectTimeout(properties.connectTimeout())   // 3 seconds to pick up
        .withReadTimeout(properties.readTimeout())         // 5 seconds to answer
        .withRedirects(HttpRedirects.DONT_FOLLOW);         // never get sent elsewhere
```

From then on, every call made with this client:

- checks Keycloak's certificate against our CA (**keystore** and
  **truststore** are just the Java words for "my own card" and "stamps I
  trust"), and
- shows our client certificate when Keycloak asks.

The timeouts matter. Without them, a button press could wait for ever if
Keycloak hangs. Like deciding "I will wait in this line for five minutes,
then I leave".

### 6. Reading the token (`TokenClaimsReader.java`)

A token has three parts with dots between: `header.payload.signature`. The
middle part holds the facts, written as JSON and packed in a letter code
called Base64. The reader unpacks the middle part.

It does not check the signature, and here that is fine: the token came
straight from Keycloak over a line where Keycloak already proved who it is.
A program that *receives* tokens from others must always check the signature.

### 7. The fingerprint check (`HallPassService.java`)

Keycloak writes the fingerprint of the certificate it saw into the token.
The app works out the fingerprint of its own certificate
(`ClientCertificate.java`). If they are equal, the pass page says "Tied to
this ID card: Yes".

### 8. The pass page (`PageController.java`, `pass.html`)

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
keyboard gets a clear yellow outline on the button. And for people who have
asked their device for less motion, the stamp appears without the "thump".

---

## Safety

### CSRF: only our own page may press the button

Imagine someone forges a note: "Please let Sam out of class. Signed, Sam's
mum." The office needs a way to spot fakes.

On the web, a different website could try to make your browser send
`POST /api/hall-pass` to our app. That trick is called **CSRF**. The defence:
our server puts a random secret word into our own page. The button sends the
word back. Another website cannot read our page, so it does not know the
word, and its request is refused (error 403).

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
("Keycloak did not accept this app's certificate."). The technical details go
to the server log, where only the people running the app can read them. A
cashier says "this coupon is not valid", not the whole rule book.

---

## Tests

```bash
mvn test
```

The tests need no Keycloak. They check the parts that do the thinking:

| Test | What it proves |
|---|---|
| `TokenClaimsReaderTest` | Facts are read from a token correctly. Unknown facts are skipped. Text that is not a token is refused. |
| `HallPassServiceTest` | A pass is built correctly. "Tied to this ID card" is only true when the fingerprints are equal. The token never shows up when a `TokenResponse` is printed. |

`HallPassServiceTest` uses a **pretend Keycloak**: one line of code that
always hands back the same token. That is possible because the service only
asks for "something that can fetch a token" (`TokenClient`), not for the real
thing. Like practising a fire drill without a fire.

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

**The key is not in the image.** It arrives as a podman secret at
`/run/secrets/client.key` when the container starts.

---

## Things to try

1. **Stop Keycloak** (`podman stop hallpass-keycloak`) and press the button.
   You get "Could not reach Keycloak". Start it again with
   `podman start hallpass-keycloak`.
2. **Wait five minutes** on the pass page and watch the pass expire.
3. **Open the browser's developer tools** (F12), choose the Network tab and
   press the button. Find the `hall-pass` request and look at its headers.
   You will see the CSRF header. You will not find any token or certificate.
4. **Read the log** while you press the button: `podman logs --follow hallpass-java-app`.

---

## Problems and fixes

| What you see | Why | Fix |
|---|---|---|
| The app stops at startup and the log names a file under `certs/` or `/run/secrets/` | A certificate file or the key is missing | Run `../keycloak/make-certs.sh`. In a container, check the `--secret` line. |
| Startup error `keycloak.base-url must start with https://` | `KEYCLOAK_URL` is wrong | Use an `https://` address |
| Page: "Could not reach Keycloak. Is it running?" | Keycloak is down, still starting, or its certificate is not signed by our CA | `../demo.sh status`, `../demo.sh logs keycloak` |
| Page: "Keycloak did not accept this app's certificate." | The name or stamp on our card does not match Keycloak's list | New certs need new images: `../demo.sh down`, `build`, `up` |
| Page: "This page has been open too long." | The session ended, so the secret word is no longer known | Reload the page |
| The page has no colours or layout (running with `mvn`) | The CSS file was not built | `npm ci && npm run build` |
| Build stops at `COPY certs/...` | No certificates yet | `../keycloak/make-certs.sh` |
