# keycloak/ : the front office

This folder builds a **Keycloak** container that:

- speaks HTTPS with its own certificate (the sign on the office door),
- asks every caller for a client certificate (an ID card),
- only accepts cards stamped by **our** CA,
- knows five cards by name, and
- keeps a **user** for each card, with a **role**: admin, teacher, student or parent.

New to the words? Read the word list in the [main README](../README.md#7-words-you-will-meet) first.

## Files

| File | What it does |
|---|---|
| `make-certs.sh` | Makes the CA and every certificate for the whole demo |
| `Containerfile` | The recipe for the Keycloak image |
| `realm/school-realm.json` | Roles, cards and users: who is allowed in, and as what |
| `.containerignore` | Keeps private keys out of the image |
| `certs/` | Where `make-certs.sh` puts Keycloak's files |

---

## Step 1: make the certificates

```bash
./make-certs.sh
```

Think of this script as the school's **ID card printer**. It makes:

| What | School version | Name on it |
|---|---|---|
| The **CA** | The principal's stamp | `Maple Street School Office CA` |
| Keycloak's **server certificate** | The sign on the office door | `localhost` |
| Four **client certificates** for the web app | ID cards for the principal, a teacher, a student, a parent | `admin-card`, `teacher-card`, `student-card`, `parent-card` |
| One **client certificate** for the Go test program | Its own ID card | `go-app` |

Then it puts each file where it is needed:

```
keycloak/certs/   ca.crt  ca.key  server.crt  server.key

java-app/certs/   ca.crt
                  admin.crt    admin.key
                  teacher.crt  teacher.key
                  student.crt  student.key
                  parent.crt   parent.key

go-app/certs/     ca.crt  client.crt  client.key
                  admin.crt  teacher.crt  student.crt  parent.crt   (cards only, no keys)
```

Everybody gets a copy of `ca.crt`. That is fine. It is the picture of the
stamp that lets you check other people's cards. It is public.

The Go test program gets a copy of the four cards so it can test them. It
does **not** get a second copy of their keys. Each key lives in exactly one
place, `java-app/certs/`.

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
   says `teacher-card`."
2. **The CA signs the request.** Out comes the certificate. Signing is done
   with `ca.key`, which is why `ca.key` is the most secret file of all.
   Whoever has it can print cards for anyone.
3. **Check the stamp** with `openssl verify`.

### What is written on a card

| On the card | Meaning | Example |
|---|---|---|
| Subject | Who the card is for | `CN=teacher-card,O=Maple Street School` |
| Issuer | Who stamped it | `CN=Maple Street School Office CA,O=Maple Street School` |
| Valid until | The end date | one year from today |
| Allowed use | What the card may be used for | "client" for ID cards, "server" for the door sign |
| Other names (server only) | Every address the server answers to | `localhost`, `127.0.0.1` |

`CN` means "common name": the name. `O` means "organisation": the school.

Notice what is **not** on the card: the role. The card only says *who* you
are. *What* you are (teacher, student, ...) is looked up in Keycloak. That
way the school can change someone's role without printing a new card.

The **allowed use** matters. An ID card cannot be used as a door sign and a
door sign cannot be used as an ID card. A staff badge at the grocery store
opens the stock room. A visitor sticker does not.

To read a card yourself:

```bash
openssl x509 -in ../java-app/certs/teacher.crt -noout -text | less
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
Keycloak admin screen in a browser have no card, and they still get in.
Cards that log in as a client **must** be shown, because the realm says so
(see below). The other choices are `none` (never ask) and `required` (no
card, no entry, not even for the admin screen).

**Table 2, the final image.** We copy the prepared Keycloak over and add
three public files:

| File in the image | What it is |
|---|---|
| `/opt/keycloak/conf/tls/server.crt` | Keycloak's own certificate |
| `/opt/keycloak/conf/tls/ca.crt` | The one stamp Keycloak accepts on client cards |
| `/opt/keycloak/data/import/school-realm.json` | Roles, cards and users |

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

## Step 3: roles, cards and users

`realm/school-realm.json` creates one realm named `school`. The file has
four lists. Together they form a chain:

```
   ID card  --->  client  --->  user  --->  role
 (certificate)  (the card's   (the card's  (what that
                 entry on      account)     user is)
                 the list)
