/// Warm, cute Indonesian microcopy for `ridhotasa` (zero tech jargon).
/// Aligned with the Phase 1 Voice & Tone Guide (#18).
class AppCopy {
  const AppCopy._();

  static const String appName = 'ridhotasa';
  static const String tagline =
      'Ruang teduh & manis buat berdua — ngobrol, nobar, sampai ketiduran.';

  // Auth & Pairing
  static const String welcomeTitle = 'Hai, selamat datang di ridhotasa';
  static const String welcomeSubtitle = 'Ruang kecil cuma buat kita berdua.';
  static const String slotPickerTitle = 'Kamu yang mana nih?';
  static const String serverLabel = 'Alamat server rumah kita';
  static const String passwordHint = 'Kata sandi rahasia kita';
  static const String loginCta = 'Masuk ke ruang kita';
  static const String loginWrongCreds =
      'Hmm, sandinya belum pas nih. Coba cek lagi ya.';
  static const String pairTabCta = 'Masuk pakai kode / scan QR';
  static const String pairHelper =
      'Minta kode 6 huruf atau scan QR dari HP/laptop pasanganmu ya.';
  static const String pairCodeTitle = 'Kode masuk buat pasanganmu';
  static const String pairCodeSubtitle =
      'Berlaku 10 menit, cuma bisa dipakai sekali.';
  static const String pairCodeExpired =
      'Kodenya udah kedaluwarsa nih. Minta kode baru sebentar ya.';

  // Android 2-Step Survival Setup
  static const String survivalTitle =
      'Biar call nggak putus pas ketiduran \u{1F319}';
  static const String survivalStep1Title = 'Izinkan Notifikasi';
  static const String survivalStep1Desc =
      'Supaya dering panggilan & kode kangen langsung masuk.';
  static const String survivalStep2Title = 'Matikan Batasan Baterai';
  static const String survivalStep2Desc =
      'Biar suara tetap nyala walau layar HP dimatiin.';
  static const String laterCta = 'Nanti aja deh';

  // Presence Presets
  static String statusLabel(String preset) {
    return switch (preset) {
      'online' => 'Lagi santai',
      'busy' => 'Lagi sibuk',
      'nobar' => 'Siap nobar \u{1F37F}',
      'sleep' => 'Tidur dulu \u{1F319}',
      _ => 'Lagi off',
    };
  }

  static String defaultStatusText(String preset) {
    return switch (preset) {
      'online' => 'Siap ngobrol nih',
      'busy' => 'Lagi fokus bentar, nanti aku bales ya',
      'nobar' => 'Yuk tonton bareng!',
      'sleep' => 'Jangan dimatiin ya call-nya...',
      _ => 'Lagi istirahat sebentar',
    };
  }

  // Ruang Berdua & Calling
  static const String roomTitle = 'Ruang Berdua';
  static const String roomIdleBanner = 'Ruang Berdua sepi nih';
  static const String joinRoomCta = 'Masuk Ruang';
  static const String ringPartnerCta = 'Panggil Dia';
  static String partnerInsideBanner(String name) =>
      '$name udah di dalam \u00B7 Yuk nyusul!';
  static const String joinNowCta = 'Gabung Sekarang';
  static String outgoingRing(String name) => 'Lagi manggil $name...';
  static const String waitingAnswer = 'Menunggu diangkat ya...';
  static String incomingCallSubtitle(String name, String mode) {
    return switch (mode) {
      'video' => '$name ngajak video call nih',
      'nobar' => '$name ngajak nobar nih \u{1F37F}',
      _ => '$name ngajak ngobrol nih',
    };
  }

  static const String acceptVoice = 'Angkat';
  static const String acceptVideo = 'Dengan Video';
  static const String declineLater = 'Nanti dulu';
  static const String connectingAudio = 'Nyambungin suara kalian...';
  static const String reconnectingSoft =
      'Sinyal lagi goyang, nyambungin ulang pelan-pelan...';
  static const String retryConnect = 'Coba Sambung Ulang';
  static const String lowDataMode = 'Mode Hemat Data';
  static const String micMutedReminder =
      'Mic kamu lagi mati \u2014 ketuk buat ngomong';
  static const String turnRelaySuggestion =
      'Sinyal lagi muter nih \u2014 mau pindah ke Nobar Sync biar tetap jernih & hemat kuota?';
  static const String switchToSync = 'Pindah ke Sync';
  static const String keepScreenShare = 'Tetap Share Layar';

