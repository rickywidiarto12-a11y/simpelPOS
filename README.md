# DagangFlow — Powered by Y-Team Tech
Pembukuan harian dan manajemen stok, single business / single outlet. Bahasa Indonesia, Rupiah, Asia/Jakarta.

## 1. Isi paket dan arsitektur
- `public/index.html`: SPA HTML5 + Vanilla JavaScript, CSS responsif dan utility Tailwind, Chart.js, SheetJS, Lucide. Pengaturan/logo, dashboard, penjualan, produk, stok, pengeluaran, laporan, closing, backup/restore.
- `public/tailwind.css`: utility fallback; build Tailwind CLI mengganti dengan hasil kompilasi.
- `schema.sql`: tabel Supabase, foreign key, constraint, indeks, RLS, view, audit revisi serta RPC.
- `worker.js`: Cloudflare Worker API dan static asset gateway. JWT Cloudflare Access diverifikasi dengan RS256, issuer, audience, waktu berlaku, JWKS; pembatasan origin, payload, rate limiting; key hanya di secret Worker.
- `wrangler.toml`, `package.json`, `tailwind.config.cjs`, `tailwind.input.css`, `.dev.vars.example`: konfigurasi deployment.
- `tests/worker.test.js`: 9 pengujian otomatis menggunakan mock Supabase dan JWT yang ditandatangani key fixture.
- `tests/staging.sql`: skenario integrasi SQL yang dijalankan pada database staging kosong dan di-rollback.

```
HP/laptop — Cloudflare Access (bila online)
                 |
         Worker (JWT + rate limit)
                 | /api/state
             Supabase RPC
                 |
  business_settings + products + sales + sale_items + sale_payments
     stock_movements + stock_purchases + stock_purchase_items
           expenses + daily_closings + kategori
```

Frontend tidak memiliki layar login atau akun internal. **Cloudflare Access tetap memverifikasi pengguna sebelum dapat membaca/mengubah data.** Jika Access belum dikonfigurasi, Worker sengaja menolak akses. Tidak ada akses publik dengan anon key. Aplikasi tanpa autentikasi sama sekali hanya layak untuk penggunaan lokal yang terisolasi, bukan database usaha online.

Preview terpisah berjalan dengan localStorage dan data simulasi. Preview tidak sinkron dengan database produksi. Pada kode produksi, `MODE='api'` dan database dimulai kosong.

## 2. Siapkan Supabase
1. Buat proyek Supabase baru (gunakan staging dulu).
2. Pada SQL Editor, jalankan seluruh `schema.sql` sekali. Jangan jalankan pada database existing tanpa meninjau skema dan migrasi.
3. Jalankan `tests/staging.sql` di staging kosong. Periksa pesan PASS. Script rollback sehingga data testing tidak masuk database.
4. Simpan URL proyek dan legacy `service_role` key (JWT) dari pengaturan API. Jangan menyalin key ke frontend, chat, atau Git. Worker memakai header apikey + Bearer dengan legacy service_role. Jika proyek hanya memiliki secret key generasi baru, sesuaikan header autentikasi berdasarkan dokumentasi Supabase sebelum deployment.
5. RLS seluruh tabel aktif tanpa policy anon/authenticated. RPC dan view hanya diberi akses eksplisit untuk service_role. Jangan membuka policy publik.

## 3. Cloudflare Access & Workers
Siapkan custom domain/subdomain yang kamu kelola. Gunakan Cloudflare Zero Trust > Access, buat Self-hosted application untuk host itu, dan buat Allow policy spesifik untuk email pemilik/operator. Jangan menggunakan Bypass atau Everyone. Salin Application Audience (AUD) dan team domain.

Edit `wrangler.toml`:
- Isi ACCESS_TEAM_DOMAIN, contoh https://namateam.cloudflareaccess.com.
- Isi ACCESS_AUD dengan AUD application yang benar.
- Aktifkan bagian routes dan ganti pattern dengan custom domain kamu. Pastikan host sudah dilindungi Access.
- Jangan mengganti workers_dev=false atau preview_urls=false di produksi.
- namespace_id rate limit harus unik sesuai akun jika telah dipakai Worker lain.

Install Node.js/npm. Dari direktori paket:

```bash
npm install
npm test
npm run check
npx wrangler login
npx wrangler secret put SUPABASE_URL
npx wrangler secret put SUPABASE_SERVICE_ROLE_KEY
npm run deploy
```

Masukkan secret melalui prompt Wrangler pada perangkatmu. Jangan isi ke wrangler.toml. Deployment tidak dilakukan dari chat karena domain, akun dan secret Supabase/Access belum diberikan. Pengaturan Access wajib sebelum aplikasi melayani data. Static assets menggunakan run_worker_first=true supaya tidak melewati Worker.

Setelah deployment:
- Buka hostname yang telah dilindungi Cloudflare Access dari browser. Access mungkin menampilkan autentikasi email/OTP pada layer keamanan, bukan login aplikasi.
- Pastikan tanpa token, API dan halaman mendapat penolakan.
- Pastikan request dari browser yang sudah diizinkan menampilkan Database terhubung.
- Periksa SQL staging, jalankan skenario di bawah, baru gunakan data asli.

Referensi resmi:
- https://developers.cloudflare.com/cloudflare-one/access-controls/applications/http-apps/authorization-cookie/validating-json/
- https://developers.cloudflare.com/workers/static-assets/binding/
- https://developers.cloudflare.com/workers/runtime-apis/bindings/rate-limit/

## 4. Cara pakai dan skenario uji penerimaan

