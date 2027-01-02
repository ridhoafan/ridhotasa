/// Warm, cute Indonesian microcopy for `ridhotasa` v1.2.0
/// (zero tech jargon, zero em-dashes per anti-slop R-02, zero decorative emoji clutter per R-04).
class AppCopy {
  const AppCopy._();

  static const String appName = 'ridhotasa';
  static const String tagline =
      'Ruang teduh buat berdua: ngobrol, nobar, sampai ketiduran.';

  // Auth & Simplified Login
  static const String welcomeTitle = 'Selamat datang di ridhotasa';
  static const String welcomeSubtitle = 'Ruang kecil cuma buat kita berdua.';
  static const String slotPickerTitle = 'Pilih akun kamu';
  static const String serverLabel = 'Alamat server rumah kita';
  static const String serverSettingsCta = 'Pengaturan Server';
  static const String passwordHint = 'Kata sandi rahasia kita';
  static const String loginCta = 'Masuk';
  static const String loginWrongCreds =
      'Sandinya belum pas. Coba cek lagi ya.';
  static const String pairTabCta = 'Masuk pakai kode pasangan';
  static const String pairHelper =
      'Minta kode 6 huruf dari perangkat pasanganmu.';
  static const String pairCodeTitle = 'Kode masuk buat pasanganmu';
  static const String pairCodeSubtitle =
      'Berlaku 10 menit, hanya bisa dipakai sekali.';
  static const String pairCodeExpired =
      'Kodenya sudah kedaluwarsa. Minta kode baru sebentar ya.';

  // Android 2-Step Survival Setup
  static const String survivalTitle = 'Biar call tidak putus saat ketiduran';
  static const String survivalStep1Title = 'Izinkan Notifikasi';
  static const String survivalStep1Desc =
      'Supaya dering panggilan dan sapaan kangen langsung masuk.';
  static const String survivalStep2Title = 'Matikan Batasan Baterai';
  static const String survivalStep2Desc =
      'Biar suara tetap menyala walau layar HP dimatikan.';
  static const String laterCta = 'Nanti saja';

  // Presence Presets
  static String statusLabel(String preset) {
    return switch (preset) {
      'online' => 'Lagi santai',
      'busy' => 'Lagi sibuk',
      'nobar' => 'Siap nobar',
      'sleep' => 'Tidur dulu',
      _ => 'Lagi off',
    };
  }

  static String defaultStatusText(String preset) {
    return switch (preset) {
      'online' => 'Siap ngobrol nih',
      'busy' => 'Lagi fokus sebentar, nanti aku balas ya',
      'nobar' => 'Yuk tonton bareng!',
      'sleep' => 'Jangan dimatikan ya call-nya...',
      _ => 'Lagi istirahat sebentar',
    };
  }

  // Ruang Berdua & Calling
  static const String roomTitle = 'Ruang Berdua';
  static const String roomIdleBanner = 'Ruang Berdua masih sepi';
  static const String joinRoomCta = 'Masuk Ruang';
  static const String ringPartnerCta = 'Panggil Dia';
  static String partnerInsideBanner(String name) =>
      '$name sudah di dalam. Yuk nyusul!';
  static const String joinNowCta = 'Gabung Sekarang';
  static String outgoingRing(String name) => 'Memanggil $name...';
  static const String waitingAnswer = 'Menunggu diangkat...';
  static String incomingCallSubtitle(String name, String mode) {
    return switch (mode) {
      'video' => '$name mengajak video call',
      'nobar' => '$name mengajak nobar',
      _ => '$name mengajak ngobrol',
    };
  }

  static const String acceptVoice = 'Angkat';
  static const String acceptVideo = 'Dengan Video';
  static const String declineLater = 'Nanti dulu';
  static const String connectingAudio = 'Menyambungkan suara kalian...';
  static const String reconnectingSoft =
      'Sinyal sedang goyang, menyambungkan ulang pelan-pelan...';
  static const String retryConnect = 'Coba Sambung Ulang';
  static const String lowDataMode = 'Mode Hemat Data';
  static const String micMutedReminder =
      'Mic kamu lagi mati. Ketuk tombol mic untuk bicara.';
  static const String turnRelaySuggestion =
      'Sinyal lagi muter. Mau pindah ke Nobar Sync biar lebih jernih dan hemat kuota?';
  static const String switchToSync = 'Pindah ke Sync';
  static const String keepScreenShare = 'Tetap Share Layar';

