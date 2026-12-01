# Supabase untuk MUD.CO

Skema ini dihasilkan langsung dari **Daftar Entitas Per Modul** (65 entitas, 9 modul): nama tabel dan kolom sama persis dengan dokumen.
`supabase/tools/gen_schema.py` membuat ulang `0001_schema.sql` bila dokumen berubah.

| File | Isi |
|---|---|
| `migrations/0001_schema.sql` | 65 tabel, 99 foreign key, index di setiap FK |
| `migrations/0002_security_and_rpc.sql` | RLS per role, fungsi `cari_meja`, `buat_pesanan`, `lihat_pesanan`, `konfirmasi_pembayaran`, `ubah_status_pesanan`, `catat_stok`, view `v_stok_menipis`, Realtime |
| `seed.sql` | 1 cafe, 1 outlet, 10 meja (kode QR acak), 12 menu, 5 bahan baku, 3 role |
| `link_staff.sql` | menghubungkan 3 user Supabase Auth ke tabel `akun` |
| `pemilik_up_image.sql` | logic up image untuk pemilik di Supabase Storage > Buckets > menu-images |
| `tests/` | `./supabase/tests/run.sh` menguji role, RLS, alur pesanan, stok di Postgres lokal |

## Cara memasang
1. Supabase Dashboard > **SQL Editor**: jalankan `0001_schema.sql`, `0002_security_and_rpc.sql`, lalu `seed.sql` (berurutan). Atau `supabase db push`.
2. **Authentication > Users > Add user** (centang *Auto Confirm User*): `kasir@mudco.local` / `kasir1234`, `barista@mudco.local` / `barista1234`, `pemilik@mudco.local` / `pemilik1234`. Lalu jalankan `link_staff.sql`.
3. Kode QR tiap meja: `select nomor_meja, kode_qr from meja order by nomor_meja;` (QR mencetak `https://DOMAIN/order/<kode_qr>`).
4. Image Upload untuk Pemilik: jalankan `pemilik_up_image.sql`.

## Cara kerja
- Browser **tidak pernah menulis** ke `pesanan`, `pembayaran`, `stok`. Semua lewat fungsi yang memeriksa role, memvalidasi input, menghitung harga di server (AC-06) dan melempar kode error FSD (`ERR-VAL-04: Menu ... sedang habis`).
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
