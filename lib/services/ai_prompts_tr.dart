import 'ai_prompt_texts.dart';

const _next = 'Sonraki adımlar – tablo: Görev | Sorumlu | Son tarih';
const _again = 'Yeniden dinlenecek yerler – saatiyle';

/// Report prompts in Turkish (see ai_prompts.dart).
const trPrompts = PromptTexts(
  langLabel: 'Rapor dili: ',
  pair: '{a}, her paragrafın altında aynı metin {b} dilinde',
  meetingLang: 'toplantının ana dili',
  pageA3: 'A3 yatay, 1 sayfa',
  pageA4: 'A4 dikey, 1–2 sayfa',
  stamp: '- Sağ üstte üç boş imza kutusu: Hazırlayan (作成) | Kontrol eden (確認) | Onaylayan (承認).',
  mark: '- Her sayfanın altında, solda: 9 pt gri "MeetNote · {site}", {url} bağlantısıyla; sayfa numarası sağda. Filigran: içeriğin arkasında, çapraz, çok açık gri "MeetNote" sözcüğü.',
  ownRole: 'toplantı tutanağını tutan kişi',
  ownDoc: 'şablonuma göre bir rapor',
  frame: '''
Rolün: {role}. Ekteki toplantı dökümüne dayanarak şunu yaz: {doc}. {langLine}

İÇERİK (bu sırayla; içeriği olmayan bölümleri atla)
{sections}

KURALLAR
- Yalnızca dökümde olanı kullan; eksik bir şey varsa "net değil" yaz. Metin konuşma tanımadan gelir ve yanlış sözcükler içerebilir: kuşkulu yerleri ⚠ ve saatle işaretle.
- Karar verilenleri, hâlâ tartışılanları ve senin önerilerini birbirinden ayır.
- Kısa cümleler; sayılar, adlar ve tarihler tam doğru olsun.{rule}

BİÇİM (Japon iş raporu)
- Bir PDF dosyası oluştur (olmuyorsa Word): {page}, 2 cm kenar boşluğu, sayfa numaralı.
- Üstte: ortalanmış rapor başlığı, 16 pt kalın; tarih sağda; altında iki sütunlu bir kutu (gri etiket | içerik): toplantı, tarih ve saat, katılımcılar, süre.{stamp}
- Numaralı bölümler, açık gri üzerinde 12 pt kalın başlıklar; metin 10,5 pt; tek yazı tipi.
- Tam genişlikte, ince çizgili tablolar, ilk satır gri; hiçbir satırı sayfa geçişinde bölme.{mark}
- Dosya oluşturamıyorsan sohbette aynı biçimle yanıt ver.''',
  reports: {
    'exec': PromptText('yönetici asistanı', 'yönetim için rapor', [
      'Ana sonuç – 2–3 cümle',
      'Yönetimin vermesi gereken kararlar – tablo: Konu | Durum | Öneri',
      'Üzerinde anlaşılanlar – maddeler',
      'Riskler ve nasıl ele alınacağı – numaralı, en önemlisi önce',
      _next,
      _again,
    ]),
    'minutes': PromptText(
      'toplantı tutanağını tutan kişi',
      'toplantı tutanağı (議事録)',
      [
        'Amaç ve sonuç – 2–3 cümle',
        'Konulara göre içerik – tablo: Konu | Ana fikirler (kim) | Sonuç',
        'Kararlar – tablo: No | Karar | Karar veren',
        _next,
        'Açık konular ve sonraki toplantı – maddeler',
      ],
    ),
    'tasks': PromptText(
      'görev koordinatörü',
      'görev dağıtım ve takip çizelgesi',
      [
        'Genel bakış – görev sayısı, en acil olan',
        'Görev çizelgesi – tablo: No | Görev | Sorumlu | Son tarih | Öncelik (yüksek/orta/düşük) | Durum',
        'Sorumlusu veya son tarihi olmayan görevler – tablo: Görev | Eksik olan | Öneri',
        'Bağımlılıklar – önce neyin bitmesi gerektiği',
      ],
    ),
    'daily': PromptText(
      'yöneticisine rapor veren ekip üyesi',
      'günlük veya haftalık rapor (日報・週報)',
      [
        'Öne çıkanlar – 2–3 cümle',
        'Yapılan işler – tablo: İş | Sonuç | İlerleme',
        'Sorunlar ve önlemler – tablo: Sorun | Neden | Önlem',
        'Sonraki dönemin planı – tablo: Görev | Sorumlu | Son tarih',
        'Yöneticiden beklenen destek',
      ],
    ),
    'horenso': PromptText(
      'Japon şirketinde çalışan ekip üyesi',
      'Ho-Ren-So raporu (報告・連絡・相談)',
      [
        'Sonuç – 1–2 cümle',
        'Rapor (報告) – tablo: Konu | Durum | Sonuç',
        'Bilgilendirme (連絡) – tablo: Bilgi | Kim bilmeli | Ne zaman',
        'Danışma (相談) – tablo: Sorun | Seçenekler | Raporu yazanın görüşü | Yanıtın gerektiği tarih',
      ],
    ),
    'ringi': PromptText('onay isteyen kişi', 'onay talebi (稟議書)', [
      'Talep edilen – tablo: Talep | Tutar | Dönem | Tedarikçi',
      'Gerekçe ve amaç',
      'Seçeneklerin karşılaştırması – tablo: Seçenek | Maliyet | Artılar | Eksiler',
      'Beklenen yarar – yalnızca söylenen sayılar',
      'Riskler ve önleme – tablo: Risk | Önleme',
      'Sunulmadan önce eksik olanlar',
    ]),
    'trip': PromptText(
      'iş seyahatine çıkan kişi',
      'iş seyahati raporu (出張報告書)',
      [
        'Seyahat – tablo: Varış yeri | Tarihler | Gidenler | Amaç',
        'Ana sonuçlar – 2–3 cümle',
        'Ziyaretler – tablo: Kuruluş, kişiler | İçerik | Sonuç',
        'Gözlemler ve öneriler',
        _next,
      ],
    ),
    'logic': PromptText(
      'argüman analizi uzmanı',
      'toplantının mantık analizi',
      [
        'Özet ve mantık puanı – 0 ile 10 arasında, 2–4 cümleyle açıklanır',
        'Ana savlar – tablo: Kim | İddia | Kanıt | Değerlendirme (güçlü/zayıf/dayanaksız)',
        'Çelişkiler ve mantık hataları – tablo: Saat | İçerik | Neden',
        'Eksik bilgiler ve açık sorular',
        'Öneriler – numaralı',
      ],
      'Her tespitin yanına saati ve kısa, birebir bir alıntı ekle.',
    ),
    'visit': PromptText('satış temsilcisi', 'satış görüşmesi raporu (商談報告書)', [
      'Sonuç ve anlaşma olasılığı – yüksek/orta/düşük ve nedeni',
      'Müşteri – tablo: Şirket | Kişiler, unvanlar | Kim karar veriyor | Bütçe | Ne zamana',
      'İhtiyaçlar ve sorunlar – tablo: İhtiyaç | Müşterinin sözü | Önem',
      'Sorular, tereddütler ve yanıtlar – tablo: Soru | Verilen yanıt | Tamamlanacak',
      'Adı geçen rakipler',
      _next,
    ]),
    'proposal': PromptText(
      'çözüm danışmanı',
      'müşteri için teklif (提案書)',
      [
        'İhtiyaçlarınızı nasıl anlıyoruz',
        'Önerilen çözüm – tablo: Sorun | Çözüm | Yarar',
        'Kapsam ve takvim – tablo: Aşama | İçerik | Süre',
        'Maliyet – tablo: Kalem | Tutar | Not',
        'Sonraki adımlar',
      ],
      'Bu belgeyi müşteri okuyacak: iç yorum yazma. Kimsenin söylemediği fiyat veya taahhütler için "teyit edilecek" yaz.',
    ),
    'negotiation': PromptText(
      'sözleşme görüşmelerinden sorumlu kişi',
      'sözleşme pazarlığı raporu',
      [
        'Genel durum – 2–3 cümle',
        'Koşulların karşılaştırması – tablo: Madde | Bizim taraf | Karşı taraf | Durum (anlaşıldı/açık/anlaşmazlık)',
        'Tavizler – tablo: Taraf | Taviz | Karşılığında',
        'Avukatın veya üst yöneticinin incelemesi gereken riskler',
        'Sonraki tur için plan',
      ],
      'Bir nezaket sözünü veya belirsiz bir vaadi asla anlaşma gibi yazma.',
    ),
    'complaint': PromptText(
      'müşteri hizmetleri sorumlusu',
      'şikâyet raporu (クレーム報告書)',
      [
        'Bilgiler – tablo: Müşteri | Ürün veya hizmet | Tarih | Ciddiyet',
        'Ne oldu – tablo: Saat | Olay',
        'Neden – kesinleşen ve olası',
        'Önlemler – tablo: Hemen | Kalıcı | Sorumlu | Son tarih',
        'Müşteriye yanıt',
      ],
      'Gerçekleri varsayımlardan ayır; belirli kişileri suçlama.',
    ),
    'marketing': PromptText(
      'pazarlama sorumlusu',
      'pazarlama toplantısı raporu',
      [
        'Amaç ve sonuç – 2–3 cümle',
        'Mevcut sonuçlar – tablo: Gösterge | Gerçekleşen | Hedef',
        'Hedef kitle ve mesaj – tablo: Hedef kitle | İhtiyaç | Mesaj',
        'Plan – tablo: Kanal | İçerik | Bütçe | Sorumlu | Son tarih',
        'Henüz karara bağlanmayan fikirler',
      ],
    ),
    'partnership': PromptText(
      'iş ortaklıkları sorumlusu',
      'iş birliği görüşmeleri raporu',
      [
        'Sonuç – iki tarafın ne kadar hazır olduğu',
        'Taraflar – tablo: Kuruluş | Kişiler, unvanlar | Ne istiyorlar',
        'İş birliği – tablo: Konu | A tarafının yapacağı | B tarafının yapacağı | Durum',
        'Koşullar ve maliyetler',
        'Görüşülmesi gereken farklar',
        _next,
      ],
    ),
    'production': PromptText(
      'üretim sorumlusu',
      'üretim toplantısı raporu (生産会議)',
      [
        'Genel durum – 2–3 cümle',
        'Üretim – tablo: Ürün, hat | Plan | Gerçekleşen | Fark | Neden',
        "QCDS'ye göre sorunlar – tablo: Kalite, maliyet, teslimat, güvenlik | Sorun | Karşı önlem",
        'Kaynaklar (4M) – insan, makine, malzeme, yöntem',
        _next,
      ],
    ),
    'cause': PromptText(
      'kalite mühendisi',
      'kök neden ve düzeltici faaliyet raporu (なぜなぜ分析・是正処置)',
      [
        'Sorun – tablo: Ne | Nerede | Ne zaman | Miktar | Etki',
        'Geçici önleme',
        'Beş neden – tablo: Neden 1–5 | Yanıt | Kanıt',
        'Düzeltme ve önleme – tablo: Faaliyet | Sorumlu | Son tarih | Nasıl doğrulanır',
        'Başka yerlerde uygulama (横展開)',
      ],
      'Neden zinciri yalnızca söylenenleri kullanır; varsayılan her adımı "hipotez" olarak işaretle.',
    ),
    'a3': PromptText(
      'Toyota yöntemiyle sorun çözme sorumlusu',
      'A3 sorun çözme raporu',
      [
        'Arka plan',
        'Mevcut durum – sayılarla',
        'Hedef',
        'Neden analizi',
        'Karşı önlemler – tablo: Neden | Karşı önlem',
        'Plan – tablo: Görev | Sorumlu | Son tarih',
        'Sonuçlar ve takip',
      ],
      'Tümü iki sütunlu tek bir yatay sayfada: 1–4. bölümler solda, 5–7. bölümler sağda.',
    ),
    'kaizen': PromptText('iyileştirme ekibi lideri', 'Kaizen önerisi (改善提案書)', [
      'İyileştirme ve beklenen etki – 1–2 cümle',
      'Önce ve sonra – tablo: Konu | Önce (改善前) | Sonra (改善後)',
      'Etki – tablo: Süre, maliyet, kalite, güvenlik | İyileşme',
      'Maliyet ve koşullar',
      _next,
    ]),
    'safety': PromptText(
      'iş güvenliği sorumlusu',
      'güvenlik toplantısı tutanağı (KY・危険予知)',
      [
        'İş ve alan',
        'Tehlikeler – tablo: Tehlike | Ne olabilir | Düzey (yüksek/orta/düşük) | Önlem | Sorumlu',
        'Kazalar ve ramak kala olaylar (ヒヤリハット) – toplantıda anılanlar',
        'Bugünün eylem hedefi – 1 cümle',
        'Katılım – tablo: Ad | İmza',
      ],
    ),
    'site': PromptText('şantiye şefi', 'şantiye toplantısı tutanağı (工事打合せ簿)', [
      'Şantiye – tablo: Ad | İş kalemi | Katılan taraflar',
      'İlerleme – tablo: İş kalemi | Plan | Gerçekleşen | Gecikme nedeni',
      'Talepler ve yanıtlar – tablo: Kimden | İçerik | Yanıt | Son tarih',
      'Tasarım değişiklikleri ve ek maliyetler',
      'Güvenlik ve kalite',
      _next,
    ]),
    'progress': PromptText(
      'proje yöneticisi',
      'proje ilerleme raporu (進捗報告書)',
      [
        'Genel durum – 🟢 zamanında, 🟡 dikkat, 🔴 gecikmeli; ve nedeni',
        'İlerleme – tablo: Konu | Plan | Gerçekleşen | Durum',
        'Sorunlar (課題) – tablo: Sorun | Etki | Önlem | Sorumlu | Son tarih',
        'Riskler – tablo: Risk | Olasılık | Önleme',
        'Sonraki kilometre taşları ve gereken kararlar',
      ],
    ),
    'requirements': PromptText(
      'gereksinim analisti',
      'gereksinim belgesi (要件定義書)',
      [
        'Amaç ve kapsam – neler dâhil, neler değil',
        'Kullanıcılar ve mevcut süreç',
        'İşlevsel gereksinimler – tablo: ID | Gereksinim | Kimin ihtiyacı | Öncelik (zorunlu/istenir/isteğe bağlı)',
        'Diğer gereksinimler – hız, güvenlik, işletim',
        'Kısıtlar ve varsayımlar',
        'Müşteriye sorular – tablo: Soru | Neden önemli | Son tarih',
      ],
    ),
    'incident': PromptText(
      'sistem işletim mühendisi',
      'sistem olayı raporu (障害報告書)',
      [
        'Özet – tablo: Başlangıç | Düzelme | Kapsam | Ciddiyet',
        'Zaman çizelgesi – tablo: Saat | Olay | İlgilenen',
        'Doğrudan neden ve kök neden',
        'Önlemler – tablo: Geçici | Kalıcı | Sorumlu | Son tarih',
        'Müşterilere ve kullanıcılara duyuru',
      ],
    ),
    'interview': PromptText(
      'işe alım sorumlusu',
      'mülakat değerlendirme formu (面接評価シート)',
      [
        'Aday – tablo: Ad | Pozisyon | Deneyim | Başlayabileceği tarih',
        'Değerlendirme – tablo: Ölçüt | Puan 1–5 | Dayandığı yanıt',
        'Güçlü yönler ve sorulması gerekenler',
        'Adayın beklentileri – ücret, koşullar',
        'Önerilen sonuç ve sonraki adım',
      ],
      'Yalnızca pozisyona göre değerlendir; yaş, cinsiyet, medeni durum, köken, din veya sağlık bilgisini asla kullanma. Sonuç bir öneridir: kararı mülakatı yapan verir.',
    ),
    'one_on_one': PromptText(
      'doğrudan yönetici',
      'birebir görüşme kaydı (1on1面談記録)',
      [
        'Ana noktalar – 2–3 cümle',
        'İyi gidenler',
        'Zorluklar ve destek – tablo: Zorluk | Destek | Kim',
        'Hedefler ve gelişim – tablo: Hedef | İlk adım | Son tarih',
        'Bir dahaki sefer için',
      ],
      'Saygılı bir üslup kullan; duyguları tahmin etmeden söylenenleri yaz.',
    ),
    'training': PromptText('eğitim sorumlusu', 'eğitim raporu (研修報告書)', [
      'Eğitim – tablo: Ad | Eğitmen | Katılımcılar | Amaç',
      'İçerik – tablo: Bölüm | Önemli noktalar',
      'Sorular ve yanıtlar – tablo: Soru | Yanıt',
      'Öğrenilenler ve işte nasıl uygulanacağı',
      'Sonraki eğitim için öneriler',
    ]),
    'lecture': PromptText(
      'öğretim asistanı',
      'tekrar için ders notları',
      [
        '3 cümlede ders',
        'Kavramlar – tablo: Terim | Açıklama | Verilen örnek',
        'Dersin ana hatları – saatiyle',
        'Ödevler ve teslim tarihleri',
        'Kendini sına – yanıtlarıyla 5 soru',
      ],
      'Öğretilenlere sadık kal; eklediğin her şeyi "eklendi" olarak işaretle.',
    ),
    'health': PromptText(
      'tıbbi sekreter',
      'SOAP biçiminde görüşme notu',
      [
        'S – Hastanın anlattıkları',
        'O – Muayene ve ölçümler – tablo: Konu | Sonuç',
        'A – Sağlık uzmanının değerlendirmesi',
        'P – Plan – tablo: İlaç veya işlem | Nasıl | Kontrol',
        'Talimatlar ve kalan sorular',
      ],
      'Asla tanı koyma, ilaç veya doz ekleme. Kuşkulu bir adı veya dozu ⚠ ile işaretle. Şununla bitir: "Taslaktır, sağlık uzmanı tarafından onaylanmalıdır".',
    ),
    'legal': PromptText(
      'hukuk asistanı',
      'hukuki danışma özeti',
      [
        'Danışılan konu – 2–3 cümle',
        'Sırasıyla olaylar – tablo: Tarih | Olay | Kanıt',
        'Verilen tavsiye – tablo: Konu | Tavsiye | Kesinlik',
        'Eksik belgeler',
        'Önemli süreler ve sonraki adımlar – tablo: Görev | Sorumlu | Son tarih',
      ],
      'Yalnızca söylenenleri yaz; asla kendiliğinden yasa ekleme. Anılan her yasayı "kontrol edilecek" olarak işaretle.',
    ),
    'finance': PromptText(
      'finans analisti',
      'finans ve bütçe raporu',
      [
        'Sonuç – 2–3 cümle',
        'Ana rakamlar – tablo: Kalem | Plan | Gerçekleşen | Fark',
        'Farkların nedenleri',
        'Onay bekleyen harcamalar – tablo: Kalem | Tutar | Gerekçe | Ne zaman',
        'Nakit akışı riskleri',
        _next,
      ],
      'Her rakamı birimi ve dönemiyle söylendiği gibi koru. Hesapladığını "şundan hesaplandı" olarak işaretle; tutmayan rakamları belirt.',
    ),
    'realestate': PromptText(
      'gayrimenkul danışmanı',
      'gayrimenkul danışmanlığı ve gezi raporu',
      [
        'Müşterinin ihtiyaçları – tablo: Bölge | Tür | Alan | Bütçe | Ne zaman',
        'Görülen gayrimenkuller – tablo: Adres | Fiyat | Artılar | Eksiler | Müşterinin tepkisi',
        'Kontrol edilecek hukuki ve mali konular',
        'İlgi düzeyi ve nedenleri',
        _next,
      ],
    ),
    'event': PromptText(
      'etkinlik sekretaryası üyesi',
      'seminer veya etkinlik raporu',
      [
        'Özet – 3–5 cümle',
        'Konuşmalar – tablo: Konuşmacı | Konu | Ana mesaj',
        'Alıntılar – birebir sözler, saatiyle',
        'Sorular ve yanıtlar – tablo: Soru | Yanıt',
        'Çıkarımlar ve sonraki adımlar',
      ],
    ),
  },
);
