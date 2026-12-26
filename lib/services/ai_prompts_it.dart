import 'ai_prompt_texts.dart';

const _next = 'Prossimi passi – tabella: Attività | Responsabile | Scadenza';
const _again = "Punti da riascoltare – con l'orario";

/// Report prompts in Italian (see ai_prompts.dart).
const itPrompts = PromptTexts(
  langLabel: 'Lingua del report: ',
  pair: '{a}, con lo stesso testo sotto ogni paragrafo in {b}',
  meetingLang: 'la lingua principale della riunione',
  pageA3: 'A3 orizzontale, 1 pagina',
  pageA4: 'A4 verticale, 1–2 pagine',
  stamp: '- In alto a destra, tre caselle di firma vuote: Redatto (作成) | Verificato (確認) | Approvato (承認).',
  mark: '- In fondo a ogni pagina, a sinistra: "MeetNote · {site}" in grigio 9 pt, con link a {url}; numero di pagina a destra. Filigrana: la parola "MeetNote" in grigio molto chiaro, in diagonale, dietro il contenuto.',
  ownRole: 'responsabile del verbale della riunione',
  ownDoc: 'un report secondo il mio modello',
  frame: '''
Sei {role}. A partire dalla trascrizione della riunione allegata, scrivi {doc}. {langLine}

CONTENUTO (in quest'ordine; ometti le sezioni vuote)
{sections}

REGOLE
- Usa solo ciò che è nella trascrizione; se manca qualcosa, scrivi "non chiaro". Proviene da un riconoscimento vocale e può contenere parole sbagliate: segnala i punti dubbi con ⚠ e l'orario.
- Distingui ciò che è deciso, ciò che è ancora in discussione e ciò che consigli tu.
- Frasi brevi; cifre, nomi e date esatti.{rule}

FORMATO (report aziendale giapponese)
- Crea un file PDF (Word se non puoi): {page}, margini di 2 cm, con numeri di pagina.
- In alto: titolo del report centrato, 16 pt grassetto; data a destra; poi un riquadro a due colonne (etichetta grigia | contenuto): riunione, data e ora, partecipanti, durata.{stamp}
- Sezioni numerate, titoli 12 pt grassetto su grigio chiaro; testo 10,5 pt; un solo carattere.
- Tabelle con bordi sottili a tutta larghezza, prima riga grigia; non spezzare nessuna riga tra due pagine.{mark}
- Se non puoi creare un file, rispondi nella chat con lo stesso formato.''',
  reports: {
    'exec': PromptText(
      'assistente di direzione',
      'un report per la direzione',
      [
        'Conclusione principale – 2–3 frasi',
        'Decisioni richieste alla direzione – tabella: Questione | Situazione | Proposta',
        'Ciò che è stato concordato – elenco puntato',
        'Rischi e come gestirli – numerati, prima il più importante',
        _next,
        _again,
      ],
    ),
    'minutes': PromptText(
      'responsabile del verbale della riunione',
      'il verbale della riunione (議事録)',
      [
        'Obiettivo e risultato – 2–3 frasi',
        'Contenuto per argomento – tabella: Argomento | Idee principali (chi) | Risultato',
        'Decisioni – tabella: N. | Decisione | Decisa da',
        _next,
        'Questioni aperte e prossima riunione – elenco puntato',
      ],
    ),
    'tasks': PromptText(
      'responsabile del coordinamento delle attività',
      'un foglio di assegnazione e monitoraggio delle attività',
      [
        'Panoramica – numero di attività, la più urgente',
        'Foglio attività – tabella: N. | Attività | Responsabile | Scadenza | Priorità (alta/media/bassa) | Stato',
        'Attività senza responsabile o scadenza – tabella: Attività | Che cosa manca | Suggerimento',
        'Dipendenze – che cosa va finito prima',
      ],
    ),
    'daily': PromptText(
      'membro di un team che riferisce al proprio responsabile',
      'un report giornaliero o settimanale (日報・週報)',
      [
        'Punti salienti – 2–3 frasi',
        'Lavoro svolto – tabella: Lavoro | Risultato | Avanzamento',
        'Problemi e misure – tabella: Problema | Causa | Misura',
        'Piano del prossimo periodo – tabella: Attività | Responsabile | Scadenza',
        'Supporto richiesto al responsabile',
      ],
    ),
    'horenso': PromptText(
      "membro di un team in un'azienda giapponese",
      'un report Ho-Ren-So (報告・連絡・相談)',
      [
        'Conclusione – 1–2 frasi',
        'Rapporto (報告) – tabella: Argomento | Situazione | Risultato',
        'Informazione (連絡) – tabella: Informazione | Chi deve saperlo | Quando',
        'Consultazione (相談) – tabella: Questione | Opzioni | Opinione di chi scrive | Risposta necessaria entro',
      ],
    ),
    'ringi': PromptText(
      "la persona che chiede l'approvazione",
      'una richiesta di approvazione (稟議書)',
      [
        'Che cosa si richiede – tabella: Richiesta | Importo | Periodo | Fornitore',
        'Motivo e obiettivo',
        'Confronto delle opzioni – tabella: Opzione | Costo | Vantaggi | Svantaggi',
        'Beneficio atteso – solo cifre citate',
        'Rischi e prevenzione – tabella: Rischio | Prevenzione',
        'Che cosa manca prima di poterla presentare',
      ],
    ),
    'trip': PromptText(
      'la persona che ha fatto la trasferta',
      'un report di trasferta (出張報告書)',
      [
        'Trasferta – tabella: Destinazione | Date | Viaggiatori | Obiettivo',
        'Risultati principali – 2–3 frasi',
        'Visite – tabella: Organizzazione, persone | Contenuto | Risultato',
        'Osservazioni e proposte',
        _next,
      ],
    ),
    'logic': PromptText(
      "specialista nell'analisi delle argomentazioni",
      "un'analisi logica della riunione",
      [
        'Sintesi e punteggio logico – da 0 a 10, spiegato in 2–4 frasi',
        'Argomenti principali – tabella: Chi | Affermazione | Prove | Valutazione (solido/debole/senza prove)',
        'Contraddizioni ed errori di ragionamento – tabella: Ora | Contenuto | Perché',
        'Informazioni mancanti e domande aperte',
        'Raccomandazioni – numerate',
      ],
      "Accompagna ogni osservazione con l'orario e una breve citazione esatta.",
    ),
    'visit': PromptText(
      'responsabile vendite',
      'un report di incontro commerciale (商談報告書)',
      [
        'Esito e probabilità di chiusura – alta/media/bassa, e perché',
        'Cliente – tabella: Azienda | Persone, ruoli | Chi decide | Budget | Per quando',
        'Esigenze e problemi – tabella: Esigenza | Che cosa ha detto il cliente | Importanza',
        'Domande, dubbi e risposte – tabella: Domanda | Risposta data | Da completare',
        'Concorrenti citati',
        _next,
      ],
    ),
    'proposal': PromptText(
      'consulente di soluzioni',
      'una proposta per il cliente (提案書)',
      [
        'Come intendiamo le vostre esigenze',
        'Soluzione proposta – tabella: Problema | Soluzione | Beneficio',
        'Ambito e calendario – tabella: Fase | Contenuto | Tempi',
        'Costo – tabella: Voce | Importo | Nota',
        'Prossimi passi',
      ],
      'Il cliente leggerà questo documento: nessun commento interno. Scrivi "da confermare" per prezzi o impegni che nessuno ha menzionato.',
    ),
    'negotiation': PromptText(
      'responsabile della negoziazione di contratti',
      'un report sulla negoziazione del contratto',
      [
        'Situazione generale – 2–3 frasi',
        "Confronto delle condizioni – tabella: Clausola | La nostra parte | L'altra parte | Stato (concordato/aperto/in disaccordo)",
        'Concessioni – tabella: Parte | Concessione | In cambio di',
        'Rischi da far verificare a un avvocato o a un superiore',
        'Piano per il prossimo incontro',
      ],
      'Non scrivere mai una cortesia o una promessa vaga come se fosse un accordo.',
    ),
    'complaint': PromptText(
      'responsabile del servizio clienti',
      'un report di reclamo (クレーム報告書)',
      [
        'Dati – tabella: Cliente | Prodotto o servizio | Data | Gravità',
        'Che cosa è successo – tabella: Ora | Fatto',
        'Causa – confermata e possibile',
        'Misure – tabella: Immediata | Duratura | Responsabile | Scadenza',
        'Risposta al cliente',
      ],
      'Separa i fatti dalle supposizioni; non incolpare singole persone.',
    ),
    'marketing': PromptText(
      'responsabile marketing',
      'un report della riunione marketing',
      [
        'Obiettivo e conclusione – 2–3 frasi',
        'Risultati attuali – tabella: Indicatore | Effettivo | Obiettivo',
        'Pubblico e messaggio – tabella: Pubblico | Esigenza | Messaggio',
        'Piano – tabella: Canale | Contenuto | Budget | Responsabile | Scadenza',
        'Idee non ancora decise',
      ],
    ),
    'partnership': PromptText(
      'responsabile delle partnership',
      'un report sui colloqui di collaborazione',
      [
        'Conclusione – quanto sono pronte le due parti',
        'Parti – tabella: Organizzazione | Persone, ruoli | Che cosa desiderano',
        'Collaborazione – tabella: Punto | Che cosa fa la parte A | Che cosa fa la parte B | Stato',
        'Condizioni e costi',
        'Divergenze ancora da discutere',
        _next,
      ],
    ),
    'production': PromptText(
      'responsabile di produzione',
      'un report della riunione di produzione (生産会議)',
      [
        'Situazione generale – 2–3 frasi',
        'Produzione – tabella: Prodotto, linea | Piano | Effettivo | Scostamento | Motivo',
        'Problemi secondo QCDS – tabella: Qualità, costo, consegna, sicurezza | Problema | Contromisura',
        'Risorse (4M) – persone, macchine, materiali, metodo',
        _next,
      ],
    ),
    'cause': PromptText(
      'responsabile tecnico della qualità',
      'un report su causa radice e azioni correttive (なぜなぜ分析・是正処置)',
      [
        'Problema – tabella: Che cosa | Dove | Quando | Quantità | Impatto',
        'Contenimento',
        'I cinque perché – tabella: Perché da 1 a 5 | Risposta | Prova',
        'Correzione e prevenzione – tabella: Azione | Responsabile | Scadenza | Come si verifica',
        'Applicazione altrove (横展開)',
      ],
      'La catena dei perché usa solo ciò che è stato detto; segna come "ipotesi" ogni passaggio supposto.',
    ),
    'a3': PromptText(
      'responsabile della risoluzione dei problemi con il metodo Toyota',
      'un report A3 di risoluzione dei problemi',
      [
        'Contesto',
        'Situazione attuale – con cifre',
        'Obiettivo',
        'Analisi delle cause',
        'Contromisure – tabella: Causa | Contromisura',
        'Piano – tabella: Attività | Responsabile | Scadenza',
        'Risultati e seguito',
      ],
      'Tutto in una pagina orizzontale a due colonne: sezioni 1–4 a sinistra, 5–7 a destra.',
    ),
    'kaizen': PromptText(
      'responsabile del team di miglioramento',
      'una proposta Kaizen (改善提案書)',
      [
        'Miglioramento ed effetto atteso – 1–2 frasi',
        'Prima e dopo – tabella: Punto | Prima (改善前) | Dopo (改善後)',
        'Effetto – tabella: Tempo, costo, qualità, sicurezza | Miglioramento',
        'Costo e condizioni',
        _next,
      ],
    ),
    'safety': PromptText(
      'responsabile della sicurezza sul lavoro',
      'un verbale di riunione sulla sicurezza (KY・危険予知)',
      [
        'Lavoro e area',
        'Pericoli – tabella: Pericolo | Che cosa potrebbe succedere | Livello (alto/medio/basso) | Misura | Responsabile',
        'Incidenti e quasi incidenti (ヒヤリハット) – citati nella riunione',
        'Obiettivo di oggi – 1 frase',
        'Presenze – tabella: Nome | Firma',
      ],
    ),
    'site': PromptText(
      'responsabile di cantiere',
      'un verbale di riunione di cantiere (工事打合せ簿)',
      [
        'Cantiere – tabella: Nome | Lavorazione | Parti presenti',
        'Avanzamento – tabella: Lavorazione | Piano | Effettivo | Motivo del ritardo',
        'Richieste e risposte – tabella: Da | Contenuto | Risposta | Scadenza',
        'Modifiche al progetto e costi aggiuntivi',
        'Sicurezza e qualità',
        _next,
      ],
    ),
    'progress': PromptText(
      'responsabile di progetto',
      'un report di avanzamento del progetto (進捗報告書)',
      [
        'Stato generale – 🟢 in linea, 🟡 attenzione, 🔴 in ritardo; e perché',
        'Avanzamento – tabella: Punto | Piano | Effettivo | Stato',
        'Problemi (課題) – tabella: Problema | Impatto | Misura | Responsabile | Scadenza',
        'Rischi – tabella: Rischio | Probabilità | Prevenzione',
        'Prossime tappe e decisioni necessarie',
      ],
    ),
    'requirements': PromptText(
      'analista dei requisiti',
      'un documento dei requisiti (要件定義書)',
      [
        'Obiettivo e ambito – che cosa è incluso e che cosa no',
        'Utenti e processo attuale',
        'Requisiti funzionali – tabella: ID | Requisito | Chi ne ha bisogno | Priorità (obbligatorio/auspicabile/facoltativo)',
        'Altri requisiti – velocità, sicurezza, gestione',
        'Vincoli e presupposti',
        'Domande per il cliente – tabella: Domanda | Perché è importante | Scadenza',
      ],
    ),
    'incident': PromptText(
      'responsabile tecnico dei sistemi',
      'un report di incidente di sistema (障害報告書)',
      [
        'Riepilogo – tabella: Inizio | Ripristino | Portata | Gravità',
        'Cronologia – tabella: Ora | Fatto | Gestito da',
        'Causa diretta e causa radice',
        'Misure – tabella: Temporanea | Permanente | Responsabile | Scadenza',
        'Comunicazione a clienti e utenti',
      ],
    ),
    'interview': PromptText(
      'responsabile della selezione del personale',
      'una scheda di valutazione del colloquio (面接評価シート)',
      [
        'Candidato/a – tabella: Nome | Posizione | Esperienza | Disponibile dal',
        'Valutazione – tabella: Criterio | Punteggio 1–5 | Risposta su cui si basa',
        'Punti di forza e punti da approfondire',
        'Desideri di chi si candida – stipendio, condizioni',
        'Esito suggerito e passo successivo',
      ],
      "Valuta solo in base alla posizione; non usare mai età, sesso, stato civile, origine, religione o salute. L'esito è un suggerimento: decide chi conduce il colloquio.",
    ),
    'one_on_one': PromptText(
      'responsabile diretto/a',
      'un verbale di colloquio individuale (1on1面談記録)',
      [
        'Punti principali – 2–3 frasi',
        'Che cosa è andato bene',
        'Difficoltà e supporto – tabella: Difficoltà | Supporto | Chi',
        'Obiettivi e sviluppo – tabella: Obiettivo | Primo passo | Scadenza',
        'Per la prossima volta',
      ],
      'Tono rispettoso; scrivi ciò che è stato detto, senza supporre sentimenti.',
    ),
    'training': PromptText(
      'responsabile della formazione',
      'un report di formazione (研修報告書)',
      [
        'Corso – tabella: Nome | Docente | Partecipanti | Obiettivo',
        'Contenuto – tabella: Parte | Punti chiave',
        'Domande e risposte – tabella: Domanda | Risposta',
        'Che cosa si è imparato e come applicarlo al lavoro',
        'Suggerimenti per il prossimo corso',
      ],
    ),
    'lecture': PromptText(
      'assistente alla didattica',
      'appunti della lezione per ripassare',
      [
        'La lezione in 3 frasi',
        'Concetti – tabella: Termine | Spiegazione | Esempio dato',
        "Schema della lezione – con l'orario",
        'Compiti e date di consegna',
        'Autoverifica – 5 domande con risposte',
      ],
      'Resta fedele a ciò che è stato insegnato; segna come "aggiunto" tutto ciò che aggiungi.',
    ),
    'health': PromptText(
      'assistente di segreteria medica',
      'una nota di visita in formato SOAP',
      [
        'S – Che cosa ha riferito il paziente',
        'O – Esame e misurazioni – tabella: Punto | Risultato',
        'A – Valutazione del professionista',
        'P – Piano – tabella: Farmaco o azione | Come | Controllo',
        'Indicazioni e domande in sospeso',
      ],
      'Non fare mai diagnosi e non aggiungere farmaci o dosi. Segnala con ⚠ un nome o una dose dubbi. Termina con: "Bozza, da confermare dal professionista".',
    ),
    'legal': PromptText(
      'assistente legale',
      'un riepilogo della consulenza legale',
      [
        'Questione posta – 2–3 frasi',
        'Fatti in ordine – tabella: Data | Fatto | Prova',
        'Consigli dati – tabella: Questione | Consiglio | Certezza',
        'Documenti mancanti',
        'Termini importanti e prossimi passi – tabella: Attività | Responsabile | Scadenza',
      ],
      'Scrivi solo ciò che è stato detto; non aggiungere mai una legge di tua iniziativa. Segna ogni legge citata come "da verificare".',
    ),
    'finance': PromptText(
      'analista finanziario/a',
      'un report finanziario e di budget',
      [
        'Conclusione – 2–3 frasi',
        'Cifre principali – tabella: Voce | Piano | Effettivo | Scostamento',
        'Motivi degli scostamenti',
        'Spese da approvare – tabella: Voce | Importo | Motivo | Quando',
        'Rischi di liquidità',
        _next,
      ],
      'Mantieni ogni cifra come è stata detta, con unità e periodo. Segna ciò che calcoli come "calcolato da"; segnala le cifre che non tornano.',
    ),
    'realestate': PromptText(
      'consulente immobiliare',
      'un report di consulenza e visita immobiliare',
      [
        'Esigenze del cliente – tabella: Zona | Tipo | Superficie | Budget | Quando',
        'Immobili visti – tabella: Indirizzo | Prezzo | Vantaggi | Svantaggi | Reazione del cliente',
        'Aspetti legali e finanziari da verificare',
        'Livello di interesse e motivi',
        _next,
      ],
    ),
    'event': PromptText(
      "membro della segreteria dell'evento",
      'un report di seminario o evento',
      [
        'Sintesi – 3–5 frasi',
        'Interventi – tabella: Relatore/trice | Tema | Messaggio principale',
        "Citazioni – parole esatte, con l'orario",
        'Domande e risposte – tabella: Domanda | Risposta',
        'Conclusioni e prossimi passi',
      ],
    ),
  },
);