  // Sleep Mode
  static const String sleepModeLabel = 'Mode Tidur';
  static const String sleepModeSubtitle =
      'Layar diredupkan, suara bisik tetap jelas';
  static String partnerSleeping(String name) =>
      '$name sudah masuk Mode Tidur';
  static const String silentReconnectToast = 'Tersambung lagi diam-diam';
  static const String audioNormalTitle = 'Suara Normal';
  static const String audioNormalDesc = 'Redam berisik sekitar';
  static const String audioWhisperTitle = 'Mode Bisik';
  static const String audioWhisperDesc =
      'Suara pelan dan napas tetap terdengar';
  static const String sleepExitHint = 'Ketuk layar untuk kontrol atau bangun';

  // Nobar & Dual Audio Mixer
  static const String nobarYoutubeTitle = 'YouTube Sync';
  static const String nobarYoutubeDesc =
      'Tempel link YouTube, tonton bareng langsung sinkron';
  static const String nobarLocalTitle = 'File Lokal Sync';
  static const String nobarLocalDesc =
      'Keduanya pilih file film yang sama di HP/laptop, super jernih';
  static const String nobarScreenTitle = 'Share Layar';
  static const String nobarScreenDesc =
      'Bagikan layar langsung hingga 1080p60 untuk Netflix atau browser';
  static String waitingPartnerReady(String name) => 'Menunggu $name siap...';
  static String localFilePrompt(String name, String fileName) =>
      '$name membuka "$fileName". Pilih file yang sama di perangkatmu.';
  static const String syncedPill = 'Sudah barengan';
  static String voiceSliderLabel(String partnerName) => 'Suara $partnerName';
  static const String mediaSliderLabel = 'Suara Tontonan';
  static String autoDuckLabel(String partnerName) =>
      'Kecilkan film saat $partnerName bicara';
  static String autoDuckActive(String partnerName) =>
      'Mengecilkan film biar suara $partnerName jelas...';

  // Functional emoji reactions in Nobar & Chat (content, not UI chrome)
  static const List<String> quickReactions = <String>[
    '\u{1F602}',
    '\u{1F62D}',
    '\u2764\uFE0F',
    '\u{1F631}',
    '\u{1F525}',
    '\u{1F37F}',
  ];

  // Voice Note & Chat v1.2.0
  static const String voiceNoteHoldHint = 'Ketuk atau tahan untuk rekam suara';
  static const String voiceNoteCancelLabel = 'Batal';
  static const String voiceNoteSendLabel = 'Kirim';
  static const String voiceNoteCanceled = 'Rekaman suara dibatalkan.';
  static const String copiedToClipboard = 'Pesan disalin ke papan klip.';
  static const String editedLabel = '(diedit)';
  static const String emptyMediaGallery = 'Belum ada media di ruang ini.';
  static String searchPlaceholder(String channelName) =>
      'Cari pesan di #$channelName...';

  // Photo Editor v1.2.0 + v1.3.0 IG Stories Studio & BeReal Dual-Camera
  static const String cropHint = 'Geser sudut bingkai untuk atur ukuran foto';
  static const String trashDropHint = 'Lepas di sini untuk hapus';
  static const String beRealCaptureCta = 'BeReal 2 Kamera';
  static const String beRealPromptCta = 'Ajak BeReal!';
  static const String beRealDefaultPrompt =
      'Waktunya BeReal! Jepret kamera depan dan belakang sekarang.';
  static const String beRealPromptSentToast =
      'Ajakan BeReal terkirim ke pasanganmu!';
  static const String beRealSwapHint =
      'Ketuk foto kecil untuk tukar kamera, tahan untuk menyembunyikan.';
  static const String beRealDesktopHint =
      'Kamera ganda tersedia di Android. Pilih foto dari galeri di PC.';