```

### List 1: `roles`

```json
{ "name": "teacher", "description": "Teaches a class. Used by a teacher's ID card." }
```

Four roles: `admin`, `teacher`, `student`, `parent`. A role is only a word.
It gets its meaning from the apps that read it. In the grocery store, the
word "cashier" on a badge means nothing until a till checks for it.

### List 2: `clients`

One entry for each ID card. Here is `teacher-card`, line by line:

| Line | Meaning |
|---|---|
| `"clientId": "teacher-card"` | The name given when this card asks for a token |
| `"publicClient": false` | Whoever uses this name must prove who they are |
| `"clientAuthenticatorType": "client-x509"` | ...and the proof is a certificate. Not a password. (X.509 is the official name for this kind of certificate.) |
| `"serviceAccountsEnabled": true` | The card holder may log in as itself (the "client credentials" way). Keycloak keeps a user for it. |
| `"standardFlowEnabled": false` and the two lines after it | Every *other* way of logging in is switched off. Lock the doors you do not use. |
| `"fullScopeAllowed": false` | Tokens for this card carry only the roles listed for it in list 4. Nothing extra. |
| `"defaultClientScopes": [...]` | Which groups of facts go into the token. See the small table below. |
| `"x509.subjectdn": "CN=teacher-card,O=Maple Street School"` | The **exact name** that must be on the card |
| `"x509.allow.regex.pattern.comparison": "false"` | Exact means exact. No "close enough". |
| `"x509.casubjectdn": "CN=Maple Street School Office CA,..."` | The **exact name of the CA** that must have stamped the card |
| `"tls.client.certificate.bound.access.tokens": "true"` | Write the card's fingerprint into the token, so the token only works together with the card |

The `defaultClientScopes` are four standard bundles that Keycloak already
knows:

| Scope | Puts this in the token |
|---|---|
| `basic` | The id of the user |
| `roles` | The user's roles. Without this one, no role would show up. |
| `profile` | The user's name |
| `service_account` | The client's name (`client_id`) |

### List 3: `users`

```json
{
  "username": "service-account-teacher-card",
  "enabled": true,
  "serviceAccountClientId": "teacher-card",
  "realmRoles": ["teacher"]
}
```

| Line | Meaning |
|---|---|
| `"username"` | The user's name. For a card's user, Keycloak always uses `service-account-` plus the client's name. |
| `"enabled": true` | The account is switched on |
| `"serviceAccountClientId": "teacher-card"` | **This is the link between card and user.** It says: "this is the account that belongs to the client `teacher-card`". |
| `"realmRoles": ["teacher"]` | **This is the link between user and role.** |

So the school's big book has a line for every card: whose card it is, and
what that person is.

The Go test program's card has a user too, with an empty role list. It can
get a pass, but the pass opens nothing.

### List 4: `scopeMappings`

```json
{ "client": "teacher-card", "roles": ["teacher"] }
```

This says: "a token made for `teacher-card` may carry the role `teacher`,
and no other role". It is a second lock. Suppose someone gives the teacher's
user the role `admin` by mistake. The token for `teacher-card` would still
only say `teacher`. Give out only what is needed.

### For the whole realm

| Line | Meaning |
|---|---|
| `"sslRequired": "all"` | HTTPS only, for everyone |
| `"accessTokenLifespan": 300` | A token works for 300 seconds (five minutes) |

**The names must match exactly** in all four lists and on the certificates.
If you change a name in `make-certs.sh`, change it here too. A store clerk
with a supplier list that says "Sunny Bakery" will not let in a truck from
"Sunny Bakery Inc".

---

## Step 4: run it

`../demo.sh up` does all of this for you. By hand it looks like this:

```bash
# 1. Put the private key in a sealed envelope (a podman secret).
podman secret create hallpass-keycloak-key certs/server.key

# 2. Pick a password for the Keycloak admin screen and seal that too.
printf '%s' 'choose-a-long-password' | podman secret create hallpass-keycloak-admin-password -

# 3. Make the pod: one shared table for all containers of the demo.
#    127.0.0.1 means: only this computer can reach these doors.
podman pod create --name hallpass \
  --publish 127.0.0.1:8443:8443 \
  --publish 127.0.0.1:8080:8080

