# DJ Davindski – muziekverzoekjes

Deze site is aangepast naar een **eigen berichtenportaal**, zonder WhatsApp of e-mail voor verzoekjes.

- `index.html`: gasten sturen artiest, titel en naam rechtstreeks naar de database.
- `dashboard.html`: DJ-inbox met Nieuw, In wachtrij en Gedraaid. Ververst iedere 10 seconden.
- `config.js`: Supabase-project URL en publiek toegestane publishable key.
- `supabase.sql`: SQL voor database, toegang en beveiliging.

## Activeren
1. Maak een eigen project aan bij https://supabase.com
2. Voer `supabase.sql` uit in SQL Editor.
3. Maak jouw DJ-login aan via Supabase > Authentication > Users.
4. Kopieer de UUID van die gebruiker en voer in SQL Editor uit:
   `insert into public.dj_admins(user_id) values ('JOUW_UUID');`
5. Vul in `config.js` de Supabase **Project URL** en **publishable / anon key** in. **Nooit** de service_role / secret key toevoegen.
6. Activeer GitHub Pages: repository Settings > Pages > Deploy from branch > main > /(root).
7. Test vanaf een tweede toestel.

Verzoekjessite: https://davidsterke-sketch.github.io/-dj-davindski-verzoekjes/

Privé DJ-dashboard: https://davidsterke-sketch.github.io/-dj-davindski-verzoekjes/dashboard.html

Tot de database is ingesteld, staat inzenden bewust uit en verschijnt een melding. Gasten hoeven geen account te maken. Alleen de geregistreerde DJ-admin kan berichten lezen. Voor grotere feesten is een CAPTCHA/rate limiter aan te bevelen.


## Gratis pushmeldingen via ntfy (proefopstelling)
Er is een DATABASE INSERT-trigger ingesteld: `dj_request_ntfy_notification`.
Deze triggert bij een nieuw muziekverzoekje en probeert via `pg_net`
een ntfy-melding te versturen. Het topic wordt alleen in Supabase Vault opgeslagen,
niet in de publieke site of GitHub. Het bericht bevat geen gastnaam of liedgegevens.
Wie het privétopic weet, kan de meldingen lezen; deel het dus niet publiek.

Installeer op je telefoon de ntfy-app: https://ntfy.sh
Abonneer je op het privétopic dat bij inrichting is verstrekt.

BELANGRIJKE TESTSTATUS (15-12-2026):
Het technisch versturen is getest, maar ntfy.sh gaf HTTP 429:
'daily message quota reached'. De meldingen kunnen dus nog NIET
als betrouwbaar of operationeel worden beschouwd. Dit kan onder meer
voorkomen als Supabase via een gedeeld IP-adres de gratis limiet raakt.
De verzoekjes worden wel in Supabase opgeslagen. Pas na een geslaagde
echte push-test kan deze functie als actief worden beschouwd.
