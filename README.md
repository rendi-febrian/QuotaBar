# QuotaBar

Aplikasi menu bar macOS 14+ untuk memantau akun aktif 9Router. Setiap baris menunjukkan nama akun, provider, paket bila tersedia, dan sisa kuota. Arahkan kursor ke bar untuk tanggal dan jam reset. Durasi memakai h untuk hari, j untuk jam, dan m untuk menit. Ikon petir menandai akun terakhir yang dipakai saat data dibaca.

## Koneksi

Klik label sumber di sebelah QuotaBar atau pilih **Koneksi 9Router…** dari roda gigi.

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
Scripts/build.sh
open dist/QuotaBar.app
```

Build memakai tanda tangan ad hoc lokal. Untuk memeriksa mode database lokal tanpa mencetak email atau token, jalankan `dist/QuotaBar.app/Contents/MacOS/QuotaBar --check`. Ini meminta kuota langsung ke OpenAI.

Pengujian otomatis menggunakan data contoh dan server sementara di loopback. Untuk pratinjau dengan akun fiktif, gunakan `swift run QuotaBar --preview`. Hasilnya ada di .build/light.png dan .build/dark.png.
