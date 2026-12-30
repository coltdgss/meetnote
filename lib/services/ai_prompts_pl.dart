import 'ai_prompt_texts.dart';

const _next = 'Kolejne kroki – tabela: Zadanie | Odpowiedzialność | Termin';
const _again = 'Fragmenty do ponownego odsłuchania – z czasem';

/// Report prompts in Polish (see ai_prompts.dart).
const plPrompts = PromptTexts(
  langLabel: 'Język raportu: ',
  pair: '{a}, z tym samym tekstem pod każdym akapitem w języku: {b}',
  meetingLang: 'główny język spotkania',
  pageA3: 'A3 poziomo, 1 strona',
  pageA4: 'A4 pionowo, 1–2 strony',
  stamp: '- W prawym górnym rogu trzy puste pola na podpis: Opracowanie (作成) | Sprawdzenie (確認) | Zatwierdzenie (承認).',
  mark: '- U dołu każdej strony, po lewej: "MeetNote · {site}" szarą czcionką 9 pt, z linkiem do {url}; numer strony po prawej. Znak wodny: słowo "MeetNote" w bardzo jasnej szarości, po przekątnej, za treścią.',
  ownRole: 'osoba prowadząca protokół spotkania',
  ownDoc: 'raport według mojego szablonu',
  frame: '''
Twoja rola: {role}. Na podstawie załączonej transkrypcji spotkania napisz {doc}. {langLine}

TREŚĆ (w tej kolejności; pomiń części bez treści)
{sections}

ZASADY
- Korzystaj tylko z tego, co jest w transkrypcji; jeśli czegoś brakuje, napisz "niejasne". Pochodzi z rozpoznawania mowy i może zawierać błędne słowa: miejsca wątpliwe oznacz ⚠ i czasem.
- Oddziel to, co postanowiono, to, co jest jeszcze omawiane, i to, co zalecasz.
- Krótkie zdania; dokładne liczby, nazwiska i daty.{rule}

FORMAT (japoński raport biznesowy)
- Utwórz plik PDF (Word, jeśli to niemożliwe): {page}, marginesy 2 cm, z numerami stron.
- U góry: tytuł raportu wyśrodkowany, 16 pt, pogrubiony; data po prawej; niżej ramka z dwiema kolumnami (szara etykieta | treść): spotkanie, data i godzina, uczestnicy, czas trwania.{stamp}
- Numerowane części, nagłówki 12 pt, pogrubione, na jasnoszarym tle; tekst 10,5 pt; jeden krój pisma.
- Tabele z cienkimi liniami na całą szerokość, pierwszy wiersz szary; nie dziel wiersza między strony.{mark}
- Jeśli nie możesz utworzyć pliku, odpowiedz na czacie w tym samym formacie.''',
  reports: {
    'exec': PromptText('asystent dyrekcji', 'raport dla dyrekcji', [
      'Główny wniosek – 2–3 zdania',
      'Decyzje potrzebne od dyrekcji – tabela: Sprawa | Sytuacja | Propozycja',
      'Co uzgodniono – punkty',
      'Ryzyka i sposób postępowania – numerowane, najważniejsze na początku',
      _next,
      _again,
    ]),
    'minutes': PromptText(
      'osoba prowadząca protokół spotkania',
      'protokół spotkania (議事録)',
      [
        'Cel i wynik – 2–3 zdania',
        'Treść według tematów – tabela: Temat | Główne myśli (kto) | Wynik',
        'Decyzje – tabela: Nr | Decyzja | Kto zdecydował',
        _next,
        'Sprawy otwarte i następne spotkanie – punkty',
      ],
    ),
    'tasks': PromptText(
      'koordynator zadań',
      'arkusz przydziału i śledzenia zadań',
      [
        'Przegląd – liczba zadań, najpilniejsze',
        'Arkusz zadań – tabela: Nr | Zadanie | Odpowiedzialność | Termin | Priorytet (wysoki/średni/niski) | Stan',
        'Zadania bez osoby odpowiedzialnej lub terminu – tabela: Zadanie | Czego brakuje | Sugestia',
        'Zależności – co trzeba skończyć najpierw',
      ],
    ),
    'daily': PromptText(
      'członek zespołu składający raport przełożonemu',
      'raport dzienny lub tygodniowy (日報・週報)',
      [
        'Najważniejsze – 2–3 zdania',
        'Wykonana praca – tabela: Praca | Wynik | Postęp',
        'Problemy i działania – tabela: Problem | Przyczyna | Działanie',
        'Plan na następny okres – tabela: Zadanie | Odpowiedzialność | Termin',
        'Wsparcie potrzebne od przełożonego',
      ],
    ),
    'horenso': PromptText(
      'członek zespołu w japońskiej firmie',
      'raport Ho-Ren-So (報告・連絡・相談)',
      [
        'Wniosek – 1–2 zdania',
        'Raport (報告) – tabela: Sprawa | Sytuacja | Wynik',
        'Informacja (連絡) – tabela: Informacja | Kto powinien wiedzieć | Kiedy',
        'Konsultacja (相談) – tabela: Kwestia | Opcje | Opinia autora | Odpowiedź potrzebna do',
      ],
    ),
    'ringi': PromptText(
      'osoba składająca wniosek o zatwierdzenie',
      'wniosek o zatwierdzenie (稟議書)',
      [
        'Przedmiot wniosku – tabela: Wniosek | Kwota | Okres | Dostawca',
        'Powód i cel',
        'Porównanie opcji – tabela: Opcja | Koszt | Zalety | Wady',
        'Oczekiwana korzyść – tylko podane liczby',
        'Ryzyka i zapobieganie – tabela: Ryzyko | Zapobieganie',
        'Czego brakuje przed złożeniem',
      ],
    ),
    'trip': PromptText(
      'osoba, która odbyła podróż służbową',
      'raport z podróży służbowej (出張報告書)',
      [
        'Podróż – tabela: Miejsce | Daty | Uczestnicy | Cel',
        'Główne wyniki – 2–3 zdania',
        'Wizyty – tabela: Organizacja, osoby | Treść | Wynik',
        'Spostrzeżenia i propozycje',
        _next,
      ],
    ),
    'logic': PromptText(
      'specjalista od analizy argumentacji',
      'analizę logiczną spotkania',
      [
        'Podsumowanie i ocena logiki – od 0 do 10, wyjaśniona w 2–4 zdaniach',
        'Główne argumenty – tabela: Kto | Twierdzenie | Dowody | Ocena (mocny/słaby/bez podstaw)',
        'Sprzeczności i błędy logiczne – tabela: Czas | Treść | Dlaczego',
        'Brakujące informacje i otwarte pytania',
        'Zalecenia – numerowane',
      ],
      'Do każdej uwagi podaj czas i krótki, dosłowny cytat.',
    ),
    'visit': PromptText(
      'przedstawiciel handlowy',
      'raport ze spotkania handlowego (商談報告書)',
      [
        'Wynik i szansa na umowę – wysoka/średnia/niska i dlaczego',
        'Klient – tabela: Firma | Osoby, stanowiska | Kto decyduje | Budżet | Na kiedy',
        'Potrzeby i problemy – tabela: Potrzeba | Co powiedział klient | Ważność',
        'Pytania, wątpliwości i odpowiedzi – tabela: Pytanie | Udzielona odpowiedź | Do uzupełnienia',
        'Wspomniani konkurenci',
        _next,
      ],
    ),
    'proposal': PromptText(
      'konsultant ds. rozwiązań',
      'ofertę dla klienta (提案書)',
      [
        'Jak rozumiemy Państwa potrzeby',
        'Proponowane rozwiązanie – tabela: Problem | Rozwiązanie | Korzyść',
        'Zakres i harmonogram – tabela: Etap | Treść | Czas',
        'Koszt – tabela: Pozycja | Kwota | Uwaga',
        'Kolejne kroki',
      ],
      'Ten dokument przeczyta klient: żadnych uwag wewnętrznych. Przy cenach lub zobowiązaniach, o których nikt nie wspomniał, napisz "do potwierdzenia".',
    ),
    'negotiation': PromptText(
      'negocjator umów',
      'raport z negocjacji umowy',
      [
        'Sytuacja ogólna – 2–3 zdania',
        'Porównanie warunków – tabela: Klauzula | Nasza strona | Druga strona | Stan (uzgodnione/otwarte/brak zgody)',
        'Ustępstwa – tabela: Strona | Ustępstwo | W zamian za',
        'Ryzyka do sprawdzenia przez prawnika lub przełożonego',
        'Plan na następną rundę',
      ],
      'Nigdy nie zapisuj uprzejmości ani mglistej obietnicy tak, jakby były ustaleniem.',
    ),
    'complaint': PromptText(
      'specjalista ds. obsługi klienta',
      'raport z reklamacji (クレーム報告書)',
      [
        'Dane – tabela: Klient | Produkt lub usługa | Data | Waga',
        'Co się stało – tabela: Czas | Zdarzenie',
        'Przyczyna – potwierdzona i możliwa',
        'Działania – tabela: Natychmiastowe | Trwałe | Odpowiedzialność | Termin',
        'Odpowiedź dla klienta',
      ],
      'Oddziel fakty od przypuszczeń; nie obwiniaj konkretnych osób.',
    ),
    'marketing': PromptText(
      'specjalista ds. marketingu',
      'raport ze spotkania marketingowego',
      [
        'Cel i wniosek – 2–3 zdania',
        'Obecne wyniki – tabela: Wskaźnik | Wykonanie | Cel',
        'Odbiorcy i przekaz – tabela: Odbiorcy | Potrzeba | Przekaz',
        'Plan – tabela: Kanał | Treść | Budżet | Odpowiedzialność | Termin',
        'Pomysły jeszcze nierozstrzygnięte',
      ],
    ),
    'partnership': PromptText(
      'specjalista ds. partnerstw',
      'raport z rozmów o współpracy',
      [
        'Wniosek – na ile obie strony są gotowe',
        'Strony – tabela: Organizacja | Osoby, stanowiska | Czego chcą',
        'Współpraca – tabela: Punkt | Co robi strona A | Co robi strona B | Stan',
        'Warunki i koszty',
        'Różnice, które trzeba jeszcze omówić',
        _next,
      ],
    ),
    'production': PromptText(
      'kierownik produkcji',
      'raport ze spotkania produkcyjnego (生産会議)',
      [
        'Sytuacja ogólna – 2–3 zdania',
        'Produkcja – tabela: Produkt, linia | Plan | Wykonanie | Różnica | Powód',
        'Problemy według QCDS – tabela: Jakość, koszt, dostawa, bezpieczeństwo | Problem | Środek zaradczy',
        'Zasoby (4M) – ludzie, maszyny, materiały, metoda',
        _next,
      ],
    ),
    'cause': PromptText(
      'inżynier jakości',
      'raport o przyczynie źródłowej i działaniach korygujących (なぜなぜ分析・是正処置)',
      [
        'Problem – tabela: Co | Gdzie | Kiedy | Ilość | Skutek',
        'Działania powstrzymujące',
        'Pięć razy dlaczego – tabela: Dlaczego 1–5 | Odpowiedź | Dowód',
        'Korekta i zapobieganie – tabela: Działanie | Odpowiedzialność | Termin | Sposób sprawdzenia',
        'Zastosowanie w innych miejscach (横展開)',
      ],
      'Łańcuch pytań korzysta tylko z tego, co powiedziano; każdy przypuszczalny krok oznacz jako "hipoteza".',
    ),
    'a3': PromptText(
      'specjalista od rozwiązywania problemów metodą Toyoty',
      'raport A3 z rozwiązywania problemu',
      [
        'Tło',
        'Obecna sytuacja – z liczbami',
        'Cel',
        'Analiza przyczyn',
        'Środki zaradcze – tabela: Przyczyna | Środek zaradczy',
        'Plan – tabela: Zadanie | Odpowiedzialność | Termin',
        'Wyniki i dalsze działania',
      ],
      'Wszystko na jednej poziomej stronie w dwóch kolumnach: części 1–4 po lewej, 5–7 po prawej.',
    ),
    'kaizen': PromptText(
      'lider zespołu usprawnień',
      'propozycję Kaizen (改善提案書)',
      [
        'Usprawnienie i oczekiwany efekt – 1–2 zdania',
        'Przed i po – tabela: Punkt | Przed (改善前) | Po (改善後)',
        'Efekt – tabela: Czas, koszt, jakość, bezpieczeństwo | Poprawa',
        'Koszt i warunki',
        _next,
      ],
    ),
    'safety': PromptText(
      'specjalista ds. BHP',
      'protokół ze spotkania BHP (KY・危険予知)',
      [
        'Praca i obszar',
        'Zagrożenia – tabela: Zagrożenie | Co może się stać | Poziom (wysoki/średni/niski) | Działanie | Odpowiedzialność',
        'Wypadki i zdarzenia potencjalnie wypadkowe (ヒヤリハット) – wspomniane na spotkaniu',
        'Cel działań na dziś – 1 zdanie',
        'Obecność – tabela: Imię i nazwisko | Podpis',
      ],
    ),
    'site': PromptText(
      'kierownik budowy',
      'protokół z narady na budowie (工事打合せ簿)',
      [
        'Budowa – tabela: Nazwa | Zakres robót | Obecne strony',
        'Postęp – tabela: Zakres robót | Plan | Wykonanie | Powód opóźnienia',
        'Prośby i odpowiedzi – tabela: Od kogo | Treść | Odpowiedź | Termin',
        'Zmiany projektowe i dodatkowe koszty',
        'Bezpieczeństwo i jakość',
        _next,
      ],
    ),
    'progress': PromptText(
      'kierownik projektu',
      'raport z postępu projektu (進捗報告書)',
      [
        'Stan ogólny – 🟢 zgodnie z planem, 🟡 uwaga, 🔴 opóźnienie; i dlaczego',
        'Postęp – tabela: Punkt | Plan | Wykonanie | Stan',
        'Problemy (課題) – tabela: Problem | Skutek | Działanie | Odpowiedzialność | Termin',
        'Ryzyka – tabela: Ryzyko | Prawdopodobieństwo | Zapobieganie',
        'Najbliższe kamienie milowe i potrzebne decyzje',
      ],
    ),
    'requirements': PromptText('analityk wymagań', 'dokument wymagań (要件定義書)', [
      'Cel i zakres – co obejmuje, a czego nie',
      'Użytkownicy i obecny proces',
      'Wymagania funkcjonalne – tabela: ID | Wymaganie | Kto tego potrzebuje | Priorytet (konieczne/pożądane/opcjonalne)',
      'Inne wymagania – szybkość, bezpieczeństwo, eksploatacja',
      'Ograniczenia i założenia',
      'Pytania do klienta – tabela: Pytanie | Dlaczego to ważne | Termin',
    ]),
    'incident': PromptText(
      'inżynier utrzymania systemów',
      'raport z awarii systemu (障害報告書)',
      [
        'Podsumowanie – tabela: Początek | Przywrócenie | Zasięg | Waga',
        'Przebieg – tabela: Czas | Zdarzenie | Kto się zajął',
        'Przyczyna bezpośrednia i źródłowa',
        'Działania – tabela: Tymczasowe | Stałe | Odpowiedzialność | Termin',
        'Informacja dla klientów i użytkowników',
      ],
    ),
    'interview': PromptText(
      'specjalista ds. rekrutacji',
      'arkusz oceny rozmowy kwalifikacyjnej (面接評価シート)',
      [
        'Kandydat lub kandydatka – tabela: Imię i nazwisko | Stanowisko | Doświadczenie | Dostępność od',
        'Ocena – tabela: Kryterium | Punkty 1–5 | Odpowiedź będąca podstawą',
        'Mocne strony i kwestie do dopytania',
        'Oczekiwania – wynagrodzenie, warunki',
        'Sugerowany wynik i następny krok',
      ],
      'Oceniaj tylko pod kątem stanowiska; nigdy nie uwzględniaj wieku, płci, stanu cywilnego, pochodzenia, religii ani zdrowia. Wynik jest sugestią: decyduje osoba prowadząca rozmowę.',
    ),
    'one_on_one': PromptText(
      'bezpośredni przełożony',
      'notatkę z rozmowy indywidualnej (1on1面談記録)',
      [
        'Główne punkty – 2–3 zdania',
        'Co poszło dobrze',
        'Trudności i wsparcie – tabela: Trudność | Wsparcie | Kto',
        'Cele i rozwój – tabela: Cel | Pierwszy krok | Termin',
        'Na następny raz',
      ],
      'Ton pełen szacunku; zapisz to, co powiedziano, bez domyślania się uczuć.',
    ),
    'training': PromptText(
      'koordynator szkoleń',
      'raport ze szkolenia (研修報告書)',
      [
        'Szkolenie – tabela: Nazwa | Prowadzenie | Uczestnicy | Cel',
        'Treść – tabela: Część | Najważniejsze punkty',
        'Pytania i odpowiedzi – tabela: Pytanie | Odpowiedź',
        'Czego się nauczono i jak zastosować to w pracy',
        'Sugestie na następne szkolenie',
      ],
    ),
    'lecture': PromptText(
      'asystent dydaktyczny',
      'notatki z wykładu do powtórki',
      [
        'Wykład w 3 zdaniach',
        'Pojęcia – tabela: Termin | Wyjaśnienie | Podany przykład',
        'Plan wykładu – z czasem',
        'Zadania i terminy oddania',
        'Sprawdź się – 5 pytań z odpowiedziami',
      ],
      'Trzymaj się tego, czego uczono; wszystko, co dodasz, oznacz jako "dodane".',
    ),
    'health': PromptText(
      'asystent medyczny',
      'notatkę z konsultacji w formacie SOAP',
      [
        'S – Co powiedział pacjent',
        'O – Badanie i pomiary – tabela: Punkt | Wynik',
        'A – Ocena osoby prowadzącej leczenie',
        'P – Plan – tabela: Lek lub działanie | Jak | Kontrola',
        'Zalecenia i pozostałe pytania',
      ],
      'Nigdy nie stawiaj diagnozy ani nie dodawaj leków lub dawek. Wątpliwą nazwę lub dawkę oznacz ⚠. Zakończ zdaniem: "Wersja robocza, wymaga potwierdzenia przez osobę prowadzącą leczenie".',
    ),
    'legal': PromptText(
      'asystent prawny',
      'podsumowanie konsultacji prawnej',
      [
        'Omawiana kwestia – 2–3 zdania',
        'Fakty po kolei – tabela: Data | Fakt | Dowód',
        'Udzielone porady – tabela: Kwestia | Porada | Pewność',
        'Brakujące dokumenty',
        'Ważne terminy i kolejne kroki – tabela: Zadanie | Odpowiedzialność | Termin',
      ],
      'Zapisz tylko to, co powiedziano; nigdy nie dodawaj przepisu od siebie. Każdy wspomniany przepis oznacz jako "do sprawdzenia".',
    ),
    'finance': PromptText(
      'analityk finansowy',
      'raport finansowy i budżetowy',
      [
        'Wniosek – 2–3 zdania',
        'Główne liczby – tabela: Pozycja | Plan | Wykonanie | Różnica',
        'Powody różnic',
        'Wydatki do zatwierdzenia – tabela: Pozycja | Kwota | Powód | Kiedy',
        'Ryzyka płynności',
        _next,
      ],
      'Zachowaj każdą liczbę tak, jak ją podano, z jednostką i okresem. To, co obliczasz, oznacz jako "obliczone z"; wskaż liczby, które się nie zgadzają.',
    ),
    'realestate': PromptText(
      'doradca ds. nieruchomości',
      'raport z doradztwa i oglądania nieruchomości',
      [
        'Potrzeby klienta – tabela: Okolica | Typ | Powierzchnia | Budżet | Kiedy',
        'Obejrzane nieruchomości – tabela: Adres | Cena | Zalety | Wady | Reakcja klienta',
        'Kwestie prawne i finansowe do sprawdzenia',
        'Poziom zainteresowania i powody',
        _next,
      ],
    ),
    'event': PromptText(
      'członek sekretariatu wydarzenia',
      'raport z seminarium lub wydarzenia',
      [
        'Podsumowanie – 3–5 zdań',
        'Wystąpienia – tabela: Kto występował | Temat | Główne przesłanie',
        'Cytaty – dokładne słowa, z czasem',
        'Pytania i odpowiedzi – tabela: Pytanie | Odpowiedź',
        'Wnioski i kolejne kroki',
      ],
    ),
  },
);