  // Theme & Sound Studio v1.2.0
  static const String studioTitle = 'Profil & Studio Kustomisasi';
  static const String chooseAccentTitle = 'Pilih Warna Kita';
  static const String wallpaperTitle = 'Wallpaper Obrolan';
  static const String wallpaperDimTitle = 'Kegelapan Wallpaper';
  static const String chatStyleWa = 'Bubble WA';
  static const String chatStyleDiscord = 'Discord Kompak';
  static const String soundNotifTitle = 'Suara & Notifikasi';
  static const String quietHoursTitle = 'Jam Tenang';

  // Milestones, Daily Mood & Date Roulette v1.2.0
  static const String milestonesTitle = 'Hari Spesial Kita';
  static const String addMilestoneCta = 'Tambah Momen';
  static const String pinToWidgetLabel = 'Pasang di Widget';
  static const String moodPromptTitle = 'Mood kamu hari ini?';
  static const String moodNoteHint = 'Lagi ngerasa apa? (opsional)';
  static const String dateRouletteTitle = 'Putar Ide Kencan';
  static const String dateRoulettePrompt = 'Bingung mau ngapain bareng?';
  static const String spinIdeaCta = 'Putar Ide!';
  static const String sendToChatCta = 'Kirim ke #obrolan';

  // Locket, Kangen, Albums & Spaces
  static String locketSheetTitle(String partnerName) =>
      'Kirim foto ke layar depan $partnerName';
  static const List<String> locketCaptionHints = <String>[
    'Lagi lihat ini jadi ingat kamu...',
    'Laporan makan siang hari ini!',
    'Langit di sini lagi bagus banget',
    'Temenin aku sebentar dong',
  ];
  static String locketSentToast(String partnerName) =>
      'Terkirim! Sudah tampil di layar HP $partnerName.';
  static const String emptyLocketText =
      'Belum ada foto hari ini. Jepret satu untuk layar depan pasanganmu.';
  static const String defaultKangen = 'Kangen nih~';
  static const List<String> kangenPresets = <String>[
    'Kangen banget nih',
    'Jangan lupa makan ya',
    'Peluk virtual dulu sini',
    'Lagi mikirin kamu barusan',
    'Semangat ya hari ini!',
  ];
  static const String kangenRateLimit =
      'Sabar ya, sapaan kangen barusan baru saja sampai.';

  // Empty States & Custom Channels
  static const String emptyChat = 'Mulai obrolan pertama kalian di sini.';
  static const String emptyWatchlist =
      'Belum ada film di daftar. Tambah yang ingin ditonton bareng.';
  static const String emptyMemori =
      'Simpan momen manis pertama kalian agar tidak tenggelam di chat.';
  static const String memorySavedPermanent = 'Tersimpan permanen di Memori.';
  static const String emptyChecklist =
      'Tulis ide kencan atau hal yang mau dilakukan saat ketemu nanti.';
  static const String createSpaceTitle = 'Buat Ruang Obrolan Baru';
  static const String createSpaceHint =
      'mis. resep-masak atau rencana-liburan';
  static const String systemChannelHint =
      'Ruang utama ini tidak bisa dihapus ya.';

  // In-App Auto-Updater
  static String updateBannerText(String version, String sizeLabel) =>
      'Ada versi baru ridhotasa (v$version, $sizeLabel)';
  static const String updateTitleOptional = 'Pembaruan baru tersedia';
  static const String updateTitleMandatory =
      'Perlu update dulu biar tetap bisa barengan';
  static const String updateNowCta = 'Update Sekarang';
  static const String updateLaterCta = 'Nanti saja';
  static String updateDownloading(int percent) =>
      'Mengunduh pembaruan... $percent%';
  static const String updateVerifying = 'Memeriksa keamanan file...';
  static const String updateAndroidPerm =
      'Izinkan pemasangan dari ridhotasa sekali saja, setelah itu otomatis selesai.';
  static const String updateWindowsHandoff =
      'Memasang versi baru dan membuka ulang ridhotasa...';
  static const String updateFailed =
      'Unduhan sempat terputus. Coba ulang lagi ya.';
  static const String upToDateText = 'ridhotasa kamu sudah versi terbaru.';
}