| Langkah | Hasil yang diharapkan |
|---|---|
| Buat produk Durian Lokal, satuan buah, stok minimum 5 | Produk aktif di halaman Produk |
| Input stok awal 10 | Stok 10 |
| Tambah stok 5, modal 20.000, Cash | Stok 15, pembelian dibayar 100.000 muncul di arus kas, bukan biaya operasional |
| Jual 3 buah, input total Rp100.000, Cash 60.000, QRIS 40.000 | Stok 12, omzet 100.000, split sesuai, tidak ada pembulatan total |
| Edit menjadi 4 buah | Stok 11, jumlah penjualan terkoreksi |
| Coba menjual 99 buah | Ditolak tanpa pendapatan/perubahan stok |
| Batalkan transaksi | Stok 15, omzet kembali nol, transaksi masih tercatat sebagai batal |
| Input barang busuk −2 | Stok 13, alasan tercatat |
| Opname fisik 12 | Mutasi koreksi −1, stok 12 |
| Tambah pengeluaran Cash Rp20.000 | Biaya operasional tercatat terpisah dari pembelian |
| Tutup buku, saldo awal Rp150.000, kas aktual Rp29.000 | Kas seharusnya 30.000; selisih −1.000 (jika tidak ada kas masuk lain) |
| Coba edit transaksi pada hari ditutup | Ditolak; buka kembali closing dulu |
| Filter laporan dan export .xlsx | Nama usaha, periode, tabel dan total tersedia; buka file di Excel dan periksa nominal |
| Backup JSON | Unduhan backup lokal; simpan di lokasi aman |
| Coba menyimpan dengan dua perangkat bersamaan | Satu commit sukses; satunya mendapat 409, muat ulang tanpa menimpa |
| Cek 360px dan layar laptop | Bottom nav/mobile modal, sidebar desktop; tabel bisa digeser secara horizontal |
| Cabut policy pengguna | Permintaan berikut ditolak setelah sesi/token Access berakhir |

## 5. Ketentuan implementasi dan batasan
- Model database menyimpan setiap entitas dengan payload JSONB serta kolom relasional penting, dan menyinkronkan sale_items/payments/purchase_items. Stock_movements adalah sumber saldo. Revision lock dan RPC menolak data basi, stok negatif (per akhir tanggal), split payment tidak cocok, serta mutasi yang tidak konsisten. Transaksi atomik, termasuk rollback bila ada constraint gagal.
- Pembatalan mempertahankan record transaksi dengan status cancelled; mutasi sale aktif dihitung ulang. Riwayat data sebelum perubahan disimpan di audit revisi server. Layar mutasi menampilkan ledger efektif, bukan seluruh peristiwa audit.
- Data tunggal dibaca sebagai snapshot JSON dan disimpan sebagai snapshot revisi. Pagination berlangsung pada UI. Batas payload API 4 MB / 20.000 record per jenis, sesuai usaha kecil; untuk volume tinggi, migrasikan ke endpoint command per entitas, server-side pagination/aggregasi, dan kebijakan retensi audit. Audit menyimpan snapshot sebelum perubahan, jadi monitor pertumbuhan DB. Berkas backup berisi data bisnis; simpan privat.
- Closing mengunci tanggal hingga closing terakhir yang masih aktif. Untuk koreksi tanggal yang lebih lama, buka closing terbaru dan tanggal terkait terlebih dahulu. Snapshot keuangan closing dibuktikan ulang oleh RPC; saldo kas hanya berdasarkan Cash. Restore produksi tidak dapat menghapus riwayat penjualan/closing atau menimpa tanggal terkunci; restore penuh/historis perlu operator database setelah backup dan pemeriksaan.
- Untuk satuan campuran, dashboard produksi menuliskan stok per satuan; kuantitas total penjualan lintas satuan adalah hitungan agregat, bukan berat.
- HPP tidak dihitung secara lengkap; selisih operasional = pendapatan dikurangi biaya operasional, bukan laba bersih. Arus kas juga mengurangi pembelian stok yang dibayar. Pembelian yang belum dibayar hanya penanda, bukan modul utang/piutang.
- Chart.js, SheetJS, Lucide dan font dipanggil dari CDN tersemat versi masing-masing. Grafik, ikon dan export XLSX memiliki fallback agar preview tetap dapat digunakan ketika CDN gagal. Untuk produksi yang lebih ketat, vendor library JS secara lokal, hilangkan sumber eksternal dari CSP, ganti inline handler dengan event listener dan pin integrity. CSS utama dibuat khusus dengan Tailwind sebagai utility, agar tampilan ringkas dan mudah dipelihara.
- Cloudflare Access, Supabase dan domain asli BELUM diaktifkan dari sesi ini. API diuji dengan fixture/mock, bukan jaringan pelanggan; schema.sql dan staging.sql belum dieksekusi pada PostgreSQL live. Verifikasi database, performa dan pengujian mobile di perangkat nyata sebelum digunakan secara komersial. Jangan memakai demo sebagai pembukuan resmi.

## 6. Hasil pengujian
- Uji browser desktop preview: penjualan 3 durian Rp100.000, split Cash 60.000 / QRIS 40.000. Dashboard bertambah Rp100.000; stok Durian Lokal turun 68 → 65; Cash naik 60.000 dan QRIS naik 40.000.
- 9/9 uji otomatis Worker lulus dengan mock database dan token fixture.
- JavaScript frontend dan Worker lolos pemeriksaan sintaks Node.
- Uji SQL integrasi dan deployment customer masih menunggu proyek staging.
