# keycloak/ : the front office

This folder builds a **Keycloak** container that:

- speaks HTTPS with its own certificate (the sign on the office door),
- asks every caller for a client certificate (an ID card),
- only accepts cards stamped by **our** CA, and
- knows two apps by name: `java-app` and `go-app`.

New to the words? Read the word list in the [main README](../README.md#6-words-you-will-meet) first.

## Files

| File | What it does |
|---|---|
| `make-certs.sh` | Makes the CA and every certificate for the whole demo |
| `Containerfile` | The recipe for the Keycloak image |
| `realm/school-realm.json` | The list of who is allowed in |
| `.containerignore` | Keeps private keys out of the image |
| `certs/` | Where `make-certs.sh` puts Keycloak's files |

---

## Step 1: make the certificates

```bash
./make-certs.sh
```

Think of this script as the school's **ID card printer**. It makes:

| What | School version | Files |
|---|---|---|
| The **CA** | The principal's stamp | `ca.crt`, `ca.key` |
| Keycloak's **server certificate** | The sign on the office door | `server.crt`, `server.key` |
| The Java app's **client certificate** | An ID card for `java-app` | `client.crt`, `client.key` |
| The Go app's **client certificate** | An ID card for `go-app` | `client.crt`, `client.key` |

Then it puts each file where it is needed:

```
keycloak/certs/   ca.crt  ca.key  server.crt  server.key
java-app/certs/   ca.crt  client.crt  client.key
go-app/certs/     ca.crt  client.crt  client.key
```

Everybody gets a copy of `ca.crt`. That is fine. It is the picture of the
stamp that lets you check other people's cards. It is public.

### Two kinds of file

- **`.crt` = the card.** Public. Anyone may read it.
- **`.key` = the secret.** Private. Only its owner may read it. The script
  sets the file so only you can open it.

A grocery store example: your loyalty card number is printed on the card,
and the cashier sees it every time. That is the `.crt`. The PIN of your bank
card is never shown to anyone. That is the `.key`.

### How one card is made

For each card the script does three things with `openssl`:

1. **Make a key and a request.** "Dear principal, please stamp a card that
   says `java-app`."
2. **The CA signs the request.** Out comes the certificate. Signing is done
   with `ca.key`, which is why `ca.key` is the most secret file of all.
   Whoever has it can print cards for anyone.
3. **Check the stamp** with `openssl verify`.

### What is written on a card

| On the card | Meaning | Example |
|---|---|---|
| Subject | Who the card is for | `CN=java-app,O=Maple Street School` |
| Issuer | Who stamped it | `CN=Maple Street School Office CA,O=Maple Street School` |
| Valid until | The end date | one year from today |
| Allowed use | What the card may be used for | "client" for ID cards, "server" for the door sign |
| Other names (server only) | Every address the server answers to | `localhost`, `127.0.0.1` |

`CN` means "common name": the name. `O` means "organisation": the school.

The **allowed use** matters. An ID card cannot be used as a door sign and a
door sign cannot be used as an ID card. A staff badge at the grocery store
opens the stock room. A visitor sticker does not.

To read a card yourself:

```bash
openssl x509 -in certs/server.crt -noout -text | less
```

### Making new ones

```bash
./make-certs.sh --force
```

This throws all the old files away. Afterwards **rebuild all three images
and restart**, because the public certificates are copied into the images
during the build.

---

## Step 2: build the image

```bash
podman build -t localhost/hallpass-keycloak:latest .
```

### What the Containerfile does

The recipe has two stages. Picture a kitchen with two tables.

**Table 1, "builder".** Keycloak has a few settings that it wants to know
*before* it starts, so it can prepare itself. We set them here and run
`kc.sh build` once:

| Setting | Meaning |
|---|---|
| `KC_DB=dev-file` | Use the small built-in database. Fine for a demo. |
| `KC_HEALTH_ENABLED=true` | Add an "are you ready?" address |
| `KC_HTTPS_CLIENT_AUTH=request` | Ask callers for a client certificate |

`request` means "please show your card if you have one". People using the
admin screen in a browser have no card, and they still get in. Apps that log
in as a client **must** show a card, because the realm says so (see below).
The other choices are `none` (never ask) and `required` (no card, no entry,
not even for the admin screen).

**Table 2, the final image.** We copy the prepared Keycloak over and add
three public files:

| File in the image | What it is |
|---|---|
| `/opt/keycloak/conf/tls/server.crt` | Keycloak's own certificate |
| `/opt/keycloak/conf/tls/ca.crt` | The one stamp Keycloak accepts on client cards |
| `/opt/keycloak/data/import/school-realm.json` | The list of who is allowed in |

The three settings from table 1 are written down a second time, so the
running server and the prepared build always agree.

Then come these settings, read every time Keycloak starts:

| Setting | Meaning |
|---|---|
| `KC_HTTPS_CERTIFICATE_FILE` | Where the door sign is |
| `KC_HTTPS_CERTIFICATE_KEY_FILE` | Where the door sign's secret key will be: `/run/secrets/server.key` |
| `KC_HTTPS_TRUST_STORE_FILE` | The list of accepted stamps (just our `ca.crt`) |
| `KC_HOSTNAME` | The address Keycloak is reached at: `https://localhost:8443` |

Notice what is **not** copied: `server.key`. The image has a setting that
says where the key *will be*, but the key itself is handed over later.

The last line starts Keycloak with:

- `start`: real mode. HTTPS only. Plain HTTP is switched off.
- `--optimized`: use what table 1 prepared.
- `--import-realm`: load `school-realm.json` the first time.

---

## Step 3: the list of who is allowed in

`realm/school-realm.json` creates one realm named `school` with two clients.
Here is the entry for `java-app`, line by line:

| Line | Meaning |
|---|---|
| `"clientId": "java-app"` | The name the app gives when it asks for a token |
| `"publicClient": false` | This app must prove who it is |
| `"clientAuthenticatorType": "client-x509"` | ...and the proof is a certificate. Not a password. (X.509 is the official name for this kind of certificate.) |
| `"serviceAccountsEnabled": true` | The app may log in as itself (the "client credentials" way) |
| `"standardFlowEnabled": false` and the two lines after it | Every *other* way of logging in is switched off. Lock the doors you do not use. |
| `"fullScopeAllowed": false` | The token does not carry extra rights the app never asked for |
| `"x509.subjectdn": "CN=java-app,O=Maple Street School"` | The **exact name** that must be on the card |
| `"x509.allow.regex.pattern.comparison": "false"` | Exact means exact. No "close enough". |
| `"x509.casubjectdn": "CN=Maple Street School Office CA,..."` | The **exact name of the CA** that must have stamped the card |
| `"tls.client.certificate.bound.access.tokens": "true"` | Write the card's fingerprint into the token, so the token only works together with the card |

And for the whole realm:

| Line | Meaning |
|---|---|
| `"sslRequired": "all"` | HTTPS only, for everyone |
| `"accessTokenLifespan": 300` | A token works for 300 seconds (five minutes) |

**The names must match exactly.** If you change the names in `make-certs.sh`,
change them here too. A store clerk with a supplier list that says "Sunny
Bakery" will not let in a truck from "Sunny Bakery Inc".

---

## Step 4: run it

`../demo.sh up` does all of this for you. By hand it looks like this:

```bash
# 1. Put the private key in a sealed envelope (a podman secret).
podman secret create hallpass-keycloak-key certs/server.key

# 2. Pick a password for the admin screen and seal that too.
printf '%s' 'choose-a-long-password' | podman secret create hallpass-admin-password -

# 3. Make the pod: one shared table for all containers of the demo.
#    127.0.0.1 means: only this computer can reach these doors.
podman pod create --name hallpass \
  --publish 127.0.0.1:8443:8443 \
  --publish 127.0.0.1:8080:8080

# 4. Start Keycloak in the pod and hand it the two envelopes.
podman run --detach --pod hallpass --name hallpass-keycloak \
  --secret hallpass-keycloak-key,target=server.key,uid=1000,mode=0400 \
  --secret hallpass-admin-password,type=env,target=KC_BOOTSTRAP_ADMIN_PASSWORD \
  --env KC_BOOTSTRAP_ADMIN_USERNAME=admin \
  localhost/hallpass-keycloak:latest
```

What the `--secret` words mean:

| Word | Meaning |
|---|---|
| `target=server.key` | Put the envelope's content at `/run/secrets/server.key` inside the container |
| `uid=1000` | The file belongs to user 1000. That is the user Keycloak runs as. |
| `mode=0400` | Only that user may read it. Nobody may change it. |
| `type=env` | Give this secret as a setting (environment variable) instead of a file |

Keycloak needs about half a minute to start. Watch it with:

```bash
podman logs --follow hallpass-keycloak
```

It is ready when you see a line containing `started in`.

---

## Step 5: try it

### Look around

Open **https://localhost:8443/admin** and log in as `admin` with the
password you chose. (If you used `demo.sh`, the password is in
`certs/admin-password.txt`.)

Your browser will warn you about the certificate. Your browser has its own
list of stamps it trusts, and our home-made CA is not on it. For this demo,
choose "continue".

You start in a realm named `master`. Switch to the **school** realm (use the
realm picker, or "Manage realms" in the left menu). Under **Clients** you
will find `java-app` and `go-app`.

### Ask for a token with curl

`curl` can show a client certificate too. Run this from the `keycloak/` folder:

```bash
curl --cacert certs/ca.crt \
     --cert ../go-app/certs/client.crt \
     --key  ../go-app/certs/client.key \
     --data grant_type=client_credentials \
     --data client_id=go-app \
     https://localhost:8443/realms/school/protocol/openid-connect/token
```

| Part | Meaning |
|---|---|
| `--cacert` | The stamp we trust when Keycloak shows its certificate |
| `--cert` and `--key` | Our ID card and its secret |
| `grant_type=client_credentials` | "I am logging in as myself" |
| `client_id=go-app` | "My name is go-app" |

The answer is JSON with an `access_token` in it. That long string is the pass.

### Now try to cheat

**No card at all.** Leave out `--cert` and `--key`:

```bash
curl --cacert certs/ca.crt \
     --data grant_type=client_credentials --data client_id=go-app \
     https://localhost:8443/realms/school/protocol/openid-connect/token
```

Keycloak answers with an error such as `invalid_client` instead of a token.
No card, no pass.

**Somebody else's card.** Keep `client_id=go-app` but show the Java app's card:

```bash
curl --cacert certs/ca.crt \
     --cert ../java-app/certs/client.crt --key ../java-app/certs/client.key \
     --data grant_type=client_credentials --data client_id=go-app \
     https://localhost:8443/realms/school/protocol/openid-connect/token
```

Refused again. The stamp is real, but the name on the card is `java-app`
and the caller claimed to be `go-app`. Like using your friend's ID card.

---

## Problems and fixes

| What you see | Why | Fix |
|---|---|---|
| Build stops at `COPY ... certs/server.crt` | No certificates yet | `./make-certs.sh` |
| Container stops right after starting; the log talks about the key file | The secret is missing or belongs to the wrong user | Check the `--secret` line: `target=server.key,uid=1000,mode=0400` |
| `invalid_client` although you showed the right card | The names in the certificate and in `school-realm.json` differ | Compare with `openssl x509 -in ../go-app/certs/client.crt -noout -subject -nameopt RFC2253` |
| You changed `school-realm.json` and nothing happened | The realm is only imported when Keycloak starts with empty data | Rebuild, then remove and start the container again |
| curl: `unable to get local issuer certificate` | curl does not trust our CA | Add `--cacert certs/ca.crt` |
