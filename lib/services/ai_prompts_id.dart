import 'ai_prompt_texts.dart';

const _next = 'Langkah berikutnya – tabel: Tugas | Penanggung jawab | Tenggat';
const _again = 'Bagian yang perlu didengar ulang – dengan waktunya';

/// Report prompts in Indonesian (see ai_prompts.dart).
const idPrompts = PromptTexts(
  langLabel: 'Bahasa laporan: ',
  pair: '{a}, dengan teks yang sama di bawah setiap paragraf dalam {b}',
  meetingLang: 'bahasa utama rapat',
  pageA3: 'A3 mendatar, 1 halaman',
  pageA4: 'A4 tegak, 1–2 halaman',
  stamp: '- Di kanan atas, tiga kotak tanda tangan kosong: Disusun (作成) | Diperiksa (確認) | Disetujui (承認).',
  mark: '- Di kaki setiap halaman, sebelah kiri: "MeetNote · {site}" abu-abu 9 pt, dengan tautan ke {url}; nomor halaman di kanan. Tanda air: kata "MeetNote" abu-abu sangat muda, diagonal, di belakang isi.',
  ownRole: 'notulis rapat',
  ownDoc: 'laporan menurut templat saya',
  frame: '''
Anda adalah {role}. Berdasarkan transkrip rapat terlampir, tulislah {doc}. {langLine}

ISI (dengan urutan ini; lewati bagian yang tidak ada isinya)
{sections}

ATURAN
- Gunakan hanya yang ada di transkrip; jika ada yang kurang, tulis "tidak jelas". Transkrip berasal dari pengenalan suara dan bisa mengandung kata yang salah: tandai yang meragukan dengan ⚠ dan waktunya.
- Pisahkan yang sudah diputuskan, yang masih dibahas, dan yang Anda sarankan.
- Kalimat pendek; angka, nama, dan tanggal harus tepat.{rule}

FORMAT (laporan bisnis gaya Jepang)
- Buat berkas PDF (Word jika tidak bisa): {page}, margin 2 cm, dengan nomor halaman.
- Di atas: judul laporan di tengah, 16 pt tebal; tanggal di kanan; lalu kotak dua kolom (label abu-abu | isi): rapat, tanggal dan jam, peserta, durasi.{stamp}
- Bagian bernomor, judul 12 pt tebal di atas abu-abu muda; teks 10,5 pt; satu jenis huruf saja.
- Tabel bergaris tipis selebar halaman, baris pertama abu-abu; jangan memotong baris di pergantian halaman.{mark}
- Jika tidak bisa membuat berkas, jawab di obrolan dengan format yang sama.''',
  reports: {
    'exec': PromptText('asisten direksi', 'laporan untuk direksi', [
      'Kesimpulan utama – 2–3 kalimat',
      'Keputusan yang diperlukan dari direksi – tabel: Masalah | Keadaan | Usulan',
      'Yang disepakati – butir',
      'Risiko dan penanganannya – bernomor, yang terpenting lebih dahulu',
      _next,
      _again,
    ]),
    'minutes': PromptText('notulis rapat', 'notulen rapat (議事録)', [
      'Tujuan dan hasil – 2–3 kalimat',
      'Isi per topik – tabel: Topik | Gagasan utama (siapa) | Hasil',
      'Keputusan – tabel: No. | Keputusan | Diputuskan oleh',
      _next,
      'Hal yang belum selesai dan rapat berikutnya – butir',
    ]),
    'tasks': PromptText(
      'koordinator tugas',
      'lembar pembagian dan pemantauan tugas',
      [
        'Ikhtisar – jumlah tugas, yang paling mendesak',
        'Lembar tugas – tabel: No. | Tugas | Penanggung jawab | Tenggat | Prioritas (tinggi/sedang/rendah) | Status',
        'Tugas tanpa penanggung jawab atau tenggat – tabel: Tugas | Yang kurang | Saran',
        'Ketergantungan – apa yang harus selesai dahulu',
      ],
    ),
    'daily': PromptText(
      'anggota tim yang melapor kepada atasannya',
      'laporan harian atau mingguan (日報・週報)',
      [
        'Sorotan – 2–3 kalimat',
        'Pekerjaan yang dilakukan – tabel: Pekerjaan | Hasil | Kemajuan',
        'Masalah dan tindakan – tabel: Masalah | Penyebab | Tindakan',
        'Rencana periode berikutnya – tabel: Tugas | Penanggung jawab | Tenggat',
        'Dukungan yang diperlukan dari atasan',
      ],
    ),
    'horenso': PromptText(
      'anggota tim di perusahaan Jepang',
      'laporan Ho-Ren-So (報告・連絡・相談)',
      [
        'Kesimpulan – 1–2 kalimat',
        'Laporan (報告) – tabel: Hal | Keadaan | Hasil',
        'Pemberitahuan (連絡) – tabel: Informasi | Siapa yang perlu tahu | Kapan',
        'Konsultasi (相談) – tabel: Persoalan | Pilihan | Pendapat pelapor | Jawaban diperlukan sebelum',
      ],
    ),
    'ringi': PromptText(
      'orang yang mengajukan persetujuan',
      'permohonan persetujuan (稟議書)',
      [
        'Yang diajukan – tabel: Permohonan | Jumlah | Periode | Pemasok',
        'Alasan dan tujuan',
        'Perbandingan pilihan – tabel: Pilihan | Biaya | Kelebihan | Kekurangan',
        'Manfaat yang diharapkan – hanya angka yang disebutkan',
        'Risiko dan pencegahan – tabel: Risiko | Pencegahan',
        'Yang masih kurang sebelum dapat diajukan',
      ],
    ),
    'trip': PromptText(
      'orang yang melakukan perjalanan dinas',
      'laporan perjalanan dinas (出張報告書)',
      [
        'Perjalanan – tabel: Tujuan perjalanan | Tanggal | Peserta | Maksud',
        'Hasil utama – 2–3 kalimat',
        'Kunjungan – tabel: Organisasi, orang | Isi | Hasil',
        'Pengamatan dan usulan',
        _next,
      ],
    ),
    'logic': PromptText('ahli analisis argumen', 'analisis logika rapat', [
      'Ringkasan dan skor logika – 0 sampai 10, dijelaskan dalam 2–4 kalimat',
      'Argumen utama – tabel: Siapa | Pernyataan | Bukti | Penilaian (kuat/lemah/tanpa dasar)',
      'Kontradiksi dan sesat pikir – tabel: Waktu | Isi | Mengapa',
      'Informasi yang kurang dan pertanyaan terbuka',
      'Rekomendasi – bernomor',
    ], 'Sertakan waktu dan kutipan singkat yang persis pada setiap catatan.'),
    'visit': PromptText(
      'staf penjualan',
      'laporan pertemuan penjualan (商談報告書)',
      [
        'Hasil dan peluang kesepakatan – tinggi/sedang/rendah, dan alasannya',
        'Pelanggan – tabel: Perusahaan | Orang, jabatan | Pengambil keputusan | Anggaran | Untuk kapan',
        'Kebutuhan dan masalah – tabel: Kebutuhan | Ucapan pelanggan | Tingkat kepentingan',
        'Pertanyaan, keraguan, dan jawaban – tabel: Pertanyaan | Jawaban yang diberikan | Perlu dilengkapi',
        'Pesaing yang disebut',
        _next,
      ],
    ),
    'proposal': PromptText(
      'konsultan solusi',
      'proposal untuk pelanggan (提案書)',
      [
        'Pemahaman kami atas kebutuhan Anda',
        'Solusi yang diusulkan – tabel: Masalah | Solusi | Manfaat',
        'Cakupan dan jadwal – tabel: Tahap | Isi | Waktu',
        'Biaya – tabel: Pos | Jumlah | Catatan',
        'Langkah berikutnya',
      ],
      'Pelanggan akan membaca dokumen ini: tanpa komentar internal. Tulis "akan dikonfirmasi" untuk harga atau janji yang tidak disebut siapa pun.',
    ),
    'negotiation': PromptText(
      'penanggung jawab negosiasi kontrak',
      'laporan negosiasi kontrak',
      [
        'Keadaan umum – 2–3 kalimat',
        'Perbandingan syarat – tabel: Klausul | Pihak kami | Pihak lain | Status (disepakati/terbuka/tidak sepakat)',
        'Konsesi – tabel: Pihak | Konsesi | Sebagai ganti',
        'Risiko yang harus diperiksa pengacara atau atasan',
        'Rencana putaran berikutnya',
      ],
      'Jangan pernah menulis basa-basi atau janji samar seolah-olah itu kesepakatan.',
    ),
    'complaint': PromptText(
      'penanggung jawab layanan pelanggan',
      'laporan keluhan (クレーム報告書)',
      [
        'Data – tabel: Pelanggan | Produk atau layanan | Tanggal | Tingkat keparahan',
        'Yang terjadi – tabel: Waktu | Kejadian',
        'Penyebab – yang dipastikan dan yang mungkin',
        'Tindakan – tabel: Segera | Jangka panjang | Penanggung jawab | Tenggat',
        'Jawaban kepada pelanggan',
      ],
      'Pisahkan fakta dari dugaan; jangan menyalahkan orang tertentu.',
    ),
    'marketing': PromptText(
      'penanggung jawab pemasaran',
      'laporan rapat pemasaran',
      [
        'Tujuan dan kesimpulan – 2–3 kalimat',
        'Hasil saat ini – tabel: Indikator | Aktual | Target',
        'Sasaran dan pesan – tabel: Sasaran | Kebutuhan | Pesan',
        'Rencana – tabel: Saluran | Isi | Anggaran | Penanggung jawab | Tenggat',
        'Gagasan yang belum diputuskan',
      ],
    ),
    'partnership': PromptText(
      'penanggung jawab kemitraan',
      'laporan pembicaraan kemitraan',
      [
        'Kesimpulan – seberapa siap kedua pihak',
        'Pihak – tabel: Organisasi | Orang, jabatan | Yang diinginkan',
        'Kerja sama – tabel: Butir | Yang dilakukan pihak A | Yang dilakukan pihak B | Status',
        'Syarat dan biaya',
        'Perbedaan yang masih perlu dibahas',
        _next,
      ],
    ),
    'production': PromptText(
      'penanggung jawab produksi',
      'laporan rapat produksi (生産会議)',
      [
        'Keadaan umum – 2–3 kalimat',
        'Produksi – tabel: Produk, lini | Rencana | Aktual | Selisih | Alasan',
        'Masalah menurut QCDS – tabel: Mutu, biaya, pengiriman, keselamatan | Masalah | Penanggulangan',
        'Sumber daya (4M) – orang, mesin, bahan, metode',
        _next,
      ],
    ),
    'cause': PromptText(
      'insinyur mutu',
      'laporan akar masalah dan tindakan perbaikan (なぜなぜ分析・是正処置)',
      [
        'Masalah – tabel: Apa | Di mana | Kapan | Jumlah | Dampak',
        'Penanganan sementara',
        'Lima mengapa – tabel: Mengapa 1 sampai 5 | Jawaban | Bukti',
        'Perbaikan dan pencegahan – tabel: Tindakan | Penanggung jawab | Tenggat | Cara memeriksa',
        'Penerapan di tempat lain (横展開)',
      ],
      'Rangkaian mengapa hanya memakai yang diucapkan; tandai setiap langkah dugaan sebagai "hipotesis".',
    ),
    'a3': PromptText(
      'penanggung jawab pemecahan masalah dengan metode Toyota',
      'laporan A3 pemecahan masalah',
      [
        'Latar belakang',
        'Keadaan saat ini – dengan angka',
        'Target',
        'Analisis penyebab',
        'Penanggulangan – tabel: Penyebab | Penanggulangan',
        'Rencana – tabel: Tugas | Penanggung jawab | Tenggat',
        'Hasil dan tindak lanjut',
      ],
      'Semua dalam satu halaman mendatar dua kolom: bagian 1–4 di kiri, 5–7 di kanan.',
    ),
    'kaizen': PromptText('ketua tim perbaikan', 'usulan Kaizen (改善提案書)', [
      'Perbaikan dan efek yang diharapkan – 1–2 kalimat',
      'Sebelum dan sesudah – tabel: Butir | Sebelum (改善前) | Sesudah (改善後)',
      'Efek – tabel: Waktu, biaya, mutu, keselamatan | Perbaikan',
      'Biaya dan syarat',
      _next,
    ]),
    'safety': PromptText(
      'petugas keselamatan kerja',
      'notulen rapat keselamatan (KY・危険予知)',
      [
        'Pekerjaan dan area',
        'Bahaya – tabel: Bahaya | Yang bisa terjadi | Tingkat (tinggi/sedang/rendah) | Tindakan | Penanggung jawab',
        'Kecelakaan dan nyaris celaka (ヒヤリハット) – yang disebut dalam rapat',
        'Sasaran tindakan hari ini – 1 kalimat',
        'Kehadiran – tabel: Nama | Tanda tangan',
      ],
    ),
    'site': PromptText(
      'kepala proyek lapangan',
      'notulen rapat lapangan (工事打合せ簿)',
      [
        'Proyek – tabel: Nama | Pekerjaan | Pihak yang hadir',
        'Kemajuan – tabel: Pekerjaan | Rencana | Aktual | Alasan keterlambatan',
        'Permintaan dan jawaban – tabel: Dari | Isi | Jawaban | Tenggat',
        'Perubahan desain dan biaya tambahan',
        'Keselamatan dan mutu',
        _next,
      ],
    ),
    'progress': PromptText(
      'manajer proyek',
      'laporan kemajuan proyek (進捗報告書)',
      [
        'Status umum – 🟢 sesuai jadwal, 🟡 perlu perhatian, 🔴 terlambat; dan alasannya',
        'Kemajuan – tabel: Butir | Rencana | Aktual | Status',
        'Masalah (課題) – tabel: Masalah | Dampak | Tindakan | Penanggung jawab | Tenggat',
        'Risiko – tabel: Risiko | Kemungkinan | Pencegahan',
        'Tonggak berikutnya dan keputusan yang diperlukan',
      ],
    ),
    'requirements': PromptText(
      'analis kebutuhan',
      'dokumen kebutuhan (要件定義書)',
      [
        'Tujuan dan cakupan – yang termasuk dan yang tidak',
        'Pengguna dan proses saat ini',
        'Kebutuhan fungsional – tabel: ID | Kebutuhan | Siapa yang memerlukan | Prioritas (wajib/sebaiknya/opsional)',
        'Kebutuhan lain – kecepatan, keamanan, operasional',
        'Batasan dan asumsi',
        'Pertanyaan untuk pelanggan – tabel: Pertanyaan | Mengapa penting | Tenggat',
      ],
    ),
    'incident': PromptText(
      'insinyur operasional',
      'laporan insiden sistem (障害報告書)',
      [
        'Ringkasan – tabel: Mulai | Pulih | Cakupan | Tingkat keparahan',
        'Kronologi – tabel: Waktu | Kejadian | Ditangani oleh',
        'Penyebab langsung dan akar masalah',
        'Tindakan – tabel: Sementara | Permanen | Penanggung jawab | Tenggat',
        'Pemberitahuan kepada pelanggan dan pengguna',
      ],
    ),
    'interview': PromptText(
      'penanggung jawab rekrutmen',
      'lembar penilaian wawancara (面接評価シート)',
      [
        'Kandidat – tabel: Nama | Posisi | Pengalaman | Dapat mulai',
        'Penilaian – tabel: Kriteria | Skor 1–5 | Jawaban yang menjadi dasar',
        'Kelebihan dan hal yang perlu ditanyakan',
        'Harapan kandidat – gaji, kondisi kerja',
        'Hasil yang disarankan dan langkah berikutnya',
      ],
      'Nilai hanya berdasarkan posisi; jangan pernah memakai usia, jenis kelamin, status pernikahan, asal, agama, atau kesehatan. Hasil hanyalah saran: pewawancara yang memutuskan.',
    ),
    'one_on_one': PromptText(
      'atasan langsung',
      'catatan pertemuan empat mata (1on1面談記録)',
      [
        'Poin utama – 2–3 kalimat',
        'Yang berjalan baik',
        'Kesulitan dan dukungan – tabel: Kesulitan | Dukungan | Siapa',
        'Sasaran dan pengembangan – tabel: Sasaran | Langkah pertama | Tenggat',
        'Untuk pertemuan berikutnya',
      ],
      'Nada hormat; tulis yang diucapkan, tanpa menduga perasaan.',
    ),
    'training': PromptText(
      'penanggung jawab pelatihan',
      'laporan pelatihan (研修報告書)',
      [
        'Pelatihan – tabel: Nama | Pengajar | Peserta | Tujuan',
        'Isi – tabel: Bagian | Poin penting',
        'Tanya jawab – tabel: Pertanyaan | Jawaban',
        'Yang dipelajari dan cara menerapkannya di pekerjaan',
        'Saran untuk pelatihan berikutnya',
      ],
    ),
    'lecture': PromptText(
      'asisten pengajar',
      'catatan kuliah untuk belajar ulang',
      [
        'Kuliah dalam 3 kalimat',
        'Konsep – tabel: Istilah | Penjelasan | Contoh yang diberikan',
        'Kerangka kuliah – dengan waktunya',
        'Tugas dan tanggal pengumpulan',
        'Uji diri – 5 pertanyaan dengan jawaban',
      ],
      'Tetap setia pada yang diajarkan; tandai semua tambahan Anda sebagai "ditambahkan".',
    ),
    'health': PromptText(
      'petugas administrasi medis',
      'catatan konsultasi berformat SOAP',
      [
        'S – Yang disampaikan pasien',
        'O – Pemeriksaan dan pengukuran – tabel: Butir | Hasil',
        'A – Penilaian tenaga kesehatan',
        'P – Rencana – tabel: Obat atau tindakan | Cara | Kontrol',
        'Petunjuk dan pertanyaan yang tersisa',
      ],
      'Jangan pernah mendiagnosis atau menambahkan obat maupun dosis. Tandai nama atau dosis yang meragukan dengan ⚠. Akhiri dengan: "Draf, perlu dikonfirmasi tenaga kesehatan".',
    ),
    'legal': PromptText(
      'asisten hukum',
      'ringkasan konsultasi hukum',
      [
        'Persoalan yang ditanyakan – 2–3 kalimat',
        'Fakta secara berurutan – tabel: Tanggal | Fakta | Bukti',
        'Nasihat yang diberikan – tabel: Persoalan | Nasihat | Kepastian',
        'Dokumen yang kurang',
        'Tenggat penting dan langkah berikutnya – tabel: Tugas | Penanggung jawab | Tenggat',
      ],
      'Tulis hanya yang diucapkan; jangan pernah menambahkan undang-undang sendiri. Tandai setiap undang-undang yang disebut sebagai "perlu diperiksa".',
    ),
    'finance': PromptText(
      'analis keuangan',
      'laporan keuangan dan anggaran',
      [
        'Kesimpulan – 2–3 kalimat',
        'Angka utama – tabel: Pos | Rencana | Aktual | Selisih',
        'Alasan selisih',
        'Pengeluaran yang perlu disetujui – tabel: Pos | Jumlah | Alasan | Kapan',
        'Risiko arus kas',
        _next,
      ],
      'Pertahankan setiap angka seperti yang diucapkan, dengan satuan dan periode. Tandai hasil hitungan Anda sebagai "dihitung dari"; tunjukkan angka yang tidak cocok.',
    ),
    'realestate': PromptText(
      'konsultan properti',
      'laporan konsultasi dan kunjungan properti',
      [
        'Kebutuhan pelanggan – tabel: Wilayah | Jenis | Luas | Anggaran | Kapan',
        'Properti yang dilihat – tabel: Alamat | Harga | Kelebihan | Kekurangan | Reaksi pelanggan',
        'Hal hukum dan keuangan yang perlu diperiksa',
        'Tingkat minat dan alasannya',
        _next,
      ],
    ),
    'event': PromptText(
      'anggota sekretariat acara',
      'laporan seminar atau acara',
      [
        'Ringkasan – 3–5 kalimat',
        'Sesi pembicara – tabel: Pembicara | Tema | Pesan utama',
        'Kutipan – kata-kata persis, dengan waktunya',
        'Tanya jawab – tabel: Pertanyaan | Jawaban',
        'Pelajaran dan langkah berikutnya',
      ],
    ),
  },
);
