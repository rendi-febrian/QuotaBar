<p align="center">
  <img src="docs/screenshots/icon.png" width="104" alt="">
</p>
<h1 align="center">QuotaBar</h1>
<p align="center">
  Pantau sisa kuota dan waktu reset semua akun AI dari menu bar Mac.<br>
  Hubungkan akun langsung atau gunakan 9Router di Mac maupun server lain.
</p>
<p align="center">
  <a href="https://github.com/rendi-febrian/QuotaBar/releases/latest"><strong>Unduh DMG terbaru</strong></a>
  · macOS 14+ · Apple Silicon &amp; Intel
</p>

![Dashboard dengan tujuh akun dari empat provider dan daftar akun langsung dengan email tersamarkan](docs/screenshots/overview.png)

*Semua nama, alamat, dan angka kuota dalam tangkapan layar menggunakan data contoh.*

## Instalasi

1. [Unduh DMG QuotaBar](https://github.com/rendi-febrian/QuotaBar/releases/latest), buka berkasnya, lalu seret QuotaBar ke **Applications**.
2. Buka QuotaBar dari **Applications**. Klik ikon meter di menu bar. QuotaBar tidak menampilkan ikon di Dock.
3. Klik label sumber di samping judul QuotaBar untuk memilih koneksi. Gunakan roda gigi atau tekan **⌘,** untuk membuka pengaturan di panel yang sama.

### Kebutuhan per mode

Jika memakai **9Router**, QuotaBar tidak memerlukan Node.js, npm, atau CLI provider di Mac. Untuk mode **Langsung**, pasang [Node.js 22+ dan npm](https://nodejs.org/en/download) terlebih dahulu.

| Koneksi | Yang perlu disiapkan | Yang diunduh otomatis oleh QuotaBar |
| --- | --- | --- |
| 9Router · Database lokal | Database 9Router di Mac ini | Tidak ada |
| 9Router · API lokal atau server lain | URL dashboard dan sandi jika diperlukan | Tidak ada |
| Langsung · OpenAI | Node.js 22+ dan npm | CLI resmi OpenAI jika belum terdeteksi |
| Langsung · Claude | Node.js 22+ dan npm | Claude Code CLI |
| Langsung · Gemini Code Assist | Node.js 22+, npm, dan akun dengan akses Code Assist | Gemini CLI Core |
| Langsung · Gemini personal yang dialihkan Google ke Antigravity | Node.js 22+, npm, dan [Antigravity CLI](#kuota-gemini-melalui-antigravity) yang sudah login dengan akun Google yang sama | Gemini CLI Core |

QuotaBar mengunduh paket resmi saat pertama kali diperlukan. Ukuran unduhan bisa mencapai ratusan MB. **Antigravity CLI perlu dipasang sendiri** jika Google mengalihkan akun Gemini ke Antigravity.

## Privasi dan telemetry

QuotaBar tidak mengirim statistik penggunaan aplikasi ke pengembang. Pengecekan kuota membutuhkan koneksi ke layanan pilihanmu. Penyedia AI, alat resmi mereka, npm, dan 9Router memiliki kebijakan pencatatan masing-masing.

- **Langsung.** [Penghubung provider](Resources/provider.mjs) bisa mengunduh alat resmi melalui npm. Login dan permintaan kuota memakai alat penyedia tanpa mengirim prompt. QuotaBar menetapkan `DISABLE_TELEMETRY=1` untuk proses Claude Code yang dijalankannya. Pengaturan itu hanya berlaku untuk proses tersebut.
- **Database lokal.** Pembacaan database 9Router bersifat baca saja. [Pengecekan kuota OpenAI](Sources/QuotaCore/Client.swift) tetap mengirim token aktif dan ID workspace jika tersedia ke OpenAI.
- **API 9Router.** [Klien API](Sources/QuotaCore/Server.swift) menghubungi server yang kamu pilih. Gunakan HTTPS untuk melindungi sandi dan cookie sesi. Jangan bagikan folder profil, token, atau tangkapan layar yang memperlihatkan akun.

## Koneksi

Di **Pengaturan → Koneksi akun**, pilih satu sumber aktif. Beralih sumber tetap menyimpan profil yang sudah ditambahkan.

![Pengaturan tampilan menu bar dan koneksi ke server 9Router melalui HTTP dengan peringatan keamanan](docs/screenshots/preferences.png)

### Tanpa 9Router

Pilih **Langsung**, lalu klik nama provider di bagian **Tambah akun**. Selesaikan otorisasi di browser dan buka kembali menu bar. Ulangi untuk akun lain. Login berhasil akan mengaktifkan mode Langsung. Untuk kembali ke akun 9Router, pilih tab Database lokal atau API 9Router dan klik **Hubungkan**.

[QuotaBar](Resources/provider.mjs) membaca kuota melalui alat resmi masing-masing provider tanpa mengirim prompt.

| Provider | Login dan kuota |
| --- | --- |
| OpenAI | Login browser melalui CLI resmi. [App Server](https://developers.openai.com/codex/app-server/) memberikan kuota langganan akun yang didukung. |
| Google Gemini | [Gemini CLI Core](https://geminicli.com/docs/get-started/authentication/) menangani login Google dan batas per model. Untuk akun personal yang dialihkan dari Code Assist, QuotaBar membaca kuota Gemini dari [Antigravity CLI](https://antigravity.google/docs/cli/commands/usage/). |
| Claude Code | [Claude Code](https://code.claude.com/docs/en/authentication) menangani login. QuotaBar meminta ringkasan kuota lewat perintah kontrol `get_usage` tanpa memindai riwayat percakapan. Informasi bergantung pada paket dan versi alat. |

Daftar **Akun terhubung** menampilkan nama profil OpenAI bila tersedia. QuotaBar membaca nama dan email dari informasi identitas lokal khusus untuk tampilan. Alamat di halaman ini selalu disamarkan, misalnya `dima••••@example.org`. Maksimal empat karakter awal terlihat, dan minimal satu karakter selalu disembunyikan. Klik ikon mata untuk menyembunyikan nama dan inisial. Pengaturan penyamaran di dashboard terpisah.

**Terhubung** berarti sesi akun masih berfungsi, termasuk ketika kuota tersisa 0%. Jika sesi kedaluwarsa atau akses dicabut, klik **Masuk lagi** pada akun yang ditandai **Sesi berakhir**. Untuk gangguan jaringan atau pembatasan sementara, tunggu lalu klik **Perbarui** di dashboard.

Setiap profil punya direktori terpisah di `~/Library/Application Support/QuotaBar/Profiles`. Alat resmi mengelola sesi di Mac, termasuk file kredensial atau Keychain. Jangan bagikan direktori profil. QuotaBar menyimpan ID profil dan provider di preferensi. Ikon tempat sampah menghapus profil lokal. Untuk mencabut akses sepenuhnya, periksa juga pengaturan keamanan akun provider.

#### Kuota Gemini melalui Antigravity

Jika Google mengarahkan akun ke Antigravity, QuotaBar otomatis menggunakan sesi Antigravity CLI yang aktif di Mac. Jika CLI sudah terpasang dan akunnya cocok, cukup klik **Perbarui**.

1. [Pasang Antigravity CLI](https://antigravity.google/docs/cli/get-started/) jika belum tersedia. Gunakan versi yang mendukung `agy usage --json`.
2. Jalankan `agy login --status` di Terminal. Jika belum masuk, jalankan `agy login` dengan akun Google yang sama seperti di QuotaBar.
3. Klik **Perbarui**. Jika Google hanya menyediakan kuota mingguan, akun itu hanya masuk ke rata-rata 7 hari.

QuotaBar mencocokkan email sebelum dan sesudah menjalankan `agy usage --json`. Hanya profil Gemini yang cocok dengan akun aktif di CLI yang bisa memakai jalur ini. Menghapus profil di QuotaBar tidak mengeluarkan akun dari Antigravity. Akun yang masih didukung Code Assist tetap memakai sesi per profil.

Untuk akun OpenAI, QuotaBar juga menampilkan badge **Reset N** jika backend menyediakan reset credit yang bisa dipakai. Ini berlaku untuk mode Langsung dan 9Router lokal. Badge ini hanya informasi. QuotaBar tidak menukarkan atau menggunakan reset credit secara otomatis.

### Melalui 9Router

- **Database lokal** membaca tabel providerConnections di ~/.9router/db/data.sqlite secara read-only. Semua akun aktif terdaftar. Mode ini mendukung pembacaan langsung kuota langganan OpenAI memakai token aktif dan ID workspace. Token provider lain tidak dibaca. Login dan pembaruan token dikelola 9Router.
- **API 9Router** membaca kuota lintas provider dari dashboard lokal atau server lain. Masukkan URL dasar dashboard, misalnya https://router.example.org, dan sandi dashboard jika diperlukan. Untuk Mac ini, klik **Gunakan 9Router di Mac ini**. Klik **Hubungkan**. Mode ini membutuhkan akses API dashboard. Login khusus SSO belum tersedia.

Aplikasi mengingat satu alamat server setelah koneksi berhasil. Sandi hanya dipakai untuk login. Cookie sesi disimpan di memori. Jika sesi berakhir atau aplikasi dimulai ulang, masuk lagi melalui pengaturan koneksi. Untuk server HTTP seperti `http://192.168.1.10:20128`, centang **Izinkan HTTP untuk server ini**. HTTP mengirim sandi dan cookie sesi tanpa enkripsi. Gunakan HTTPS bila tersedia. Redirect ditolak. Gunakan URL akhir server tepercaya.

Dalam mode API, [Server.swift](Sources/QuotaCore/Server.swift) menggunakan POST /api/auth/login jika sandi diisi, GET /api/providers, dan GET /api/usage/{connectionId}. Permintaan kuota dapat memicu pembaruan kredensial oleh 9Router seperti pada dashboard. Ketersediaan kuota tergantung integrasi provider dan versi 9Router.

## Tampilan

Setiap baris menunjukkan nama akun, provider, paket bila tersedia, dan sisa kuota. Arahkan kursor ke bar untuk melihat tanggal dan jam reset. Durasi memakai h untuk hari, j untuk jam, dan m untuk menit. Ikon petir menandai akun yang terakhir dipakai di 9Router.

- Rata-rata dihitung terpisah per periode, hanya untuk akun yang melaporkan periode tersebut. Setiap akun berbobot sama. Jika periode yang dipilih tidak tersedia, menu bar menampilkan jumlah akun dengan kuota terbaca dibanding total akun aktif.
- Klik panah di baris akun untuk melihat batas tambahan. Provider tanpa informasi kuota tetap tampil.
- Klik di luar panel untuk menutupnya. Klik mata untuk menyamarkan nama dan email. Klik roda gigi untuk mengatur angka menu bar, interval 1–30 menit, dan buka saat login.
- Klik Perbarui atau tekan ⌘R saat panel terbuka. Pembaruan otomatis berjalan setiap 5 menit secara default dan setelah waktu reset.

## Build lokal

Dengan Swift 6 dan Xcode, jalankan dari folder proyek.

```sh
swift test
node --test Scripts/provider.test.mjs
Scripts/build.sh
open dist/QuotaBar.app
```

Build memakai tanda tangan ad hoc lokal. Untuk memeriksa mode database lokal tanpa mencetak email atau token, jalankan `dist/QuotaBar.app/Contents/MacOS/QuotaBar --check`. Ini meminta kuota langsung ke OpenAI.

Pengujian otomatis menggunakan data contoh dan server sementara di loopback. Untuk pratinjau dengan akun fiktif, gunakan `swift run QuotaBar --preview`. Hasilnya ada di .build/light.png dan .build/dark.png.

## Pengemasan DMG

Untuk membuat DMG dari aplikasi yang sudah ditandatangani dengan Developer ID dan memiliki tiket notarisasi Apple, pasang `dmgbuild` dan `Pillow` di lingkungan Python terpisah lalu jalankan `Scripts/dmg.sh /path/to/QuotaBar.app`. Skrip memverifikasi aplikasi, membuat DMG, dan menghitung SHA-256.

© 2026 Rendi Febrian