  // Sleep Mode
  static const String sleepModeLabel = 'Mode Tidur';
  static const String sleepModeSubtitle =
      'Layar diredupin \u00B7 suara bisik tetap jelas';
  static String partnerSleeping(String name) =>
      '$name udah masuk Mode Tidur \u{1F319}';
  static const String silentReconnectToast =
      'Tersambung lagi diam-diam \u2661';
  static const String audioNormalTitle = 'Suara Normal';
  static const String audioNormalDesc = 'Redam berisik sekitar';
  static const String audioWhisperTitle = 'Mode Bisik';
  static const String audioWhisperDesc =
      'Suara pelan & napas tetap terdengar';
  static const String sleepExitHint = 'Ketuk dua kali atau tombol untuk bangun';

  // Nobar & Dual Audio Mixer
  static const String nobarYoutubeTitle = 'YouTube Sync';
  static const String nobarYoutubeDesc =
      'Tempel link YouTube, play bareng tanpa delay';
  static const String nobarLocalTitle = 'File Lokal';
  static const String nobarLocalDesc =
      'Sama-sama buka file film di HP/laptop, super jernih!';
  static const String nobarScreenTitle = 'Share Layar';
  static const String nobarScreenDesc =
      'Bagikan layar langsung sampai 1080p60';
  static String waitingPartnerReady(String name) => 'Menunggu $name siap...';
  static String localFilePrompt(String name, String fileName) =>
      '$name buka "$fileName" \u2014 pilih file yang sama yuk!';
  static const String syncedPill = 'Sudah barengan \u2713';
  static String voiceSliderLabel(String partnerName) => 'Suara $partnerName';
  static const String mediaSliderLabel = 'Suara Tontonan';
  static String autoDuckLabel(String partnerName) =>
      'Kecilkan film saat $partnerName ngomong';
  static String autoDuckActive(String partnerName) =>
      'Lagi ngecilin film biar suara $partnerName jelas...';

  static const List<String> quickReactions = <String>[
    '\u{1F602}',
    '\u{1F62D}',
    '\u2764\uFE0F',
    '\u{1F631}',
    '\u{1F525}',
    '\u{1F37F}',
  ];

  // Locket, Kangen & Spaces
  static String locketSheetTitle(String partnerName) =>
      'Kirim foto ke layar depan $partnerName';
  static const List<String> locketCaptionHints = <String>[
    'Lagi lihat ini jadi inget kamu...',
    'Laporan makan siang hari ini!',
    'Langit di sini lagi cakep banget',
    'Temenin aku bentar dong \u2661',
  ];
  static String locketSentToast(String partnerName) =>
      'Terkirim! Udah nongol di layar HP $partnerName \u2728';
  static const String emptyLocketText =
      'Belum ada foto hari ini \u2014 kirim satu yuk \u{1F4F8}';
  static const String defaultKangen = 'Kangen nih~ \u2661';
  static const List<String> kangenPresets = <String>[
    'Kangen banget nih \u{1F97A}',
    'Jangan lupa makan ya \u{1F371}',
    'Peluk virtual dulu sini \u{1FAC2}',
    'Lagi mikirin kamu barusan \u2728',
    'Semangat yaa hari ini! \u2600\uFE0F',
  ];
  static const String kangenRateLimit =
      'Sabar ya, pelukannya baru aja sampai \u2661';

  // Empty States & Custom Channels
  static const String emptyChat = 'Mulai obrolan pertama kalian di sini \u2661';
  static const String emptyWatchlist =
      'Belum ada film di daftar \u2014 tambah yang pengen ditonton bareng yuk!';
  static const String emptyMemori =
      'Simpan momen manis pertama kalian biar nggak tenggelam di chat.';
  static const String emptyChecklist =
      'Tulis ide kencan atau hal yang mau dilakuin pas ketemu nanti!';
  static const String createSpaceTitle = 'Buat Ruang Baru';
  static const String createSpaceHint =
      'mis. resep-masak atau rencana-liburan';
  static const String systemChannelHint =
      'Ruang utama ini nggak bisa dihapus ya.';

  // In-App Auto-Updater
  static String updateBannerText(String version, String sizeLabel) =>
      'Ada versi baru ridhotasa (v$version) \u00B7 $sizeLabel';
  static const String updateTitleOptional =
      'Ada pembaruan baru buat kalian \u{1F381}';
  static const String updateTitleMandatory =
      'Yuk update dulu biar tetap bisa barengan';
  static const String updateNowCta = 'Update Sekarang';
  static const String updateLaterCta = 'Nanti aja';
  static String updateDownloading(int percent) =>
      'Lagi ngunduh pembaruan... $percent%';
  static const String updateVerifying = 'Lagi memastikan filenya aman...';
  static const String updateAndroidPerm =
      'Izinkan pemasangan dari ridhotasa sekali aja ya, habis itu otomatis beres.';
  static const String updateWindowsHandoff =
      'Lagi pasang versi baru & buka ulang ridhotasa sebentar...';
  static const String updateFailed =
      'Unduhannya sempat terputus. Coba ulang lagi ya.';
  static const String upToDateText = 'ridhotasa kamu sudah paling baru \u2713';
}
