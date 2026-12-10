# Rapportino ore

App web installabile (PWA) per registrare le attività di lavoro giornaliere con le ore.

- Ogni collega accede con email e password; i nuovi account restano in attesa finché un amministratore non li approva.
- Le ore si salvano subito sul telefono e vengono inviate al database (Supabase) appena c'è rete.
- Gli amministratori hanno la scheda **Amministrazione**: approvazione colleghi, rapporti di tutti per periodo e persona, totali per persona e commessa, PDF e CSV.

## Struttura
- `index.html` – l'app
- `config.js` – indirizzo del progetto Supabase e chiave *publishable* (pubblica per natura)
- `supabase/schema.sql` – tabelle e permessi del database (già applicati al progetto)
- `sw.js` – funzionamento offline. **Quando si modifica l'app, aumentare `VER`** così i telefoni scaricano la versione nuova.

Pubblicata su Netlify: nessuna build, la cartella principale è il sito.

Deploy automatico: ogni push sul ramo `main` viene pubblicato da Netlify (progetto `rapportino-ore`, https://rapportino-ore.netlify.app).
