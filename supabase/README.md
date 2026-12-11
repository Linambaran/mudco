# Supabase untuk MUD.CO

Skema ini dihasilkan langsung dari **Daftar Entitas Per Modul** (65 entitas, 9 modul): nama tabel dan kolom sama persis dengan dokumen.
`supabase/tools/gen_schema.py` membuat ulang `0001_schema.sql` bila dokumen berubah.

| File | Isi |
|---|---|
| `migrations/0001_schema.sql` | 65 tabel, 99 foreign key, index di setiap FK |
| `migrations/0002_security_and_rpc.sql` | RLS per role, fungsi `cari_meja`, `buat_pesanan`, `lihat_pesanan`, `konfirmasi_pembayaran`, `ubah_status_pesanan`, `catat_stok`, view `v_stok_menipis`, Realtime |
| `migrations/0003_realtime_more_tables.sql`, `0004_barista_read_payment.sql` | Realtime untuk tabel tambahan, barista boleh membaca pembayaran |
| `migrations/0005_owner_ingredient_stock.sql` | `set_stok_minimum` (pemilik tidak menulis `stok` langsung); `satuan_dasar` hanya `gram`, `ml`, `pcs` |
| `migrations/0006_table_hold_cancel.sql` | status `BATAL`, meja tertahan selama pesanannya belum dibayar, `batalkan_pesanan` (kasir), kedaluwarsa 15 menit |
| `migrations/0007_resep_stok_otomatis.sql` | resep per menu (`simpan_resep`): stok berkurang otomatis saat pesanan dibuat, kembali saat dibatalkan/kedaluwarsa, menu otomatis **Habis** bila bahan kurang untuk 1 porsi |
| `migrations/0008_jaga_ketersediaan.sql` | trigger: menu yang punya resep tidak bisa diset **Tersedia** manual selama ada bahan yang kurang untuk 1 porsi (`ERR-BIZ-06`); set Habis selalu boleh |
| `cron_batal.sql` | opsional: jadwal `pg_cron` tiap menit untuk membatalkan pesanan kedaluwarsa (aktifkan ekstensi pg_cron dulu) |
| `seed.sql` | 1 cafe, 1 outlet, 10 meja (kode QR acak), 12 menu, 5 bahan baku, 3 role |
| `link_staff.sql` | menghubungkan 3 user Supabase Auth ke tabel `akun` |
| `pemilik_up_image.sql` | logic up image untuk pemilik di Supabase Storage > Buckets > menu-images |
| `tests/` | `./supabase/tests/run.sh` menguji role, RLS, alur pesanan, stok di Postgres lokal |

## Cara memasang
1. Supabase Dashboard > **SQL Editor**: jalankan `0001_schema.sql` sampai `0008_jaga_ketersediaan.sql` secara berurutan, lalu `seed.sql`. Atau `supabase db push`.
2. **Authentication > Users > Add user** (centang *Auto Confirm User*): `kasir@mudco.local` / `kasir1234`, `barista@mudco.local` / `barista1234`, `pemilik@mudco.local` / `pemilik1234`. Lalu jalankan `link_staff.sql`.
3. Kode QR tiap meja: `select nomor_meja, kode_qr from meja order by nomor_meja;` (QR mencetak `https://DOMAIN/order/<kode_qr>`).
4. Image Upload untuk Pemilik: jalankan `pemilik_up_image.sql`.

## Cara kerja
- Browser **tidak pernah menulis** ke `pesanan`, `pembayaran`, `stok`. Semua lewat fungsi yang memeriksa role, memvalidasi input, menghitung harga di server (AC-06) dan melempar kode error FSD (`ERR-VAL-04: Menu ... sedang habis`).
- **Resep dan stok** (0007): `resep`/`detail_resep` menyimpan bahan per 1 porsi. `buat_pesanan` mengurangi stok per baris pesanan (jumlah bahan × jumlah porsi) dan mencatat `PEMAKAIAN` di `mutasi_stok`; bila ada bahan kurang, seluruh pesanan ditolak (`ERR-VAL-04`). Pesanan `BATAL` (kasir atau kedaluwarsa) mengembalikan stoknya. `outlet_varian_menu.status_ketersediaan` untuk menu yang punya resep dihitung otomatis dari stok; menu tanpa resep tetap diatur manual.
- Pembeli (anon) hanya boleh membaca katalog menu dan memanggil 3 fungsi. Tabel `meja` tidak publik, jadi kode QR tidak bisa ditebak.
- Staf login lewat Supabase Auth. `akun.akun_id` = `auth.users.id`; role dibaca dari tabel `role` (`KASIR`, `BARISTA`, `PEMILIK`).
- Realtime aktif untuk `pesanan`, `detail_pesanan`, `pembayaran`, `stok`, `notifikasi`; RLS tetap berlaku, jadi barista hanya menerima pesanan yang sudah dibayar.

## Asumsi (dokumen entitas tidak menyebutkan)
- **Tipe**: PK/FK `uuid`; uang `numeric(14,2)`; stok `numeric(14,3)`; tarif `numeric(5,2)`; `jam_*` `time`; `waktu_*` dan `tanggal_pembaruan/mutasi/review/pengajuan/persetujuan/daftar` `timestamptz`; `tanggal_*` lainnya `date`.
- **NOT NULL** untuk semua kolom kecuali yang ditandai NULL di dokumen dan kolom opsional (keterangan, catatan, deskripsi, email, alamat, telepon, tanggal_selesai, nomor_referensi, `waktu_pembayaran`, dst).
- **Default**: status awal (`AKTIF`, `MENUNGGU`, `DIAJUKAN`, ...), waktu `now()`, angka `0`.
- **CHECK**: `status_pesanan` 4 nilai FSD, `metode_pembayaran` QRIS/TUNAI, `jumlah` 1–20 (BR-05), stok >= 0 (BR-40), rating 1–5, `detail_reservasi` wajib meja ATAU ruangan, `jenis_mutasi` STOK_MASUK/PENYESUAIAN/PEMAKAIAN.
- **UNIQUE tambahan** pada tabel penghubung (mis. `outlet_varian_menu(outlet_id, varian_id)`, `jatah_cuti_karyawan(karyawan_id, tahun)`).
- **ON DELETE**: `RESTRICT` (riwayat aman, BR-35); `CASCADE` hanya baris detail (detail_resep, detail_pengadaan, role_hak_akses, ...).
- **`akun`**: `password_hash` boleh kosong dan tidak dipakai (hash disimpan Supabase Auth). **`notifikasi.referensi_id`** tanpa FK (menunjuk ke tabel berbeda tergantung jenis).
- RLS memakai `role.nama_role`; tabel `hak_akses` dan `role_hak_akses` terisi tetapi belum dipakai untuk otorisasi.
