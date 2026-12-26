import 'ai_prompt_texts.dart';

const _next = 'Nästa steg – tabell: Uppgift | Ansvarig | Senast';
const _again = 'Avsnitt att lyssna på igen – med tid';

/// Report prompts in Swedish (see ai_prompts.dart).
const svPrompts = PromptTexts(
  langLabel: 'Rapportens språk: ',
  pair: '{a}, med samma text under varje stycke på {b}',
  meetingLang: 'mötets huvudspråk',
  pageA3: 'A3 liggande, 1 sida',
  pageA4: 'A4 stående, 1–2 sidor',
  stamp: '- Längst upp till höger tre tomma signaturrutor: Upprättad (作成) | Granskad (確認) | Godkänd (承認).',
  mark: '- Längst ner på varje sida, till vänster: "MeetNote · {site}" i grått 9 pt, med länk till {url}; sidnummer till höger. Vattenstämpel: ordet "MeetNote" i mycket ljusgrått, diagonalt, bakom innehållet.',
  ownRole: 'sekreterare för mötet',
  ownDoc: 'en rapport enligt min mall',
  frame: '''
Du är {role}. Skriv {doc} utifrån den bifogade mötesutskriften. {langLine}

INNEHÅLL (i den här ordningen; hoppa över avsnitt utan innehåll)
{sections}

REGLER
- Använd bara det som finns i utskriften; om något saknas, skriv "oklart". Den kommer från taligenkänning och kan innehålla fel ord: markera det osäkra med ⚠ och tiden.
- Skilj på vad som är beslutat, vad som fortfarande diskuteras och vad du rekommenderar.
- Korta meningar; exakta siffror, namn och datum.{rule}

FORMAT (japansk affärsrapport)
- Skapa en PDF-fil (Word om det inte går): {page}, marginaler på 2 cm, med sidnummer.
- Överst: rapportens titel centrerad, 16 pt fetstil; datum till höger; därunder en ruta med två kolumner (grå etikett | innehåll): möte, datum och tid, deltagare, längd.{stamp}
- Numrerade avsnitt, rubriker 12 pt fetstil på ljusgrått; text 10,5 pt; ett enda typsnitt.
- Tabeller med tunna linjer över hela bredden, första raden grå; dela ingen rad mellan två sidor.{mark}
- Om du inte kan skapa en fil, svara i chatten med samma format.''',
  reports: {
    'exec': PromptText('ledningsassistent', 'en rapport till ledningen', [
      'Huvudslutsats – 2–3 meningar',
      'Beslut som ledningen behöver fatta – tabell: Fråga | Läge | Förslag',
      'Vad man kom överens om – punktlista',
      'Risker och hur de hanteras – numrerade, den viktigaste först',
      _next,
      _again,
    ]),
    'minutes': PromptText('sekreterare för mötet', 'mötesprotokollet (議事録)', [
      'Syfte och resultat – 2–3 meningar',
      'Innehåll per ämne – tabell: Ämne | Huvudtankar (vem) | Resultat',
      'Beslut – tabell: Nr | Beslut | Beslutat av',
      _next,
      'Öppna frågor och nästa möte – punktlista',
    ]),
    'tasks': PromptText(
      'samordnare av uppgifter',
      'en lista för att fördela och följa upp uppgifter',
      [
        'Översikt – antal uppgifter, den mest brådskande',
        'Uppgiftslista – tabell: Nr | Uppgift | Ansvarig | Senast | Prioritet (hög/medel/låg) | Status',
        'Uppgifter utan ansvarig eller slutdatum – tabell: Uppgift | Vad som saknas | Förslag',
        'Beroenden – vad som måste bli klart först',
      ],
    ),
    'daily': PromptText(
      'medarbetare som rapporterar till sin chef',
      'en dags- eller veckorapport (日報・週報)',
      [
        'Det viktigaste – 2–3 meningar',
        'Utfört arbete – tabell: Arbete | Resultat | Framsteg',
        'Problem och åtgärder – tabell: Problem | Orsak | Åtgärd',
        'Plan för nästa period – tabell: Uppgift | Ansvarig | Senast',
        'Stöd som behövs från chefen',
      ],
    ),
    'horenso': PromptText(
      'medarbetare i ett japanskt företag',
      'en Ho-Ren-So-rapport (報告・連絡・相談)',
      [
        'Slutsats – 1–2 meningar',
        'Rapport (報告) – tabell: Ärende | Läge | Resultat',
        'Information (連絡) – tabell: Information | Vem som behöver veta | När',
        'Samråd (相談) – tabell: Fråga | Alternativ | Rapportörens åsikt | Svar behövs senast',
      ],
    ),
    'ringi': PromptText(
      'den som begär godkännande',
      'en begäran om godkännande (稟議書)',
      [
        'Vad som begärs – tabell: Begäran | Belopp | Period | Leverantör',
        'Skäl och syfte',
        'Jämförelse av alternativ – tabell: Alternativ | Kostnad | Fördelar | Nackdelar',
        'Förväntad nytta – bara siffror som nämndes',
        'Risker och förebyggande – tabell: Risk | Förebyggande',
        'Vad som saknas innan den kan lämnas in',
      ],
    ),
    'trip': PromptText(
      'den som gjorde tjänsteresan',
      'en reserapport (出張報告書)',
      [
        'Resan – tabell: Resmål | Datum | Resenärer | Syfte',
        'Viktigaste resultat – 2–3 meningar',
        'Besök – tabell: Organisation, personer | Innehåll | Resultat',
        'Iakttagelser och förslag',
        _next,
      ],
    ),
    'logic': PromptText(
      'specialist på argumentationsanalys',
      'en logisk analys av mötet',
      [
        'Sammanfattning och logikpoäng – 0 till 10, förklarad i 2–4 meningar',
        'Huvudargument – tabell: Vem | Påstående | Belägg | Bedömning (starkt/svagt/utan stöd)',
        'Motsägelser och felslut – tabell: Tid | Innehåll | Varför',
        'Information som saknas och öppna frågor',
        'Rekommendationer – numrerade',
      ],
      'Ange tid och ett kort ordagrant citat vid varje anmärkning.',
    ),
    'visit': PromptText('säljare', 'en rapport från ett säljmöte (商談報告書)', [
      'Resultat och chans till affär – hög/medel/låg, och varför',
      'Kund – tabell: Företag | Personer, titlar | Vem som bestämmer | Budget | När det behövs',
      'Behov och problem – tabell: Behov | Vad kunden sade | Vikt',
      'Frågor, tveksamheter och svar – tabell: Fråga | Svar som gavs | Att komplettera',
      'Konkurrenter som nämndes',
      _next,
    ]),
    'proposal': PromptText(
      'lösningskonsult',
      'ett förslag till kunden (提案書)',
      [
        'Så förstår vi era behov',
        'Föreslagen lösning – tabell: Problem | Lösning | Nytta',
        'Omfattning och tidsplan – tabell: Fas | Innehåll | Tid',
        'Kostnad – tabell: Post | Belopp | Anmärkning',
        'Nästa steg',
      ],
      'Kunden kommer att läsa dokumentet: inga interna kommentarer. Skriv "ska bekräftas" för priser eller åtaganden som ingen har nämnt.',
    ),
    'negotiation': PromptText(
      'avtalsförhandlare',
      'en rapport från en avtalsförhandling',
      [
        'Allmänt läge – 2–3 meningar',
        'Jämförelse av villkor – tabell: Klausul | Vår sida | Andra sidan | Status (överens/öppet/oense)',
        'Eftergifter – tabell: Part | Eftergift | I utbyte mot',
        'Risker som en jurist eller chef bör granska',
        'Plan för nästa runda',
      ],
      'Skriv aldrig en artighetsfras eller ett vagt löfte som om det vore en överenskommelse.',
    ),
    'complaint': PromptText(
      'kundtjänstansvarig',
      'en klagomålsrapport (クレーム報告書)',
      [
        'Uppgifter – tabell: Kund | Produkt eller tjänst | Datum | Allvarlighetsgrad',
        'Vad som hände – tabell: Tid | Händelse',
        'Orsak – bekräftad och möjlig',
        'Åtgärder – tabell: Omedelbar | Varaktig | Ansvarig | Senast',
        'Svar till kunden',
      ],
      'Skilj fakta från antaganden; lägg inte skulden på enskilda personer.',
    ),
    'marketing': PromptText(
      'marknadsansvarig',
      'en rapport från marknadsföringsmötet',
      [
        'Mål och slutsats – 2–3 meningar',
        'Nuvarande resultat – tabell: Nyckeltal | Utfall | Mål',
        'Målgrupp och budskap – tabell: Målgrupp | Behov | Budskap',
        'Plan – tabell: Kanal | Innehåll | Budget | Ansvarig | Senast',
        'Idéer som inte är beslutade än',
      ],
    ),
    'partnership': PromptText(
      'partneransvarig',
      'en rapport från samtalen om samarbete',
      [
        'Slutsats – hur redo båda parter är',
        'Parter – tabell: Organisation | Personer, titlar | Vad de vill',
        'Samarbete – tabell: Punkt | Vad part A gör | Vad part B gör | Status',
        'Villkor och kostnader',
        'Skillnader som återstår att diskutera',
        _next,
      ],
    ),
    'production': PromptText(
      'produktionsansvarig',
      'en rapport från produktionsmötet (生産会議)',
      [
        'Allmänt läge – 2–3 meningar',
        'Produktion – tabell: Produkt, linje | Plan | Utfall | Skillnad | Orsak',
        'Problem enligt QCDS – tabell: Kvalitet, kostnad, leverans, säkerhet | Problem | Motåtgärd',
        'Resurser (4M) – människor, maskiner, material, metod',
        _next,
      ],
    ),
    'cause': PromptText(
      'kvalitetsingenjör',
      'en rapport om grundorsak och korrigerande åtgärder (なぜなぜ分析・是正処置)',
      [
        'Problem – tabell: Vad | Var | När | Antal | Påverkan',
        'Omedelbar begränsning',
        'Fem varför – tabell: Varför 1–5 | Svar | Belägg',
        'Rättelse och förebyggande – tabell: Åtgärd | Ansvarig | Senast | Hur det kontrolleras',
        'Tillämpning på andra ställen (横展開)',
      ],
      'Kedjan av varför bygger bara på det som sades; markera varje antaget steg som "hypotes".',
    ),
    'a3': PromptText(
      'problemlösare enligt Toyotas metod',
      'en A3-rapport för problemlösning',
      [
        'Bakgrund',
        'Nuläge – med siffror',
        'Mål',
        'Orsaksanalys',
        'Motåtgärder – tabell: Orsak | Motåtgärd',
        'Plan – tabell: Uppgift | Ansvarig | Senast',
        'Resultat och uppföljning',
      ],
      'Allt på en liggande sida med två kolumner: avsnitt 1–4 till vänster, 5–7 till höger.',
    ),
    'kaizen': PromptText(
      'ledare för förbättringsteamet',
      'ett Kaizen-förslag (改善提案書)',
      [
        'Förbättring och förväntad effekt – 1–2 meningar',
        'Före och efter – tabell: Punkt | Före (改善前) | Efter (改善後)',
        'Effekt – tabell: Tid, kostnad, kvalitet, säkerhet | Förbättring',
        'Kostnad och villkor',
        _next,
      ],
    ),
    'safety': PromptText(
      'skyddsansvarig',
      'ett protokoll från säkerhetsmötet (KY・危険予知)',
      [
        'Arbete och område',
        'Faror – tabell: Fara | Vad som kan hända | Nivå (hög/medel/låg) | Åtgärd | Ansvarig',
        'Olyckor och tillbud (ヒヤリハット) – som nämndes på mötet',
        'Dagens handlingsmål – 1 mening',
        'Närvaro – tabell: Namn | Underskrift',
      ],
    ),
    'site': PromptText(
      'platschef på bygget',
      'ett byggmötesprotokoll (工事打合せ簿)',
      [
        'Bygget – tabell: Namn | Arbetsmoment | Närvarande parter',
        'Framsteg – tabell: Arbetsmoment | Plan | Utfall | Orsak till försening',
        'Önskemål och svar – tabell: Från | Innehåll | Svar | Senast',
        'Konstruktionsändringar och extra kostnader',
        'Säkerhet och kvalitet',
        _next,
      ],
    ),
    'progress': PromptText(
      'projektledare',
      'en lägesrapport för projektet (進捗報告書)',
      [
        'Övergripande status – 🟢 enligt plan, 🟡 se upp, 🔴 försenat; och varför',
        'Framsteg – tabell: Punkt | Plan | Utfall | Status',
        'Problem (課題) – tabell: Problem | Påverkan | Åtgärd | Ansvarig | Senast',
        'Risker – tabell: Risk | Sannolikhet | Förebyggande',
        'Kommande milstolpar och beslut som behövs',
      ],
    ),
    'requirements': PromptText(
      'kravanalytiker',
      'en kravspecifikation (要件定義書)',
      [
        'Syfte och omfattning – vad som ingår och inte',
        'Användare och nuvarande process',
        'Funktionella krav – tabell: ID | Krav | Vem som behöver det | Prioritet (måste/bör/kan)',
        'Övriga krav – hastighet, säkerhet, drift',
        'Begränsningar och antaganden',
        'Frågor till kunden – tabell: Fråga | Varför den är viktig | Senast',
      ],
    ),
    'incident': PromptText(
      'drifttekniker',
      'en rapport om en systemincident (障害報告書)',
      [
        'Sammanfattning – tabell: Början | Återställt | Omfattning | Allvarlighetsgrad',
        'Tidslinje – tabell: Tid | Händelse | Hanterades av',
        'Direkt orsak och grundorsak',
        'Åtgärder – tabell: Tillfällig | Permanent | Ansvarig | Senast',
        'Information till kunder och användare',
      ],
    ),
    'interview': PromptText(
      'rekryterare',
      'ett bedömningsformulär för intervjun (面接評価シート)',
      [
        'Kandidat – tabell: Namn | Tjänst | Erfarenhet | Tillgänglig från',
        'Bedömning – tabell: Kriterium | Poäng 1–5 | Svar som den bygger på',
        'Styrkor och sådant att fråga vidare om',
        'Kandidatens önskemål – lön, villkor',
        'Föreslaget resultat och nästa steg',
      ],
      'Bedöm bara utifrån tjänsten; använd aldrig ålder, kön, civilstånd, ursprung, religion eller hälsa. Resultatet är ett förslag: intervjuaren bestämmer.',
    ),
    'one_on_one': PromptText(
      'närmaste chef',
      'en anteckning från ett enskilt samtal (1on1面談記録)',
      [
        'Huvudpunkter – 2–3 meningar',
        'Det som gick bra',
        'Svårigheter och stöd – tabell: Svårighet | Stöd | Vem',
        'Mål och utveckling – tabell: Mål | Första steget | Senast',
        'Till nästa gång',
      ],
      'Respektfull ton; skriv det som sades utan att gissa känslor.',
    ),
    'training': PromptText(
      'utbildningsansvarig',
      'en utbildningsrapport (研修報告書)',
      [
        'Utbildning – tabell: Namn | Kursledare | Deltagare | Syfte',
        'Innehåll – tabell: Del | Viktiga punkter',
        'Frågor och svar – tabell: Fråga | Svar',
        'Vad man lärde sig och hur det kan användas i arbetet',
        'Förslag till nästa utbildning',
      ],
    ),
    'lecture': PromptText(
      'lärarassistent',
      'föreläsningsanteckningar för repetition',
      [
        'Föreläsningen i 3 meningar',
        'Begrepp – tabell: Term | Förklaring | Exempel som gavs',
        'Föreläsningens upplägg – med tid',
        'Uppgifter och inlämningsdatum',
        'Testa dig själv – 5 frågor med svar',
      ],
      'Håll dig till det som lärdes ut; markera allt du lägger till som "tillagt".',
    ),
    'health': PromptText(
      'medicinsk sekreterare',
      'en besöksanteckning i SOAP-format',
      [
        'S – Vad patienten berättade',
        'O – Undersökning och mätningar – tabell: Punkt | Resultat',
        'A – Vårdpersonalens bedömning',
        'P – Plan – tabell: Läkemedel eller åtgärd | Hur | Uppföljning',
        'Instruktioner och kvarstående frågor',
      ],
      'Ställ aldrig en diagnos och lägg inte till läkemedel eller doser. Markera ett osäkert namn eller en osäker dos med ⚠. Avsluta med: "Utkast, ska bekräftas av vårdpersonalen".',
    ),
    'legal': PromptText(
      'juridisk assistent',
      'en sammanfattning av den juridiska rådgivningen',
      [
        'Frågan som togs upp – 2–3 meningar',
        'Fakta i ordning – tabell: Datum | Faktum | Bevis',
        'Råd som gavs – tabell: Fråga | Råd | Säkerhet',
        'Dokument som saknas',
        'Viktiga tidsfrister och nästa steg – tabell: Uppgift | Ansvarig | Senast',
      ],
      'Skriv bara det som sades; lägg aldrig till en lag på egen hand. Markera varje nämnd lag som "ska kontrolleras".',
    ),
    'finance': PromptText(
      'finansanalytiker',
      'en ekonomi- och budgetrapport',
      [
        'Slutsats – 2–3 meningar',
        'Viktiga siffror – tabell: Post | Plan | Utfall | Skillnad',
        'Orsaker till skillnaderna',
        'Utgifter att godkänna – tabell: Post | Belopp | Skäl | När',
        'Likviditetsrisker',
        _next,
      ],
      'Behåll varje siffra som den sades, med enhet och period. Markera det du räknar ut som "beräknat från"; peka ut siffror som inte stämmer.',
    ),
    'realestate': PromptText(
      'fastighetsmäklare',
      'en rapport om fastighetsrådgivning och visning',
      [
        'Kundens behov – tabell: Område | Typ | Yta | Budget | När',
        'Visade objekt – tabell: Adress | Pris | Fördelar | Nackdelar | Kundens reaktion',
        'Juridiska och ekonomiska punkter att kontrollera',
        'Grad av intresse och skäl',
        _next,
      ],
    ),
    'event': PromptText(
      'medlem i evenemangets sekretariat',
      'en rapport från ett seminarium eller evenemang',
      [
        'Sammanfattning – 3–5 meningar',
        'Föredrag – tabell: Talare | Tema | Huvudbudskap',
        'Citat – ordagrant, med tid',
        'Frågor och svar – tabell: Fråga | Svar',
        'Lärdomar och nästa steg',
      ],
    ),
  },
);
