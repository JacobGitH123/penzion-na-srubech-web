# Penzion Na Srubech – web

Statický web (index.html) + správa jídelního lístku (admin/) napojená na Supabase.

## Struktura

- `index.html` – web, lístek se načítá ze Supabase (když není nastavený, z `data/menu.json`)
- `admin/index.html` – správa lístku a otevírací doby (přihlášení e-mailem a heslem)
- `config.js` – adresa a anon klíč Supabase
- `data/menu.json` – záložní kopie lístku (použije se jen když Supabase neodpoví)
- `supabase/schema.sql` – tabulky, oprávnění a současný lístek

## Zprovoznění Supabase (jednou)

1. supabase.com → New project (region Frankfurt).
2. SQL Editor → New query → vlož celý `supabase/schema.sql` → Run.
   V sekci 4 jsou e-maily adminů, uprav je před spuštěním (nebo je přidej později:
   `insert into public.admins (email) values ('nekdo@email.cz');`).
3. Authentication → Users → Add user → Create new user: stejný e-mail + heslo,
   zaškrtni „Auto Confirm User“.
4. Authentication → Sign In / Providers → vypni „Allow new users to sign up“
   (aby si nikdo cizí nemohl založit účet).
5. Project Settings → API: zkopíruj Project URL a anon public key do `config.js`.
6. `git add . && git commit -m "Lístek ze Supabase" && git push` → Vercel nasadí sám.

Admin pak běží na `https://<domena>/admin/`.
