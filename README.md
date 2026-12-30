# QuotaBar

Aplikasi menu bar macOS 14+ untuk memantau kuota akun AI secara langsung atau melalui 9Router. Setiap baris menunjukkan nama akun, provider, paket bila tersedia, dan sisa kuota. Arahkan kursor ke bar untuk tanggal dan jam reset. Durasi memakai h untuk hari, j untuk jam, dan m untuk menit. Ikon petir menandai akun terakhir yang dipakai saat data dibaca.

## Instalasi

[Unduh QuotaBar untuk macOS](https://github.com/rendi-febrian/QuotaBar/releases/latest) untuk Apple Silicon dan Intel. Buka berkas DMG, seret QuotaBar ke Applications, lalu jalankan aplikasi dari sana. Klik ikon meter di menu bar. QuotaBar tidak menampilkan ikon di Dock.

Klik roda gigi atau tekan ⌘, untuk melihat pengaturan, informasi aplikasi, dan versi. Tombol kembali mengembalikan halaman sebelumnya di panel yang sama.

## Koneksi

Klik label sumber di sebelah QuotaBar atau pilih **Koneksi akun** di Pengaturan. Satu sumber aktif dalam satu waktu.

### Tanpa 9Router

Pilih **Langsung**, lalu **Masuk…** di samping provider. Selesaikan otorisasi di browser dan buka kembali menu bar. Ulangi untuk akun lain. Login berhasil akan mengaktifkan mode Langsung. Untuk kembali ke akun 9Router, pilih tab Database lokal atau API 9Router dan klik **Hubungkan**.

Mode ini membutuhkan [Node.js 22+ dan npm](https://nodejs.org/en/download). Gunakan installer macOS atau Homebrew. Saat pertama masuk, [provider.mjs](Resources/provider.mjs) mengunduh paket resmi yang diperlukan dari npm ke folder aplikasi. Pengunduhan bisa mencapai ratusan MB. Pembacaan kuota tidak mengirim prompt.

| Provider | Login dan kuota |
| --- | --- |
| OpenAI | Login browser melalui CLI resmi. [App Server](https://developers.openai.com/codex/app-server/) memberikan kuota langganan akun yang didukung. |
| Google Gemini | [Gemini CLI Core](https://geminicli.com/docs/get-started/authentication/) menangani login Google dan batas per model. Perlu akun yang memenuhi syarat Code Assist. Akun personal yang dialihkan ke Antigravity atau akun organisasi yang memerlukan project tertentu mungkin tidak melaporkan kuota. |
| Claude Code | [Claude Code](https://code.claude.com/docs/en/authentication) menangani login. QuotaBar meminta ringkasan kuota lewat perintah kontrol `get_usage` tanpa memindai riwayat percakapan. Informasi bergantung pada paket dan versi alat. |

Setiap profil punya direktori terpisah di `~/Library/Application Support/QuotaBar/Profiles`. Alat resmi mengelola sesi di Mac, termasuk file kredensial atau Keychain. Jangan bagikan direktori profil. QuotaBar menyimpan ID profil dan provider di preferensi. Ikon tempat sampah menghapus profil lokal. Untuk mencabut akses sepenuhnya, periksa juga pengaturan keamanan akun provider.

### Melalui 9Router

- **Database lokal** membaca tabel providerConnections di ~/.9router/db/data.sqlite secara read-only. Semua akun aktif terdaftar. Mode ini mendukung pembacaan langsung kuota langganan OpenAI memakai token aktif dan ID workspace. Token provider lain tidak dibaca. Login dan pembaruan token dikelola 9Router.
- **API 9Router** membaca kuota lintas provider dari dashboard lokal atau server lain. Masukkan URL dasar dashboard, misalnya https://router.example.org, dan sandi dashboard jika diperlukan. Untuk Mac ini, klik **Gunakan 9Router di Mac ini**. Klik **Hubungkan**. Mode ini membutuhkan akses API dashboard. Login khusus SSO belum tersedia.

Aplikasi mengingat satu alamat server setelah koneksi berhasil. Sandi hanya dipakai untuk login. Cookie sesi disimpan di memori. Jika sesi berakhir atau aplikasi dimulai ulang, masuk lagi melalui pengaturan koneksi. Untuk server HTTP seperti `http://192.168.1.10:20128`, centang **Izinkan HTTP untuk server ini**. HTTP mengirim sandi dan cookie sesi tanpa enkripsi. Gunakan HTTPS bila tersedia. Redirect ditolak. Gunakan URL akhir server tepercaya.

Dalam mode API, [Server.swift](Sources/QuotaCore/Server.swift) menggunakan POST /api/auth/login jika sandi diisi, GET /api/providers, dan GET /api/usage/{connectionId}. Permintaan kuota dapat memicu pembaruan kredensial oleh 9Router seperti pada dashboard. Ketersediaan kuota tergantung integrasi provider dan versi 9Router.

## Tampilan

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
