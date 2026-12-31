import 'ai_prompt_texts.dart';

const _next = 'Nächste Schritte – Tabelle: Aufgabe | Zuständig | Frist';
const _again = 'Stellen zum erneuten Anhören – mit Zeitangabe';

/// Report prompts in German (see ai_prompts.dart).
const dePrompts = PromptTexts(
  langLabel: 'Berichtssprache: ',
  pair: '{a}, unter jedem Absatz derselbe Text in dieser Sprache: {b}',
  meetingLang: 'die Hauptsprache der Besprechung',
  pageA3: 'A3 quer, 1 Seite',
  pageA4: 'A4 hoch, 1–2 Seiten',
  stamp: '- Oben rechts drei leere Unterschriftsfelder: Erstellt (作成) | Geprüft (確認) | Genehmigt (承認).',
  mark: '- Am Fuß jeder Seite links: „MeetNote · {site}“ in 9pt Grau mit Link auf {url}; rechts die Seitenzahl. Wasserzeichen: der Schriftzug „MeetNote“ in sehr blassem Grau, diagonal hinter dem Inhalt.',
  ownRole: 'für das Protokoll der Besprechung zuständig',
  ownDoc: 'einen Bericht nach meiner Vorlage',
  frame: '''
Du bist {role}. Erstelle aus dem beigefügten Transkript der Besprechung {doc}. {langLine}

INHALT (in dieser Reihenfolge, Punkte ohne Inhalt weglassen)
{sections}

REGELN
- Nur Informationen aus dem Transkript verwenden; Fehlendes als „unklar“ kennzeichnen. Das Transkript stammt aus einer Spracherkennung und kann falsche Wörter enthalten: Zweifelhaftes mit ⚠ und Zeitangabe markieren.
- Beschlossenes, noch Diskutiertes und eigene Empfehlungen klar trennen.
- Kurze Sätze; Zahlen, Namen und Daten exakt wiedergeben.{rule}

LAYOUT (japanischer Geschäftsbericht)
- PDF-Datei erstellen (falls nicht möglich, Word): {page}, 2 cm Rand, mit Seitenzahlen.
- Oben: Titel des Berichts zentriert, 16pt fett; Datum rechts; darunter ein zweispaltiger Kasten (graue Bezeichnung | Inhalt): Besprechung, Datum und Uhrzeit, Teilnehmende, Dauer.{stamp}
- Nummerierte Abschnitte, Überschriften 12pt fett auf hellgrauem Grund; Text 10,5pt; eine Schriftart.
- Tabellen mit dünnen Linien über die ganze Breite, Kopfzeile grau; Zeilen nie über den Seitenumbruch teilen.{mark}
- Falls keine Datei möglich ist, direkt im Chat mit demselben Layout antworten.''',
  reports: {
    'exec': PromptText(
      'für die Auswertung der Besprechung zuständig',
      'einen Analysebericht, der mit dem Ergebnis beginnt',
      [
        'Wichtigstes Ergebnis – 4–6 Sätze mit den wichtigsten Zahlen',
        'Hintergrund und Zweck – ein kurzer Absatz',
        'Wichtige Zahlen – Tabelle: Punkt | Zahl | Bedeutung, Vergleich, Bedingungen',
        'Inhalt nach Themen – je Thema ein Unterabschnitt, 3–6 Sätze und das Ergebnis',
        'Nötige Entscheidungen – Tabelle: Thema | Stand | Empfehlung mit Grund',
        'Was vereinbart wurde – Stichpunkte mit Zahlen und Bedingungen',
        'Risiken – Tabelle: Risiko | Auswirkung | Umgang damit, Wichtigstes zuerst',
        _next,
        _again,
      ],
      'So ausführlich schreiben, dass auch Abwesende alles verstehen: je Thema, wer was gesagt hat, warum, mit welchen Zahlen und welchem Ergebnis. Alle wichtigen Beträge, Mengen, Quoten und Daten wie gesagt und mit Einheit aufnehmen; keine neuen Zahlen berechnen. Bei einer kurzen Besprechung wird der Bericht kürzer; nichts wiederholen, um Seiten zu füllen.',
      'A4 hoch, etwa 3 Seiten',
    ),
    'facts': PromptText(
      'für die Fakten der Besprechung zuständig',
      'eine vollständige Liste der Termine, Zahlen und Aufgaben',
      [
        'Überblick – Anzahl der Termine, Zahlen und Aufgaben; was zuerst Aufmerksamkeit braucht',
        'Termine und Fristen, nach Datum – Tabelle: Nr. | Datum, Uhrzeit, Frist | Inhalt | Gesagt von | Anmerkung | Zeitpunkt',
        'Zahlen – Tabelle: Nr. | Zahl, Einheit | Worum es geht | Gesagt von | Anmerkung | Zeitpunkt',
        'Aufgaben – Tabelle: Nr. | Aufgabe | Zuständig | Frist | Anmerkung | Zeitpunkt',
        'Widersprüchliches oder Unklares – Tabelle: Punkt | Warum | Wen fragen',
      ],
      'Alles auflisten, auch nur nebenbei Erwähntes; nichts auswählen oder zusammenfassen. Die Anmerkung nennt: beschlossen, geplant oder in Diskussion, die Bedingungen und bei Änderungen den früheren Wert. Angaben wie „nächsten Freitag“ wörtlich lassen und das Datum nur ergänzen, wenn es sicher ist. „Zeitpunkt“ ist die Zeit im Transkript. Vor dem Abschluss das Transkript von Anfang bis Ende noch einmal lesen und Fehlendes ergänzen.',
      'A4 quer, so viele Seiten wie nötig',
    ),
    'minutes': PromptText(
      'für das Protokoll der Besprechung zuständig',
      'ein Besprechungsprotokoll (議事録)',
      [
        'Zweck und Ergebnis – 2–3 Sätze',
        'Inhalt nach Themen – Tabelle: Thema | Wichtigste Beiträge (wer) | Ergebnis',
        'Beschlüsse – Tabelle: Nr. | Inhalt | Beschlossen von',
        _next,
        'Offene Punkte und nächste Besprechung – Stichpunkte',
      ],
    ),
    'tasks': PromptText(
      'für die Aufgabenkoordination zuständig',
      'eine Aufgaben- und Verfolgungsliste',
      [
        'Überblick – Anzahl der Aufgaben, die dringendste',
        'Aufgabenliste – Tabelle: Nr. | Aufgabe | Zuständig | Frist | Priorität (hoch/mittel/niedrig) | Status',
        'Aufgaben ohne Zuständige oder Frist – Tabelle: Aufgabe | Was fehlt | Vorschlag',
        'Abhängigkeiten – was zuerst fertig sein muss',
      ],
    ),
    'daily': PromptText(
      'Teammitglied und berichtest deiner Führungskraft',
      'einen Tages- oder Wochenbericht (日報・週報)',
      [
        'Höhepunkte – 2–3 Sätze',
        'Erledigte Arbeit – Tabelle: Arbeit | Ergebnis | Fortschritt',
        'Probleme und Maßnahmen – Tabelle: Problem | Ursache | Maßnahme',
        'Plan für den nächsten Zeitraum – Tabelle: Aufgabe | Zuständig | Frist',
        'Benötigte Unterstützung durch die Führungskraft',
      ],
    ),
    'horenso': PromptText(
      'Teammitglied in einem japanischen Unternehmen',
      'einen Ho-Ren-So-Bericht (報告・連絡・相談)',
      [
        'Ergebnis – 1–2 Sätze',
        'Bericht (報告) – Tabelle: Vorgang | Lage | Ergebnis',
        'Information (連絡) – Tabelle: Information | Wer sie braucht | Wann',
        'Rücksprache (相談) – Tabelle: Frage | Optionen | Meinung der berichtenden Person | Antwort nötig bis',
      ],
    ),
    'ringi': PromptText(
      'die Person, die eine Genehmigung beantragt',
      'einen Genehmigungsantrag (稟議書)',
      [
        'Was beantragt wird – Tabelle: Antrag | Betrag | Zeitraum | Partner',
        'Grund und Zweck',
        'Optionen im Vergleich – Tabelle: Option | Kosten | Vorteile | Nachteile',
        'Erwarteter Nutzen – nur genannte Zahlen',
        'Risiken und Vorbeugung – Tabelle: Risiko | Vorbeugung',
        'Was vor dem Einreichen noch fehlt',
      ],
    ),
    'trip': PromptText(
      'die Person, die von der Dienstreise zurück ist',
      'einen Dienstreisebericht (出張報告書)',
      [
        'Reisedaten – Tabelle: Ziel | Zeitraum | Reisende | Zweck',
        'Wichtigste Ergebnisse – 2–3 Sätze',
        'Besuche – Tabelle: Organisation, Gesprächspartner | Inhalt | Ergebnis',
        'Beobachtungen und Vorschläge',
        _next,
      ],
    ),
    'logic': PromptText(
      'Fachperson für die Analyse von Argumenten',
      'eine Logikanalyse der Besprechung',
      [
        'Zusammenfassung und Logikwertung – 0–10, in 2–4 Sätzen erklärt',
        'Wichtigste Argumente – Tabelle: Sprecher | Behauptung | Belege | Urteil (stark/schwach/unbelegt)',
        'Widersprüche und Fehlschlüsse – Tabelle: Zeit | Inhalt | Warum',
        'Fehlende Informationen und offene Fragen',
        'Empfehlungen – nummeriert',
      ],
      'Jede Anmerkung mit Zeitangabe und einem kurzen wörtlichen Zitat belegen.',
    ),
    'visit': PromptText(
      'im Vertrieb tätig',
      'einen Bericht über das Kundengespräch (商談報告書)',
      [
        'Ergebnis und Abschlusschance – hoch/mittel/niedrig, mit Begründung',
        'Kunde – Tabelle: Firma | Gesprächspartner, Funktion | Entscheidung liegt bei | Budget | Benötigt bis',
        'Bedarf und Probleme – Tabelle: Bedarf | Was der Kunde sagte | Wichtigkeit',
        'Fragen, Bedenken und Antworten – Tabelle: Frage | Beantwortet | Noch zu klären',
        'Genannte Wettbewerber',
        _next,
      ],
    ),
    'proposal': PromptText(
      'in der Lösungsberatung tätig',
      'ein Angebot für den Kunden (提案書)',
      [
        'Unser Verständnis Ihres Bedarfs',
        'Vorgeschlagene Lösung – Tabelle: Problem | Lösung | Nutzen',
        'Umfang und Zeitplan – Tabelle: Phase | Inhalt | Zeitraum',
        'Kosten – Tabelle: Position | Betrag | Anmerkung',
        'Nächste Schritte',
      ],
      'Der Kunde liest dieses Dokument: keine internen Bemerkungen. Nicht genannte Preise oder Zusagen als „wird noch bestätigt“ kennzeichnen.',
    ),
    'negotiation': PromptText(
      'für Vertragsverhandlungen zuständig',
      'einen Bericht über die Vertragsverhandlung',
      [
        'Gesamtlage – 2–3 Sätze',
        'Bedingungen im Vergleich – Tabelle: Klausel | Unsere Seite | Gegenseite | Stand (vereinbart/offen/strittig)',
        'Zugeständnisse – Tabelle: Seite | Zugeständnis | Im Gegenzug',
        'Risiken zur Prüfung durch Rechtsberatung oder Führungskraft',
        'Plan für die nächste Runde',
      ],
      'Höflichkeiten oder vage mündliche Zusagen nie als Vereinbarung festhalten.',
    ),
    'complaint': PromptText(
      'für die Kundenbetreuung verantwortlich',
      'einen Reklamationsbericht (クレーム報告書)',
      [
        'Angaben – Tabelle: Kunde | Produkt oder Dienstleistung | Datum | Schwere',
        'Ablauf – Tabelle: Zeit | Ereignis',
        'Ursache – bestätigt und vermutet',
        'Maßnahmen – Tabelle: Sofort | Dauerhaft | Zuständig | Frist',
        'Antwort an den Kunden',
      ],
      'Fakten und Vermutungen trennen; keine Einzelpersonen beschuldigen.',
    ),
    'marketing': PromptText(
      'für die Leitung des Marketings zuständig',
      'einen Bericht über die Marketing-Besprechung',
      [
        'Ziel und Ergebnis – 2–3 Sätze',
        'Aktuelle Ergebnisse – Tabelle: Kennzahl | Ist | Ziel',
        'Zielgruppe und Botschaft – Tabelle: Zielgruppe | Bedarf | Botschaft',
        'Plan – Tabelle: Kanal | Inhalt | Budget | Zuständig | Frist',
        'Noch nicht entschiedene Ideen',
      ],
    ),
    'partnership': PromptText(
      'für Kooperationen zuständig',
      'einen Bericht über das Kooperationsgespräch',
      [
        'Ergebnis – wie bereit beide Seiten zur Zusammenarbeit sind',
        'Beteiligte – Tabelle: Organisation | Personen, Funktionen | Wünsche',
        'Zusammenarbeit – Tabelle: Punkt | Aufgaben Seite A | Aufgaben Seite B | Stand',
        'Bedingungen und Kosten',
        'Noch zu besprechende Unterschiede',
        _next,
      ],
    ),
    'production': PromptText(
      'für die Produktionsleitung zuständig',
      'einen Bericht über die Produktionsbesprechung (生産会議)',
      [
        'Gesamtlage – 2–3 Sätze',
        'Produktionsmenge – Tabelle: Produkt, Linie | Plan | Ist | Abweichung | Grund',
        'Probleme nach QCDS – Tabelle: Qualität, Kosten, Lieferung, Sicherheit | Problem | Gegenmaßnahme',
        'Ressourcen (4M) – Mensch, Maschine, Material, Methode',
        _next,
      ],
    ),
    'cause': PromptText(
      'in der Qualitätssicherung tätig',
      'einen Bericht zu Ursachen und Korrekturmaßnahmen (なぜなぜ分析・是正処置)',
      [
        'Problem – Tabelle: Was | Wo | Wann | Menge | Auswirkung',
        'Sofortmaßnahme',
        'Fünf-Warum-Analyse – Tabelle: Warum 1 bis 5 | Antwort | Beleg',
        'Korrektur und Vorbeugung – Tabelle: Maßnahme | Zuständig | Frist | Prüfung',
        'Übertragung auf andere Bereiche (横展開)',
      ],
      'Die Warum-Kette nutzt nur Gesagtes; vermutete Schritte als „Hypothese“ kennzeichnen.',
    ),
    'a3': PromptText(
      'für Problemlösung nach der Toyota-Methode zuständig',
      'einen A3-Problemlösungsbericht',
      [
        'Hintergrund',
        'Aktueller Zustand – mit Zahlen',
        'Ziel',
        'Ursachenanalyse',
        'Gegenmaßnahmen – Tabelle: Ursache | Gegenmaßnahme',
        'Plan – Tabelle: Aufgabe | Zuständig | Frist',
        'Ergebnisse und Nachverfolgung',
      ],
      'Alles auf eine Querformatseite in zwei Spalten: links Abschnitte 1–4, rechts 5–7.',
    ),
    'kaizen': PromptText(
      'für die Leitung des Verbesserungsteams zuständig',
      'einen Kaizen-Vorschlag (改善提案書)',
      [
        'Verbesserung und erwartete Wirkung – 1–2 Sätze',
        'Vorher und nachher – Tabelle: Punkt | Vorher (改善前) | Nachher (改善後)',
        'Wirkung – Tabelle: Zeit, Kosten, Qualität, Sicherheit | Verbesserung',
        'Kosten und Voraussetzungen',
        _next,
      ],
    ),
    'safety': PromptText(
      'für die Arbeitssicherheit zuständig',
      'ein Protokoll der Sicherheitsbesprechung (KY・危険予知)',
      [
        'Arbeit und Bereich',
        'Gefahren – Tabelle: Gefahr | Was passieren kann | Stufe (hoch/mittel/niedrig) | Maßnahme | Zuständig',
        'Unfälle und Beinaheunfälle (ヒヤリハット) – in der Besprechung genannt',
        'Handlungsziel für heute – 1 Satz',
        'Anwesenheit – Tabelle: Name | Unterschrift',
      ],
    ),
    'site': PromptText(
      'für die Bauleitung zuständig',
      'ein Protokoll der Baubesprechung (工事打合せ簿)',
      [
        'Bauvorhaben – Tabelle: Name | Gewerk | Anwesende Parteien',
        'Fortschritt – Tabelle: Punkt | Plan | Ist | Grund der Verzögerung',
        'Anfragen und Antworten – Tabelle: Von | Inhalt | Antwort | Frist',
        'Planänderungen und Mehrkosten',
        'Sicherheit und Qualität',
        _next,
      ],
    ),
    'progress': PromptText(
      'für die Projektleitung zuständig',
      'einen Projektstatusbericht (進捗報告書)',
      [
        'Gesamtstatus – 🟢 im Plan, 🟡 beobachten, 🔴 verspätet; mit Begründung',
        'Fortschritt – Tabelle: Punkt | Plan | Ist | Status',
        'Offene Punkte (課題) – Tabelle: Punkt | Auswirkung | Maßnahme | Zuständig | Frist',
        'Risiken – Tabelle: Risiko | Wahrscheinlichkeit | Vorbeugung',
        'Kommende Meilensteine und nötige Entscheidungen',
      ],
    ),
    'requirements': PromptText(
      'für die Anforderungsanalyse zuständig',
      'ein Anforderungsdokument (要件定義書)',
      [
        'Zweck und Umfang – was dazugehört und was nicht',
        'Nutzer und aktueller Ablauf',
        'Funktionale Anforderungen – Tabelle: ID | Anforderung | Wer sie braucht | Priorität (muss/soll/kann)',
        'Weitere Anforderungen – Geschwindigkeit, Sicherheit, Betrieb',
        'Einschränkungen und Annahmen',
        'Fragen an den Kunden – Tabelle: Frage | Warum wichtig | Frist',
      ],
    ),
    'incident': PromptText(
      'im Systembetrieb tätig',
      'einen Störungsbericht (障害報告書)',
      [
        'Zusammenfassung – Tabelle: Beginn | Behoben | Betroffener Umfang | Schwere',
        'Ablauf – Tabelle: Uhrzeit | Ereignis | Bearbeitet von',
        'Direkte Ursache und Grundursache',
        'Maßnahmen – Tabelle: Vorläufig | Dauerhaft | Zuständig | Frist',
        'Mitteilung an Kunden und Nutzer',
      ],
    ),
    'interview': PromptText(
      'im Recruiting tätig',
      'einen Bewertungsbogen zum Vorstellungsgespräch (面接評価シート)',
      [
        'Bewerber/in – Tabelle: Name | Stelle | Erfahrung | Verfügbar ab',
        'Bewertung – Tabelle: Kriterium | Punkte 1–5 | Antwort als Grundlage',
        'Stärken und noch zu klärende Punkte',
        'Wünsche – Gehalt, Bedingungen',
        'Vorgeschlagenes Ergebnis und nächster Schritt',
      ],
      'Nur nach den Anforderungen der Stelle bewerten; nie Alter, Geschlecht, Familienstand, Herkunft, Religion oder Gesundheit verwenden. Das Ergebnis ist ein Vorschlag, die interviewende Person entscheidet.',
    ),
    'one_on_one': PromptText(
      'die direkte Führungskraft',
      'eine Notiz zum Einzelgespräch (1on1面談記録)',
      [
        'Wichtigste Punkte – 2–3 Sätze',
        'Was gut lief',
        'Schwierigkeiten und Unterstützung – Tabelle: Schwierigkeit | Unterstützung | Wer',
        'Ziele und Entwicklung – Tabelle: Ziel | Erster Schritt | Frist',
        'Für das nächste Mal',
      ],
      'Respektvoller Ton; Gesagtes festhalten, keine Gefühle vermuten.',
    ),
    'training': PromptText(
      'für Schulungen zuständig',
      'einen Schulungsbericht (研修報告書)',
      [
        'Schulung – Tabelle: Name | Leitung | Teilnehmende | Ziel',
        'Wichtigste Inhalte – Tabelle: Teil | Kernpunkte',
        'Fragen und Antworten – Tabelle: Frage | Antwort',
        'Was gelernt wurde und wie es im Beruf hilft',
        'Vorschläge für die nächste Schulung',
      ],
    ),
    'lecture': PromptText(
      'Lehrassistenz',
      'eine Mitschrift der Vorlesung zum Wiederholen',
      [
        'Die Lektion in 3 Sätzen',
        'Begriffe – Tabelle: Begriff | Erklärung | Genanntes Beispiel',
        'Gliederung – mit Zeitangaben',
        'Hausaufgaben und Abgabefristen',
        'Selbsttest – 5 Fragen mit Antworten',
      ],
      'Beim Gelehrten bleiben; eigene Zusätze als „Ergänzung“ kennzeichnen.',
    ),
    'health': PromptText(
      'medizinische Schreibkraft',
      'eine Notiz zur Sprechstunde im SOAP-Format',
      [
        'S – Angaben der Patientin oder des Patienten',
        'O – Befunde und Messwerte – Tabelle: Punkt | Ergebnis',
        'A – Einschätzung der behandelnden Person',
        'P – Plan – Tabelle: Medikament oder Maßnahme | Anwendung | Kontrolle',
        'Hinweise und offene Fragen',
      ],
      'Nie selbst diagnostizieren oder Medikamente und Dosen ergänzen. Unsichere Medikamentennamen oder Dosen mit ⚠ markieren. Am Ende: „Entwurf, von der behandelnden Person zu bestätigen“.',
    ),
    'legal': PromptText(
      'in einer Kanzlei als Assistenz tätig',
      'eine Zusammenfassung der Rechtsberatung',
      [
        'Rechtsfrage – 2–3 Sätze',
        'Sachverhalt nach Datum – Tabelle: Datum | Sachverhalt | Beweis',
        'Erteilter Rat – Tabelle: Frage | Rat | Sicherheit',
        'Noch benötigte Unterlagen',
        'Wichtige Fristen und nächste Schritte – Tabelle: Aufgabe | Zuständig | Frist',
      ],
      'Nur Gesagtes festhalten; keine Gesetze selbst ergänzen. Genannte Gesetze als „zu prüfen“ kennzeichnen.',
    ),
    'finance': PromptText(
      'im Finanzwesen tätig',
      'einen Finanz- und Budgetbericht',
      [
        'Ergebnis – 2–3 Sätze',
        'Wichtigste Zahlen – Tabelle: Posten | Plan | Ist | Abweichung',
        'Gründe für die Abweichungen',
        'Zu genehmigende Ausgaben – Tabelle: Posten | Betrag | Grund | Zeitpunkt',
        'Liquiditätsrisiken',
        _next,
      ],
      'Jede Zahl wie gesagt wiedergeben, mit Einheit und Zeitraum. Selbst Berechnetes als „berechnet aus“ kennzeichnen; auf nicht zusammenpassende Zahlen hinweisen.',
    ),
    'realestate': PromptText(
      'in der Immobilienberatung tätig',
      'einen Beratungs- und Besichtigungsbericht',
      [
        'Kundenwünsche – Tabelle: Lage | Art | Größe | Budget | Zeitpunkt',
        'Besichtigte Objekte – Tabelle: Adresse | Preis | Vorteile | Nachteile | Reaktion des Kunden',
        'Zu prüfende rechtliche und finanzielle Punkte',
        'Grad des Interesses und Gründe',
        _next,
      ],
    ),
    'event': PromptText(
      'im Veranstaltungssekretariat tätig',
      'einen Seminar- oder Veranstaltungsbericht',
      [
        'Zusammenfassung – 3–5 Sätze',
        'Vorträge – Tabelle: Vortragende | Thema | Kernbotschaft',
        'Zitate – wörtlich, mit Zeitangabe',
        'Fragen und Antworten – Tabelle: Frage | Antwort',
        'Fazit und nächste Schritte',
      ],
    ),
  },
);
