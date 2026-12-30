import 'ai_prompt_texts.dart';

const _next = 'Volgende stappen – tabel: Taak | Verantwoordelijke | Deadline';
const _again = 'Fragmenten om opnieuw te beluisteren – met tijd';

/// Report prompts in Dutch (see ai_prompts.dart).
const nlPrompts = PromptTexts(
  langLabel: 'Taal van het verslag: ',
  pair: '{a}, met onder elke alinea dezelfde tekst in {b}',
  meetingLang: 'de hoofdtaal van de vergadering',
  pageA3: 'A3 liggend, 1 pagina',
  pageA4: "A4 staand, 1–2 pagina's",
  stamp: '- Rechtsboven drie lege tekenvakken: Opgesteld (作成) | Gecontroleerd (確認) | Goedgekeurd (承認).',
  mark: '- Onderaan elke pagina, links: "MeetNote · {site}" in grijs 9 pt, met een link naar {url}; paginanummer rechts. Watermerk: het woord "MeetNote" in heel lichtgrijs, diagonaal, achter de inhoud.',
  ownRole: 'notulist van de vergadering',
  ownDoc: 'een verslag volgens mijn sjabloon',
  frame: '''
Je bent {role}. Schrijf op basis van het bijgevoegde transcript van de vergadering {doc}. {langLine}

INHOUD (in deze volgorde; laat onderdelen zonder inhoud weg)
{sections}

REGELS
- Gebruik alleen wat in het transcript staat; ontbreekt er iets, schrijf dan "niet duidelijk". Het komt uit spraakherkenning en kan verkeerde woorden bevatten: markeer twijfelgevallen met ⚠ en de tijd.
- Houd uit elkaar wat besloten is, wat nog besproken wordt en wat jij aanbeveelt.
- Korte zinnen; cijfers, namen en datums exact.{rule}

OPMAAK (Japans zakelijk verslag)
- Maak een PDF-bestand (Word als dat niet kan): {page}, marges van 2 cm, met paginanummers.
- Bovenaan: titel van het verslag gecentreerd, 16 pt vet; datum rechts; daaronder een kader met twee kolommen (grijs label | inhoud): vergadering, datum en tijd, deelnemers, duur.{stamp}
- Genummerde onderdelen, koppen 12 pt vet op lichtgrijs; tekst 10,5 pt; één lettertype.
- Tabellen met dunne lijnen over de volle breedte, eerste rij grijs; breek geen rij af tussen twee pagina's.{mark}
- Kun je geen bestand maken, antwoord dan in de chat met dezelfde opmaak.''',
  reports: {
    'exec': PromptText('directieassistent', 'een verslag voor de directie', [
      'Belangrijkste conclusie – 2–3 zinnen',
      'Beslissingen die de directie moet nemen – tabel: Kwestie | Situatie | Voorstel',
      'Wat is afgesproken – opsomming',
      "Risico's en aanpak – genummerd, het belangrijkste eerst",
      _next,
      _again,
    ]),
    'minutes': PromptText(
      'notulist van de vergadering',
      'de notulen van de vergadering (議事録)',
      [
        'Doel en resultaat – 2–3 zinnen',
        'Inhoud per onderwerp – tabel: Onderwerp | Hoofdpunten (wie) | Resultaat',
        'Besluiten – tabel: Nr. | Besluit | Besloten door',
        _next,
        'Openstaande punten en volgende vergadering – opsomming',
      ],
    ),
    'tasks': PromptText(
      'taakcoördinator',
      'een overzicht om taken te verdelen en te volgen',
      [
        'Overzicht – aantal taken, de dringendste',
        'Takenlijst – tabel: Nr. | Taak | Verantwoordelijke | Deadline | Prioriteit (hoog/middel/laag) | Status',
        'Taken zonder verantwoordelijke of deadline – tabel: Taak | Wat ontbreekt | Suggestie',
        'Afhankelijkheden – wat eerst klaar moet zijn',
      ],
    ),
    'daily': PromptText(
      'teamlid dat aan een leidinggevende rapporteert',
      'een dag- of weekverslag (日報・週報)',
      [
        'Hoogtepunten – 2–3 zinnen',
        'Gedaan werk – tabel: Werk | Resultaat | Voortgang',
        'Problemen en maatregelen – tabel: Probleem | Oorzaak | Maatregel',
        'Plan voor de volgende periode – tabel: Taak | Verantwoordelijke | Deadline',
        'Benodigde hulp van de leidinggevende',
      ],
    ),
    'horenso': PromptText(
      'teamlid in een Japans bedrijf',
      'een Ho-Ren-So-verslag (報告・連絡・相談)',
      [
        'Conclusie – 1–2 zinnen',
        'Verslag (報告) – tabel: Onderwerp | Situatie | Resultaat',
        'Mededeling (連絡) – tabel: Informatie | Wie het moet weten | Wanneer',
        'Overleg (相談) – tabel: Kwestie | Opties | Mening van de opsteller | Antwoord nodig vóór',
      ],
    ),
    'ringi': PromptText(
      'de persoon die goedkeuring aanvraagt',
      'een goedkeuringsaanvraag (稟議書)',
      [
        'Wat wordt aangevraagd – tabel: Aanvraag | Bedrag | Periode | Leverancier',
        'Reden en doel',
        'Vergelijking van opties – tabel: Optie | Kosten | Voordelen | Nadelen',
        'Verwacht voordeel – alleen genoemde cijfers',
        "Risico's en preventie – tabel: Risico | Preventie",
        'Wat nog ontbreekt voordat de aanvraag kan worden ingediend',
      ],
    ),
    'trip': PromptText(
      'de persoon die de zakenreis heeft gemaakt',
      'een verslag van een zakenreis (出張報告書)',
      [
        'Reis – tabel: Bestemming | Data | Reizigers | Doel',
        'Belangrijkste resultaten – 2–3 zinnen',
        'Bezoeken – tabel: Organisatie, personen | Inhoud | Resultaat',
        'Observaties en voorstellen',
        _next,
      ],
    ),
    'logic': PromptText(
      'specialist in argumentatieanalyse',
      'een logische analyse van de vergadering',
      [
        'Samenvatting en logicascore – van 0 tot 10, uitgelegd in 2–4 zinnen',
        'Belangrijkste argumenten – tabel: Wie | Bewering | Bewijs | Beoordeling (sterk/zwak/niet onderbouwd)',
        'Tegenstrijdigheden en drogredenen – tabel: Tijd | Inhoud | Waarom',
        'Ontbrekende informatie en open vragen',
        'Aanbevelingen – genummerd',
      ],
      'Geef bij elke opmerking de tijd en een kort, letterlijk citaat.',
    ),
    'visit': PromptText(
      'accountmanager',
      'een verslag van een verkoopgesprek (商談報告書)',
      [
        'Resultaat en kans op een deal – hoog/middel/laag, en waarom',
        'Klant – tabel: Bedrijf | Personen, functies | Wie beslist | Budget | Wanneer nodig',
        'Behoeften en problemen – tabel: Behoefte | Wat de klant zei | Belang',
        'Vragen, twijfels en antwoorden – tabel: Vraag | Gegeven antwoord | Nog aan te vullen',
        'Genoemde concurrenten',
        _next,
      ],
    ),
    'proposal': PromptText(
      'oplossingsadviseur',
      'een voorstel voor de klant (提案書)',
      [
        'Hoe wij uw behoeften begrijpen',
        'Voorgestelde oplossing – tabel: Probleem | Oplossing | Voordeel',
        'Omvang en planning – tabel: Fase | Inhoud | Tijd',
        'Kosten – tabel: Post | Bedrag | Opmerking',
        'Volgende stappen',
      ],
      'De klant leest dit document: geen interne opmerkingen. Schrijf "nog te bevestigen" bij prijzen of toezeggingen die niemand heeft genoemd.',
    ),
    'negotiation': PromptText(
      'contractonderhandelaar',
      'een verslag van een contractonderhandeling',
      [
        'Algemene situatie – 2–3 zinnen',
        'Vergelijking van voorwaarden – tabel: Clausule | Onze kant | De andere kant | Status (akkoord/open/oneens)',
        'Concessies – tabel: Partij | Concessie | In ruil voor',
        "Risico's die een jurist of leidinggevende moet nakijken",
        'Plan voor de volgende ronde',
      ],
      'Schrijf een beleefdheid of vage belofte nooit op alsof het een afspraak is.',
    ),
    'complaint': PromptText(
      'medewerker klantenservice',
      'een klachtenverslag (クレーム報告書)',
      [
        'Gegevens – tabel: Klant | Product of dienst | Datum | Ernst',
        'Wat er gebeurde – tabel: Tijd | Gebeurtenis',
        'Oorzaak – bevestigd en mogelijk',
        'Maatregelen – tabel: Direct | Blijvend | Verantwoordelijke | Deadline',
        'Antwoord aan de klant',
      ],
      'Houd feiten en aannames gescheiden; geef geen personen de schuld.',
    ),
    'marketing': PromptText(
      'marketingmanager',
      'een verslag van de marketingvergadering',
      [
        'Doel en conclusie – 2–3 zinnen',
        'Huidige resultaten – tabel: Indicator | Werkelijk | Doel',
        'Doelgroep en boodschap – tabel: Doelgroep | Behoefte | Boodschap',
        'Plan – tabel: Kanaal | Inhoud | Budget | Verantwoordelijke | Deadline',
        'Ideeën waarover nog niet is besloten',
      ],
    ),
    'partnership': PromptText(
      'partnershipmanager',
      'een verslag van de gesprekken over samenwerking',
      [
        'Conclusie – hoe ver beide partijen zijn',
        'Partijen – tabel: Organisatie | Personen, functies | Wat zij willen',
        'Samenwerking – tabel: Punt | Wat partij A doet | Wat partij B doet | Status',
        'Voorwaarden en kosten',
        'Verschillen die nog besproken moeten worden',
        _next,
      ],
    ),
    'production': PromptText(
      'productiemanager',
      'een verslag van de productievergadering (生産会議)',
      [
        'Algemene situatie – 2–3 zinnen',
        'Productie – tabel: Product, lijn | Gepland | Werkelijk | Verschil | Reden',
        'Problemen volgens QCDS – tabel: Kwaliteit, kosten, levering, veiligheid | Probleem | Tegenmaatregel',
        'Middelen (4M) – mensen, machines, materialen, methode',
        _next,
      ],
    ),
    'cause': PromptText(
      'kwaliteitsingenieur',
      'een verslag over de grondoorzaak en corrigerende maatregelen (なぜなぜ分析・是正処置)',
      [
        'Probleem – tabel: Wat | Waar | Wanneer | Aantal | Gevolg',
        'Directe beheersing',
        'Vijf keer waarom – tabel: Waarom 1 tot 5 | Antwoord | Bewijs',
        'Correctie en preventie – tabel: Actie | Verantwoordelijke | Deadline | Hoe het wordt gecontroleerd',
        'Toepassing op andere plekken (横展開)',
      ],
      'De waarom-keten gebruikt alleen wat gezegd is; markeer elke veronderstelde stap als "hypothese".',
    ),
    'a3': PromptText(
      'probleemoplosser volgens de Toyota-methode',
      'een A3-verslag voor probleemoplossing',
      [
        'Achtergrond',
        'Huidige situatie – met cijfers',
        'Doel',
        'Oorzaakanalyse',
        'Tegenmaatregelen – tabel: Oorzaak | Tegenmaatregel',
        'Plan – tabel: Taak | Verantwoordelijke | Deadline',
        'Resultaten en opvolging',
      ],
      'Alles op één liggende pagina met twee kolommen: onderdelen 1–4 links, 5–7 rechts.',
    ),
    'kaizen': PromptText(
      'leider van het verbeterteam',
      'een Kaizen-voorstel (改善提案書)',
      [
        'Verbetering en verwacht effect – 1–2 zinnen',
        'Voor en na – tabel: Punt | Voor (改善前) | Na (改善後)',
        'Effect – tabel: Tijd, kosten, kwaliteit, veiligheid | Verbetering',
        'Kosten en voorwaarden',
        _next,
      ],
    ),
    'safety': PromptText(
      'veiligheidskundige',
      'notulen van het veiligheidsoverleg (KY・危険予知)',
      [
        'Werk en gebied',
        'Gevaren – tabel: Gevaar | Wat er kan gebeuren | Niveau (hoog/middel/laag) | Maatregel | Verantwoordelijke',
        'Ongevallen en bijna-ongevallen (ヒヤリハット) – genoemd in de vergadering',
        'Actiedoel van vandaag – 1 zin',
        'Aanwezigheid – tabel: Naam | Handtekening',
      ],
    ),
    'site': PromptText(
      'bouwplaatsleider',
      'notulen van het bouwoverleg (工事打合せ簿)',
      [
        'Project – tabel: Naam | Onderdeel | Aanwezige partijen',
        'Voortgang – tabel: Onderdeel | Gepland | Werkelijk | Reden van vertraging',
        'Verzoeken en antwoorden – tabel: Van | Inhoud | Antwoord | Deadline',
        'Ontwerpwijzigingen en extra kosten',
        'Veiligheid en kwaliteit',
        _next,
      ],
    ),
    'progress': PromptText(
      'projectmanager',
      'een voortgangsverslag van het project (進捗報告書)',
      [
        'Algemene status – 🟢 op schema, 🟡 let op, 🔴 vertraagd; en waarom',
        'Voortgang – tabel: Punt | Gepland | Werkelijk | Status',
        'Problemen (課題) – tabel: Probleem | Gevolg | Maatregel | Verantwoordelijke | Deadline',
        "Risico's – tabel: Risico | Kans | Preventie",
        'Volgende mijlpalen en benodigde besluiten',
      ],
    ),
    'requirements': PromptText(
      'requirementsanalist',
      'een document met eisen (要件定義書)',
      [
        'Doel en omvang – wat erbij hoort en wat niet',
        'Gebruikers en huidig proces',
        'Functionele eisen – tabel: ID | Eis | Wie het nodig heeft | Prioriteit (verplicht/wenselijk/optioneel)',
        'Overige eisen – snelheid, beveiliging, beheer',
        'Beperkingen en aannames',
        'Vragen aan de klant – tabel: Vraag | Waarom het belangrijk is | Deadline',
      ],
    ),
    'incident': PromptText(
      'systeembeheerder',
      'een verslag van een systeemincident (障害報告書)',
      [
        'Samenvatting – tabel: Begin | Herstel | Omvang | Ernst',
        'Tijdlijn – tabel: Tijd | Gebeurtenis | Afgehandeld door',
        'Directe oorzaak en grondoorzaak',
        'Maatregelen – tabel: Tijdelijk | Permanent | Verantwoordelijke | Deadline',
        'Bericht aan klanten en gebruikers',
      ],
    ),
    'interview': PromptText(
      'recruiter',
      'een beoordelingsformulier voor een sollicitatiegesprek (面接評価シート)',
      [
        'Kandidaat – tabel: Naam | Functie | Ervaring | Beschikbaar vanaf',
        'Beoordeling – tabel: Criterium | Score 1–5 | Antwoord waarop dit is gebaseerd',
        'Sterke punten en punten om naar te vragen',
        'Wensen van de kandidaat – salaris, voorwaarden',
        'Voorgesteld resultaat en volgende stap',
      ],
      'Beoordeel alleen op basis van de functie; gebruik nooit leeftijd, geslacht, burgerlijke staat, afkomst, geloof of gezondheid. Het resultaat is een suggestie: de interviewer beslist.',
    ),
    'one_on_one': PromptText(
      'direct leidinggevende',
      'een verslag van een een-op-eengesprek (1on1面談記録)',
      [
        'Hoofdpunten – 2–3 zinnen',
        'Wat goed ging',
        'Moeilijkheden en steun – tabel: Moeilijkheid | Steun | Wie',
        'Doelen en ontwikkeling – tabel: Doel | Eerste stap | Deadline',
        'Voor de volgende keer',
      ],
      'Respectvolle toon; schrijf op wat gezegd is, zonder gevoelens te veronderstellen.',
    ),
    'training': PromptText(
      'opleidingscoördinator',
      'een trainingsverslag (研修報告書)',
      [
        'Training – tabel: Naam | Trainer | Deelnemers | Doel',
        'Inhoud – tabel: Onderdeel | Kernpunten',
        'Vragen en antwoorden – tabel: Vraag | Antwoord',
        'Wat er is geleerd en hoe het op het werk toe te passen is',
        'Suggesties voor de volgende training',
      ],
    ),
    'lecture': PromptText(
      'onderwijsassistent',
      'collegeaantekeningen om te herhalen',
      [
        'Het college in 3 zinnen',
        'Begrippen – tabel: Term | Uitleg | Gegeven voorbeeld',
        'Opbouw van het college – met tijd',
        'Opdrachten en inleverdatums',
        'Zelftoets – 5 vragen met antwoorden',
      ],
      'Blijf trouw aan wat is onderwezen; markeer alles wat je toevoegt als "toegevoegd".',
    ),
    'health': PromptText(
      'medisch secretaresse of secretaris',
      'een consultverslag in SOAP-vorm',
      [
        'S – Wat de patiënt vertelde',
        'O – Onderzoek en metingen – tabel: Punt | Resultaat',
        'A – Beoordeling door de zorgverlener',
        'P – Plan – tabel: Medicijn of actie | Hoe | Controle',
        'Instructies en openstaande vragen',
      ],
      'Stel nooit een diagnose en voeg geen medicijnen of doseringen toe. Markeer een twijfelachtige naam of dosering met ⚠. Sluit af met: "Concept, te bevestigen door de zorgverlener".',
    ),
    'legal': PromptText(
      'juridisch medewerker',
      'een samenvatting van het juridisch advies',
      [
        'Voorgelegde vraag – 2–3 zinnen',
        'Feiten op volgorde – tabel: Datum | Feit | Bewijs',
        'Gegeven advies – tabel: Kwestie | Advies | Zekerheid',
        'Ontbrekende documenten',
        'Belangrijke termijnen en volgende stappen – tabel: Taak | Verantwoordelijke | Deadline',
      ],
      'Schrijf alleen op wat gezegd is; voeg nooit zelf een wet toe. Markeer elke genoemde wet als "te controleren".',
    ),
    'finance': PromptText(
      'financieel analist',
      'een financieel en budgetverslag',
      [
        'Conclusie – 2–3 zinnen',
        'Belangrijkste cijfers – tabel: Post | Gepland | Werkelijk | Verschil',
        'Redenen voor de verschillen',
        'Uitgaven die goedkeuring nodig hebben – tabel: Post | Bedrag | Reden | Wanneer',
        "Liquiditeitsrisico's",
        _next,
      ],
      'Neem elk cijfer over zoals het is gezegd, met eenheid en periode. Markeer wat je zelf berekent als "berekend uit"; wijs op cijfers die niet kloppen.',
    ),
    'realestate': PromptText(
      'makelaar',
      'een verslag van vastgoedadvies en bezichtiging',
      [
        'Wensen van de klant – tabel: Omgeving | Type | Oppervlakte | Budget | Wanneer',
        'Bekeken objecten – tabel: Adres | Prijs | Voordelen | Nadelen | Reactie van de klant',
        'Juridische en financiële punten om te controleren',
        'Mate van interesse en redenen',
        _next,
      ],
    ),
    'event': PromptText(
      'lid van het evenementensecretariaat',
      'een verslag van een seminar of evenement',
      [
        'Samenvatting – 3–5 zinnen',
        'Presentaties – tabel: Spreker | Thema | Hoofdboodschap',
        'Citaten – letterlijke woorden, met tijd',
        'Vragen en antwoorden – tabel: Vraag | Antwoord',
        'Lessen en volgende stappen',
      ],
    ),
  },
);
