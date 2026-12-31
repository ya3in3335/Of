# OUTIFOR — Backend setup and APK build (Phase 7)

Follow these steps once. Allow about 30 minutes.

## 1. Create the Supabase project

1. Go to <https://supabase.com>, create a project, and pick the region closest to
   Algeria (for example `eu-central-1` Frankfurt).
2. In **Project Settings → API**, note:
   * the **Project URL** (`https://xxxx.supabase.co`)
   * the **publishable key** (or the legacy **anon** key). This key is public
     and goes in the app.
   * the **service_role / secret key**. **Never** put this key in the app or
     in git. Supabase gives it to the Edge Function automatically.

## 2. Apply the database migrations

With the [Supabase CLI](https://supabase.com/docs/guides/cli):

```bash
supabase login
supabase link --project-ref <your-project-ref>
supabase db push            # applies supabase/migrations/*.sql in order
```

Without the CLI, paste the four files from `supabase/migrations/` into
**SQL Editor**, in filename order, and run each one.

The migrations create the tables, indexes, triggers, Row Level Security
policies, the RPC functions, and the Realtime publication.

## 3. Authentication

In **Authentication → Providers → Email**:

* turn **on** "Allow new users to sign up" — anyone may ask for an account;
* turn **on** "Confirm email", so only the owner of an address can queue up.

Sign-up is not access. An account created this way is *pending*: Row Level
Security refuses it every row, and `my_account_status()` — which returns that
one account and nothing else — is the only call it can make. It stays that way
until an administrator approves it from **Employees → Join requests**, which
is also where the role is decided. Refusing leaves the account shut out for
good. Accounts an administrator creates skip the queue entirely.

### Sign in with Google

Android does not use the browser for this. The app asks the system account
picker for an ID token and hands that straight to Supabase, which is why the
sign-in is tied to the **signing certificate** of the build.

`android/keys/outifor-dev.jks` is committed on purpose so every CI build is
signed with the same key and keeps the same fingerprint:

```
SHA-1  A7:2A:FB:62:E3:FB:A9:16:79:E9:A1:D8:76:C6:2F:F4:41:0E:32:F2
```

It is a development key and nothing more: it identifies builds, it protects
nothing. Before distributing the app, make a real key, put it in
`android/key.properties` (git-ignored, it wins over the dev key), and register
its own SHA-1 as a second Android OAuth client.

In **Google Cloud Console** (the project you already have):

1. **APIs & Services → OAuth consent screen**: External, fill in the app name
   and your support email, and add your own address as a test user while it is
   unpublished.
2. **Credentials → Create credentials → OAuth client ID → Web application**.
   Under *Authorised redirect URIs* add exactly:
   `https://<project-ref>.supabase.co/auth/v1/callback`
3. Copy the **Client ID** and **Client secret** — Supabase needs both, and the
   client ID is also what the app sends as its server client id.
4. **Create credentials → OAuth client ID → Android**, with package name
   `dz.outifor.outifor` and the SHA-1 above. It needs no secret and is never
   pasted anywhere: Google matches the app by its signature. Without it the
   account picker returns no ID token.

In Supabase, either click through **Authentication → Providers → Google** and
**URL Configuration → Redirect URLs**, or let `supabase/config.toml` do both
from a shell:

```bash
export GOOGLE_CLIENT_ID='...apps.googleusercontent.com'
export GOOGLE_SECRET='GOCSPX-...'
supabase config push
```

That pushes the whole `[auth]` block — sign-up, email confirmation, the Google
provider and the redirect URLs — and **overwrites** what the dashboard has, so
make the file say what you want before running it. The two secrets stay in the
shell; the file only names them.

That is the whole setup — the app needs no Android OAuth client, because the
browser finishes at Supabase and Supabase redirects to the deep link, which
`AndroidManifest.xml` already claims.

A Google account the directory has never seen lands in the approval queue like
any other sign-up. One whose address already belongs to a confirmed account
signs into that account instead, which is why the first administrator was
created with a real address and `email_confirm`.

Build with `--dart-define=GOOGLE_SIGN_IN=false` to hide the button, on a
project where the provider is not set up.

Supabase's built-in mail server sends only a few confirmations an hour. For a
shop that is plenty; set up your own SMTP in **Project Settings → Auth** if
you ever need more.

`supabase/config.toml` carries these values for CLI-managed projects.

## 4. Deploy the account-management Edge Function

```bash
supabase functions deploy admin-users
# Only if you change the login domain (must match LOGIN_DOMAIN in the app):
supabase secrets set OUTIFOR_LOGIN_DOMAIN=outifor.local
```

`SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` are injected by Supabase.

## 5. Create the first administrator

1. **Authentication → Users → Add user → Create new user**
   * Email: `directeur@outifor.local` (the username followed by `@` and the login domain)
   * Password: a strong password, and tick **Auto Confirm User**
2. Open `supabase/bootstrap_admin.sql`, set the email, username and name at
   the top, and run it in the **SQL Editor**.

The administrator signs in with the username `directeur` (or the full
email), and is the account that approves everyone else. Other accounts arrive
two ways: an administrator creates them in **Employees → New employee**, or a
person signs up themselves and waits in **Employees → Join requests**.

Tell people who to ask while they wait:

```sql
update public.app_settings set admin_contact_email = 'directeur@example.com' where id = 1;
```

See [CLOUD_SHELL.md](CLOUD_SHELL.md) to do all of this from a browser shell,
without installing anything on a computer.

## 6. Configure and build the Android app

Requirements: Flutter 3.47 or newer (tested with 3.50.0), Android SDK 36, JDK 17+.

```bash
cp env/example.json env/prod.json     # env/*.json is git-ignored
# edit env/prod.json: SUPABASE_URL, SUPABASE_ANON_KEY (publishable key), LOGIN_DOMAIN
flutter pub get
flutter build apk --release --dart-define-from-file=env/prod.json
# → build/app/outputs/flutter-apk/app-release.apk
```

A build made without `--dart-define-from-file` starts on a "not configured"
screen. It never pretends to work.

### Release signing (required before distributing the APK)

```bash
keytool -genkey -v -keystore ~/outifor-release.jks -keyalg RSA -keysize 2048 \
        -validity 10000 -alias outifor
```

Create `android/key.properties` (git-ignored):

```properties
storePassword=...
keyPassword=...
keyAlias=outifor
storeFile=/home/you/outifor-release.jks
```

Without this file the release APK is signed with the debug key. That is fine
for testing on your own phones, but not for distribution. Keep the keystore
safe: if you lose it, you can no longer publish updates.

Smaller APKs, one per CPU type: `flutter build apk --release --split-per-abi --dart-define-from-file=env/prod.json`.

### Shipping an update

The app checks the repository's latest release every half hour and when it
comes back to the front. Tag a release and everyone sees it:

```bash
git tag v1.0.4 && git push origin v1.0.4
```

`v1.2.3` becomes build 10203, which is what the check compares, so the
version itself is the ordering: raise any part of it and the update is seen.

Builds that are not releases carry build 0 and run no update check — only a
released app watches for releases.

Put `[required]` anywhere in the release notes and the update stops being a
suggestion: the app covers itself with a card that cannot be dismissed, and
the old build cannot be used at all. Leave it out and the update is a strip
at the top that can be put away for the session.

Write the notes for the people who read them — what changed, in their
language. The `[required]` marker is stripped before the card shows it.

### Building on GitHub instead of on your machine

`.github/workflows/build-apk.yml` builds the APK on every push and on
**Actions → Build APK → Run workflow**. Download it from the run's
**outifor-apk** artifact. Push a `v1.0.0`-style tag and the APK is attached to
a GitHub release as well.

Add these in **Settings → Secrets and variables → Actions** (repository
secrets). Without the first two the workflow still produces an APK, but it
opens on the "not configured" screen and the file is named
`outifor-release-unconfigured.apk`.

| Secret | Needed for |
|---|---|
| `SUPABASE_URL` | A working build |
| `SUPABASE_ANON_KEY` | A working build |
| `LOGIN_DOMAIN` | Optional, defaults to `outifor.local` |
| `ANDROID_KEYSTORE_BASE64` | Real release signing: `base64 -w0 ~/outifor-release.jks` |
| `ANDROID_KEYSTORE_PASSWORD` | Real release signing |
| `ANDROID_KEY_ALIAS` | Real release signing |
| `ANDROID_KEY_PASSWORD` | Real release signing |

Without the keystore secrets the APK is signed with the debug key: fine for
your own phones, not for distribution.

## 7. Optional configuration (`env/prod.json`)

| Key | Default | Purpose |
|---|---|---|
| `LOGIN_DOMAIN` | `outifor.local` | Usernames map to `username@LOGIN_DOMAIN`. Must match `OUTIFOR_LOGIN_DOMAIN`. |
| `MAP_TILE_URL` | OpenStreetMap | Tile server. With many users, use a commercial provider (MapTiler, Stadia…), because OSM's servers have a fair-use policy. |
| `MAP_TILE_ATTRIBUTION` | `© OpenStreetMap contributors` | Attribution shown on maps. |
| `GEOCODING_URL` | `https://nominatim.openstreetmap.org` | Address search (Nominatim API, max 1 request/s). |
| `GEOCODING_COUNTRIES` | `dz` | Countries searched. |

## 8. Run the tests

```bash
flutter analyze
flutter test                      # unit + widget tests
# Database permission tests (needs a local PostgreSQL 15+ with pg_trgm/unaccent, run as a superuser):
scripts/test_db.sh
```

## 9. Daily operation notes

* **Deactivating an employee** cuts off their server access immediately: RLS
  checks `is_active` on every request, and the auth account is banned. Their
  phone signs out and erases its cached copy at the next connection. A phone
  that stays offline keeps the copy it had already downloaded; that copy
  contains no administrator notes.
* **Backups:** Supabase takes daily backups on paid plans. Use
  `supabase db dump` for your own backups.
* **Push notifications** are not set up. The Notifications screen lists the
  directory changes the phone received through sync. Server push (FCM) can be
  added later without changing the data model.

## Demo build (no server)

To show the app without a Supabase project:

```bash
flutter build apk --release --split-per-abi --dart-define=DEMO_MODE=true
```

The demo uses an in-memory backend that enforces the same role rules, holds
sample data, and resets on restart. Every screen carries a "DEMO" ribbon. The
login screen shows two buttons that sign in with one tap — **admin**
(`admin` / `demo1234`) and **livreur** (`livreur` / `demo1234`) — so a demo in
front of a client needs no typing. The credentials stay printed on the
buttons, and the fields are filled as they sign in, so the viewer sees which
account is being used. A third demo account, `ancien` / `demo1234`, exists to
show a deactivated account being refused; it has no button, type it in.

The GitHub Actions workflow builds this demo APK on every run as well
(`outifor-demo.apk`, artifact `outifor-demo-apk`), so it needs no secrets.
Never distribute a demo build as the production app.

## Searching for a shop by name (Google Places)

The address card and the map picker search Google Places first, so a customer
who listed their shop is found by the name the admin already has in front of
them. Without the key below the app still works: it falls back to the
OpenStreetMap search, which finds streets and towns but very few shops.

The key never ships in the APK — an APK can be unzipped, and a leaked Maps key
is billed to whoever owns it. It lives in a Supabase secret, and the app calls
the `places` Edge Function, which only answers a signed-in, active user.

1. Google Cloud console → create a project → **Enable** the *Places API (New)*.
2. APIs & Services → Credentials → **Create credentials → API key**.
3. Open the key → **API restrictions → Restrict key → Places API (New)**.
   Leave the application restriction as *None*: the call comes from Supabase,
   not from a phone, so an Android restriction would block it.
4. Put the key in Supabase and deploy the function:

   ```bash
   supabase secrets set GOOGLE_MAPS_API_KEY='the-key' --project-ref "$REF"
   supabase functions deploy places --project-ref "$REF"
   ```

5. Nothing to rebuild. Open the app, add a customer, and type a shop name.

### What it costs

Google replaced the old $200 monthly credit with a free monthly allowance per
API. Text Search sits in the Pro tier, which carries a few thousand free calls
a month; a search fires at most once every 600 ms of typing and only from the
customer form or the map picker, so a directory of this size stays inside the
free allowance. Set a budget alert on the billing account anyway, and keep the
key restricted to the Places API so a leak cannot be spent on anything else.

## Sharing a place from Google Maps (no key, no billing)

Google Maps cannot hand a chosen place back to another app, but every place
has a Share button, and OUTIFOR now appears in that sheet. The flow:

1. In the customer form, tap **Open Google Maps** (or open Maps yourself).
2. Search the shop by name and open it.
3. **Share → OUTIFOR.**
4. The app opens the customer form with the pin already dropped and the
   business name filled; the wilaya and the commune come from a free
   OpenStreetMap reverse lookup.

This path costs nothing and needs no Google account, no API key and no card.
It is the one to rely on when the Places key above is not set up.

One caveat worth knowing: the shared link's format is Google's own and is not
a published API. It has been stable for years, and the parser understands four
shapes, but if Google changes it the fix is in
`lib/data/services/shared_place_service.dart` — `pointIn` and `nameInUrl`,
both covered by `test/unit/shared_place_test.dart`.