# 4. Start Keycloak in the pod and hand it the two envelopes.
podman run --detach --pod hallpass --name hallpass-keycloak \
  --secret hallpass-keycloak-key,target=server.key,uid=1000,mode=0400 \
  --secret hallpass-keycloak-admin-password,type=env,target=KC_BOOTSTRAP_ADMIN_PASSWORD \
  --env KC_BOOTSTRAP_ADMIN_USERNAME=kcadmin \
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

Open **https://localhost:8443/admin** and log in as `kcadmin` with the
password you chose. (If you used `demo.sh`, the password is in
`certs/keycloak-admin-password.txt`.)

`kcadmin` is the person who looks after **Keycloak itself**. It is not the
school's `admin` role. The janitor with the keys to the building is not the
principal.

Your browser will warn you about the certificate. Your browser has its own
list of stamps it trusts, and our home-made CA is not on it. For this demo,
choose "continue".

You start in a realm named `master`. Switch to the **school** realm (use the
realm picker, or "Manage realms" in the left menu). Then look at:

- **Realm roles**: the four roles.
- **Clients**: the five cards. Open `teacher-card` and find the tab
  **Service accounts roles**. It shows the user that belongs to the card and
  the role `teacher`.

### Ask for a token with curl

`curl` can show a client certificate too. Run this from the `keycloak/` folder:

```bash
curl --cacert certs/ca.crt \
     --cert ../java-app/certs/teacher.crt \
     --key  ../java-app/certs/teacher.key \
     --data grant_type=client_credentials \
     --data client_id=teacher-card \
     https://localhost:8443/realms/school/protocol/openid-connect/token
```

| Part | Meaning |
|---|---|
| `--cacert` | The stamp we trust when Keycloak shows its certificate |
| `--cert` and `--key` | The ID card and its secret |
| `grant_type=client_credentials` | "I am logging in as myself" |
| `client_id=teacher-card` | "The name on my card is teacher-card" |

The answer is JSON with an `access_token` in it. That long string is the
pass. The role is packed inside it. To see the role in plain words, use the
Go test program: `../demo.sh test teacher`.

### Now try to cheat

**No card at all.** Leave out `--cert` and `--key`:

```bash
curl --cacert certs/ca.crt \
     --data grant_type=client_credentials --data client_id=teacher-card \
     https://localhost:8443/realms/school/protocol/openid-connect/token
```

Keycloak answers with an error such as `invalid_client` instead of a token.
No card, no pass.

**A student wants to be the principal.** Show the student's card but say
`client_id=admin-card`:

```bash
curl --cacert certs/ca.crt \
     --cert ../java-app/certs/student.crt --key ../java-app/certs/student.key \
     --data grant_type=client_credentials --data client_id=admin-card \
     https://localhost:8443/realms/school/protocol/openid-connect/token
```

Refused again. The stamp is real, but the name on the card is
`student-card` and the caller claimed to be `admin-card`. Like using your
friend's ID card.

---

## Problems and fixes

| What you see | Why | Fix |
|---|---|---|
| Build stops at `COPY ... certs/server.crt` | No certificates yet | `./make-certs.sh` |
| Container stops right after starting; the log talks about the key file | The secret is missing or belongs to the wrong user | Check the `--secret` line: `target=server.key,uid=1000,mode=0400` |
| Container stops while importing; the log names a client, user or role | A name in `school-realm.json` does not match between the four lists | Compare the names in `clients`, `users` and `scopeMappings` |
| `invalid_client` although you showed the right card | The names in the certificate and in `school-realm.json` differ | Compare with `openssl x509 -in ../java-app/certs/teacher.crt -noout -subject -nameopt RFC2253` |
| The token has no role | The user's `realmRoles` or the card's `scopeMappings` entry is missing, or `roles` is not in `defaultClientScopes` | Fix the realm file, rebuild, start again |
| You changed `school-realm.json` and nothing happened | The realm is only imported when Keycloak starts with empty data | Rebuild, then remove and start the container again |
| curl: `unable to get local issuer certificate` | curl does not trust our CA | Add `--cacert certs/ca.crt` |
