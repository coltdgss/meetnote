/// Short passages a person reads aloud when recording a voice sample.
///
/// Each takes about 15–20 seconds at a natural pace. They mix numbers,
/// names, questions and long vowels so the sample covers more of the
/// speaker's voice than a single greeting does. The language is chosen in
/// the recording dialog, separately from the interface language, because
/// people often read in the language they speak in meetings.
const Map<String, List<String>> voiceScripts = {
  'vi': [
    'Xin chào, tôi tên là … Hôm nay chúng ta sẽ trao đổi về tiến độ dự án, '
        'ngân sách và kế hoạch tháng tới. Tôi sẽ trình bày ngắn gọn, '
        'sau đó mọi người cùng góp ý.',
    'Theo báo cáo quý ba, doanh thu tăng khoảng mười hai phần trăm, '
        'nhưng chi phí vận chuyển cũng tăng. Chúng ta cần tìm cách tiết kiệm '
        'mà vẫn giữ được chất lượng dịch vụ cho khách hàng.',
    'Anh chị có câu hỏi gì không ạ? Nếu chưa rõ chỗ nào, cứ hỏi thẳng. '
        'Tôi muốn chốt lại ba việc chính: ai phụ trách, làm đến khi nào, '
        'và cần hỗ trợ gì từ phía công ty.',
    'Sáng thứ hai tuần sau, lúc chín giờ, đội kỹ thuật sẽ họp với đối tác '
        'Nhật Bản ở Hà Nội. Nhờ mọi người chuẩn bị tài liệu, số liệu '
        'và gửi trước cho tôi trước chiều thứ sáu.',
  ],
  'ja': [
    'こんにちは、…と申します。本日はプロジェクトの進捗、予算、来月の計画について'
        '話し合います。まず私から簡単に説明し、その後皆さんのご意見をお聞きします。',
    '第三四半期の報告によると、売上は約十二パーセント増えましたが、'
        '輸送費も上がっています。サービスの品質を保ちながら、'
        'コストを下げる方法を考える必要があります。',
    '何かご質問はありますか。分かりにくいところがあれば、遠慮なく聞いてください。'
        '最後に、担当者、締め切り、必要なサポートの三点を確認したいと思います。',
    '来週の月曜日、朝九時から、技術チームがハノイでベトナムのパートナーと'
        '打ち合わせをします。資料とデータは金曜日の午後までに送ってください。',
  ],
  'en': [
    "Hello, my name is … Today we will discuss the project's progress, the "
        "budget and next month's plan. I will give a short overview, and then "
        'everyone can share their thoughts.',
    'According to the third quarter report, revenue grew by about twelve '
        'percent, but shipping costs went up too. We need to find ways to save '
        'money while keeping the quality of our service.',
    'Does anyone have any questions? If something is unclear, please just '
        'ask. Finally, I would like to confirm three things: who is in charge, '
        'the deadline, and what support we need.',
  ],
  'ko': [
    '안녕하세요, 저는 …입니다. 오늘은 프로젝트 진행 상황, 예산, 다음 달 계획에 대해 '
        '이야기하겠습니다. 제가 먼저 간단히 설명하고, 그다음에 여러분의 의견을 듣겠습니다.',
    '3분기 보고서에 따르면 매출은 약 12퍼센트 늘었지만 운송비도 올랐습니다. '
        '서비스 품질을 유지하면서 비용을 줄일 방법을 찾아야 합니다.',
    '질문 있으신가요? 이해가 안 되는 부분이 있으면 편하게 물어보세요. '
        '마지막으로 담당자, 마감일, 필요한 지원 세 가지를 확인하고 싶습니다.',
  ],
  'zh': [
    '大家好，我是…。今天我們要討論專案進度、預算和下個月的計畫。'
        '我先簡單說明，然後請大家提供意見。',
    '根據第三季的報告，營收成長了大約百分之十二，但運輸成本也上升了。'
        '我們需要在維持服務品質的同時，想辦法降低成本。',
    '大家有什麼問題嗎？如果有不清楚的地方，請直接提出來。'
        '最後，我想確認三件事：誰負責、截止日期，以及需要哪些支援。',
  ],
  'de': [
    'Hallo, mein Name ist … Heute sprechen wir über den Projektfortschritt, '
        'das Budget und den Plan für den nächsten Monat. Ich gebe einen kurzen '
        'Überblick, danach können alle ihre Gedanken teilen.',
    'Laut dem Bericht zum dritten Quartal ist der Umsatz um etwa zwölf Prozent '
        'gestiegen, aber auch die Versandkosten sind höher. Wir müssen Wege finden, '
        'Geld zu sparen und trotzdem die Qualität unseres Service zu halten.',
    'Gibt es Fragen? Wenn etwas unklar ist, fragt einfach nach. Zum Schluss '
        'möchte ich drei Dinge festhalten: wer verantwortlich ist, die Frist und '
        'welche Unterstützung wir brauchen.',
  ],
  'es': [
    'Hola, me llamo … Hoy vamos a hablar del avance del proyecto, el presupuesto '
        'y el plan del próximo mes. Haré un breve resumen y después todos pueden '
        'compartir sus ideas.',
    'Según el informe del tercer trimestre, los ingresos crecieron alrededor de un '
        'doce por ciento, pero los costes de envío también subieron. Tenemos que '
        'ahorrar dinero sin perder la calidad del servicio.',
    '¿Alguien tiene preguntas? Si algo no está claro, pregunten sin problema. '
        'Por último, quiero confirmar tres cosas: quién es el responsable, la fecha '
        'límite y qué apoyo necesitamos.',
  ],
  'pt': [
    'Olá, meu nome é … Hoje vamos falar sobre o andamento do projeto, o orçamento '
        'e o plano do próximo mês. Vou fazer um resumo rápido e depois todos podem '
        'dar sua opinião.',
    'Segundo o relatório do terceiro trimestre, a receita cresceu cerca de doze '
        'por cento, mas os custos de frete também subiram. Precisamos economizar '
        'sem perder a qualidade do nosso serviço.',
    'Alguém tem alguma pergunta? Se algo não estiver claro, é só perguntar. '
        'Por fim, quero confirmar três coisas: quem é o responsável, o prazo e de '
        'que apoio precisamos.',
  ],
  'fr': [
    "Bonjour, je m'appelle … Aujourd'hui, nous allons parler de "
        "l'avancement du projet, du budget et du plan du mois prochain. Je "
        'ferai un bref résumé, puis chacun pourra donner son avis.',
    "Selon le rapport du troisième trimestre, le chiffre d'affaires a "
        "augmenté d'environ douze pour cent, mais les frais de livraison "
        'aussi. Nous devons faire des économies tout en gardant la qualité de '
        'notre service.',
    "Avez-vous des questions ? Si quelque chose n'est pas clair, n'hésitez "
        'pas à demander. Pour finir, je veux confirmer trois choses : qui est '
        "responsable, la date limite et l'aide dont nous avons besoin.",
  ],
  'it': [
    "Buongiorno, mi chiamo … Oggi parleremo dell'avanzamento del progetto, "
        'del budget e del piano per il mese prossimo. Farò un breve riassunto, '
        'poi ognuno potrà dire la sua.',
    'Secondo il report del terzo trimestre, i ricavi sono cresciuti di '
        'circa il dodici per cento, ma sono aumentati anche i costi di '
        'spedizione. Dobbiamo risparmiare senza perdere la qualità del nostro '
        'servizio.',
    'Ci sono domande? Se qualcosa non è chiaro, chiedete pure. Infine '
        'vorrei confermare tre cose: chi è responsabile, la scadenza e di '
        'quale supporto abbiamo bisogno.',
  ],
  'id': [
    'Halo, nama saya … Hari ini kita akan membahas kemajuan proyek, '
        'anggaran, dan rencana bulan depan. Saya akan menjelaskan secara '
        'singkat, lalu semua orang boleh menyampaikan pendapat.',
    'Menurut laporan kuartal ketiga, pendapatan naik sekitar dua belas '
        'persen, tetapi biaya pengiriman juga naik. Kita perlu berhemat sambil '
        'tetap menjaga mutu layanan kepada pelanggan.',
    'Apakah ada pertanyaan? Jika ada yang belum jelas, silakan langsung '
        'bertanya. Terakhir, saya ingin memastikan tiga hal: siapa penanggung '
        'jawabnya, kapan tenggatnya, dan dukungan apa yang kita perlukan.',
  ],
  'nl': [
    'Hallo, mijn naam is … Vandaag bespreken we de voortgang van het '
        'project, het budget en het plan voor volgende maand. Ik geef een kort '
        'overzicht en daarna kan iedereen reageren.',
    'Volgens het verslag van het derde kwartaal is de omzet met ongeveer '
        'twaalf procent gestegen, maar de verzendkosten ook. We moeten '
        'besparen en toch de kwaliteit van onze service behouden.',
    'Zijn er vragen? Als iets niet duidelijk is, vraag het gerust. Tot '
        'slot wil ik drie dingen vastleggen: wie verantwoordelijk is, de '
        'deadline en welke hulp we nodig hebben.',
  ],
  'pl': [
    'Dzień dobry, nazywam się … Dzisiaj porozmawiamy o postępach projektu, '
        'budżecie i planie na przyszły miesiąc. Najpierw krótko podsumuję, a '
        'potem każdy może podzielić się opinią.',
    'Według raportu za trzeci kwartał przychody wzrosły o około dwanaście '
        'procent, ale koszty wysyłki też są wyższe. Musimy oszczędzać, '
        'zachowując jakość obsługi klientów.',
    'Czy są jakieś pytania? Jeśli coś jest niejasne, proszę śmiało pytać. '
        'Na koniec chcę potwierdzić trzy rzeczy: kto jest odpowiedzialny, jaki '
        'jest termin i jakiego wsparcia potrzebujemy.',
  ],
  'tr': [
    'Merhaba, benim adım … Bugün projenin ilerlemesini, bütçeyi ve gelecek '
        'ayın planını konuşacağız. Önce kısa bir özet yapacağım, sonra herkes '
        'görüşünü paylaşabilir.',
    'Üçüncü çeyrek raporuna göre gelirler yaklaşık yüzde on iki arttı, '
        'ancak nakliye maliyetleri de yükseldi. Hizmet kalitesini korurken '
        'tasarruf etmenin yollarını bulmalıyız.',
    'Sorusu olan var mı? Net olmayan bir şey varsa çekinmeden sorun. Son '
        'olarak üç şeyi kesinleştirmek istiyorum: kim sorumlu, son tarih ne ve '
        'hangi desteğe ihtiyacımız var.',
  ],
  'sv': [
    'Hej, jag heter … I dag ska vi prata om hur projektet går, budgeten '
        'och planen för nästa månad. Jag gör en kort genomgång och sedan får '
        'alla säga vad de tycker.',
    'Enligt rapporten för tredje kvartalet ökade intäkterna med ungefär '
        'tolv procent, men fraktkostnaderna har också stigit. Vi behöver spara '
        'pengar och ändå behålla kvaliteten på vår service.',
    'Finns det några frågor? Om något är oklart är det bara att fråga. '
        'Till sist vill jag bekräfta tre saker: vem som är ansvarig, när det '
        'ska vara klart och vilket stöd vi behöver.',
  ],
};

/// The passage language that best fits the current settings.
String defaultScriptLang(String meetingLang, String uiLang) {
  if (voiceScripts.containsKey(meetingLang)) return meetingLang;
  if (voiceScripts.containsKey(uiLang)) return uiLang;
  return 'vi';
}
