# OUTIFOR — the whole backend from a browser shell

Every command here runs in a browser shell (Google Cloud Shell, GitHub
Codespaces, or any Linux shell). Nothing has to be installed on a computer, so
this works from a phone. Allow about 20 minutes.

What you need before starting: a Supabase account, and the password you want
for the project database. Write that password down — it is not recoverable.

---

Cloud Shell asks for a Google Cloud project before it opens. Create one free
at <https://console.cloud.google.com/projectcreate> — no card. A free Firebase
project works too, because Firebase creates a Google Cloud project behind it.
Either way the project is only there to open the shell; the app's backend
stays Supabase.

## 1. The Supabase CLI

Nothing to install: `npx` runs it and keeps it cached. Set it once as `$SB`
and the rest of this page uses that.

```bash
export SB="npx -y supabase@latest"
$SB --version
```

Sign in. It prints a code and a link: open the link, paste the code.

```bash
$SB login
```

## 2. The project

```bash
$SB orgs list          # copy the id of your organisation
```

```bash
export ORG_ID='<the id from the line above>'
export DB_PASSWORD='<a strong password you choose and keep>'

$SB projects create outifor \
  --org-id "$ORG_ID" \
  --db-password "$DB_PASSWORD" \
  --region eu-central-1
```

`eu-central-1` is Frankfurt, the closest region to Algeria.

Creating takes a couple of minutes. Then take the project reference:

```bash
$SB projects list      # copy the REFERENCE ID of outifor
export PROJECT_REF='<the reference id>'
```

## 3. The code

```bash
git clone https://github.com/ya3in3335/Of.git outifor
cd outifor
git checkout claude/outifor-customer-management-llj1um
```

## 4. The database

```bash
$SB link --project-ref "$PROJECT_REF" --password "$DB_PASSWORD"
$SB db push
```

That applies `supabase/migrations/*.sql` in order: tables, indexes, triggers,
Row Level Security, the RPC functions, the Realtime publication, and the
sign-up approval gate.

## 5. The account-management function

```bash
$SB functions deploy admin-users
```

`SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` are injected by Supabase. Set
this one only if you change the login domain, and keep it equal to
`LOGIN_DOMAIN` in the app:

```bash
$SB secrets set OUTIFOR_LOGIN_DOMAIN=outifor.local
```

## 6. The keys

```bash
$SB projects api-keys --project-ref "$PROJECT_REF"
```

```bash
export SUPABASE_URL="https://$PROJECT_REF.supabase.co"
export ANON_KEY='<the anon / publishable key>'
export SERVICE_KEY='<the service_role / secret key>'
```

The anon key is public and belongs in the app. **The service_role key never
goes in the app, in git, or in a chat.** It is used only in the next step, in
this shell.

## 7. The first administrator

This creates the account and makes it an active administrator in one call: the
`outifor_provisioned` flag is what lets an account skip the approval queue, and
only the service key can set it.

```bash
export ADMIN_EMAIL='directeur@outifor.local'   # or a real address you own
export ADMIN_PASSWORD='<a strong password>'

curl -s -X POST "$SUPABASE_URL/auth/v1/admin/users" \
  -H "apikey: $SERVICE_KEY" \
  -H "Authorization: Bearer $SERVICE_KEY" \
  -H "Content-Type: application/json" \
  --data-binary @- <<JSON
{
  "email": "$ADMIN_EMAIL",
  "password": "$ADMIN_PASSWORD",
  "email_confirm": true,
  "app_metadata": { "role": "admin", "username": "directeur", "outifor_provisioned": true },
  "user_metadata": { "full_name": "Directeur" }
}
JSON
```

A JSON object with an `id` means it worked. Check the profile landed active:

```bash
export DB_URL="postgresql://postgres:$DB_PASSWORD@db.$PROJECT_REF.supabase.co:5432/postgres"
psql "$DB_URL" -c "select username, role, is_active, approval_status from public.profiles;"
```

You should see one row: `directeur | admin | t | approved`.

## 8. Who to ask while waiting

Someone waiting for approval sees this address on their screen:

```bash
psql "$DB_URL" -c "update public.app_settings set admin_contact_email = '$ADMIN_EMAIL' where id = 1;"
```

## 9. Turn sign-up on

In the dashboard, **Authentication → Providers → Email**: "Allow new users to
sign up" **on**, "Confirm email" **on**. Sign-up only puts a person in the
queue; the administrator decides.

## 10. The APK

Put the two keys in the GitHub repository so every build is a working app —
**Settings → Secrets and variables → Actions**:

| Secret | Value |
|---|---|
| `SUPABASE_URL` | `https://<ref>.supabase.co` |
| `SUPABASE_ANON_KEY` | the anon key |

With the GitHub CLI, from this same shell:

```bash
gh auth login
gh secret set SUPABASE_URL --repo ya3in3335/Of --body "$SUPABASE_URL"
gh secret set SUPABASE_ANON_KEY --repo ya3in3335/Of --body "$ANON_KEY"
gh workflow run "Build APK" --repo ya3in3335/Of --ref claude/outifor-customer-management-llj1um
```

The run produces `outifor-release.apk` under its **outifor-apk** artifact.
Build it here instead if you prefer:

```bash
cat > env/prod.json <<JSON
{
  "SUPABASE_URL": "$SUPABASE_URL",
  "SUPABASE_ANON_KEY": "$ANON_KEY",
  "LOGIN_DOMAIN": "outifor.local"
}
JSON
flutter build apk --release --dart-define-from-file=env/prod.json
```

---

## Checking it worked

```bash
psql "$DB_URL" -c "select count(*) from public.customers;"                      # 0
psql "$DB_URL" -c "select count(*) from public.profiles where is_active;"       # 1
$SB functions list --project-ref "$PROJECT_REF"                            # admin-users
```

Then open the app, sign in as `directeur`, and the Statistics tab should load.

## If something goes wrong

* `$SB db push` refused — the password in `$SB link` is wrong. Run
  `$SB link` again with the right one.
* The curl call returned `User already registered` — the account exists. Delete
  it in **Authentication → Users** and run the call again.
* `psql: command not found` — `sudo apt-get install -y postgresql-client`.
* The profile row says `is_active | f` — `outifor_provisioned` did not reach
  the trigger. Check the JSON of step 7 and recreate the user.
