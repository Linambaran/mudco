-- GENERATED from "Daftar Entitas Per Modul" (65 entitas, 9 modul). Table and column names are exactly as in the document.
-- Assumptions where the document is silent (types, NOT NULL, defaults, CHECKs, extra UNIQUEs, ON DELETE) are listed in supabase/README.md.


-- ===== 1. Modul manajemen cafe dan outlet =====
create table kategori_cafe (
  kategori_cafe_id uuid primary key default gen_random_uuid(),
  nama_kategori text not null,
  deskripsi text
);

create table jenis_cafe (
  jenis_cafe_id uuid primary key default gen_random_uuid(),
  nama_jenis text not null,
  deskripsi text
);


-- ===== 2. Modul manajemen karyawan dan akun =====
create table jabatan (
  jabatan_id uuid primary key default gen_random_uuid(),
  nama_jabatan text not null,
  deskripsi_jabatan text,
  status_jabatan text not null default 'AKTIF'
);

create table keahlian (
  keahlian_id uuid primary key default gen_random_uuid(),
  nama_keahlian text not null,
  deskripsi text
);

create table level_keahlian (
  level_keahlian_id uuid primary key default gen_random_uuid(),
  nama_level text not null,
  deskripsi text
);

create table pelatihan (
  pelatihan_id uuid primary key default gen_random_uuid(),
  nama_pelatihan text not null,
  jenis_pelatihan text,
  kategori_pelatihan text,
  deskripsi text,
  tanggal_mulai date not null,
  tanggal_selesai date,
  penyelenggara text,
  status_pelatihan text not null
);


-- ===== 4. Modul gudang dan pengadaan =====
create table supplier (
  supplier_id uuid primary key default gen_random_uuid(),
  nama_supplier text not null,
  alamat text,
  nomor_telepon text,
  email text
);


-- ===== 5. Modul area, fasilitas, dan reservasi =====
create table fasilitas (
  fasilitas_id uuid primary key default gen_random_uuid(),
  nama_fasilitas text not null,
  kategori_fasilitas text not null,
  deskripsi text
);


-- ===== 6. Modul pelanggan, pesanan, dan pembayaran =====
create table tipe_pelanggan (
  tipe_pelanggan_id uuid primary key default gen_random_uuid(),
  nama_tipe text not null,
  deskripsi text
);


-- ===== 8. Modul keuangan =====
create table kategori_pengeluaran (
  kategori_pengeluaran_id uuid primary key default gen_random_uuid(),
  nama_kategori text not null,
  deskripsi text
);


-- ===== 9. Modul sistem dan hak akses =====
create table role (
  role_id uuid primary key default gen_random_uuid(),
  nama_role text not null,
  deskripsi text,
  status_role text not null default 'AKTIF'
);

create table hak_akses (
  hak_akses_id uuid primary key default gen_random_uuid(),
  nama_hak_akses text not null,
  modul text not null,
  deskripsi text
);

create table role_hak_akses (
  role_hak_akses_id uuid primary key default gen_random_uuid(),
  role_id uuid not null,
  hak_akses_id uuid not null,
  unique (role_id, hak_akses_id),
  foreign key (role_id) references role(role_id) on delete cascade,
  foreign key (hak_akses_id) references hak_akses(hak_akses_id) on delete restrict
);
create index idx_role_hak_akses_role_id on role_hak_akses(role_id);
create index idx_role_hak_akses_hak_akses_id on role_hak_akses(hak_akses_id);


-- ===== 1. Modul manajemen cafe dan outlet =====
create table cafe (
  cafe_id uuid primary key default gen_random_uuid(),
  kategori_cafe_id uuid not null,
  jenis_cafe_id uuid not null,
  nama_cafe text not null,
  alamat text,
  nomor_telepon text,
  email text,
  status_cafe text not null default 'AKTIF',
  foreign key (kategori_cafe_id) references kategori_cafe(kategori_cafe_id) on delete restrict,
  foreign key (jenis_cafe_id) references jenis_cafe(jenis_cafe_id) on delete restrict
);
create index idx_cafe_kategori_cafe_id on cafe(kategori_cafe_id);
create index idx_cafe_jenis_cafe_id on cafe(jenis_cafe_id);

create table outlet (
  outlet_id uuid primary key default gen_random_uuid(),
  cafe_id uuid not null,
  nama_outlet text not null,
  jenis_outlet text,
  alamat text,
  nomor_telepon text,
  status_outlet text not null default 'AKTIF',
  foreign key (cafe_id) references cafe(cafe_id) on delete restrict
);
create index idx_outlet_cafe_id on outlet(cafe_id);

create table gudang (
  gudang_id uuid primary key default gen_random_uuid(),
  outlet_id uuid not null unique,
  nama_gudang text not null,
  lokasi_gudang text,
  status_gudang text not null default 'AKTIF',
  foreign key (outlet_id) references outlet(outlet_id) on delete restrict
);

create table legalitas_usaha (
  legalitas_id uuid primary key default gen_random_uuid(),
  cafe_id uuid not null,
  jenis_legalitas text not null,
  nomor_dokumen text,
  nama_penerbit text,
  tanggal_terbit date not null,
  tanggal_kedaluwarsa date,
  status_legalitas text not null,
  keterangan text,
  foreign key (cafe_id) references cafe(cafe_id) on delete restrict
);
create index idx_legalitas_usaha_cafe_id on legalitas_usaha(cafe_id);

create table jam_operasional_outlet (
  jam_operasional_id uuid primary key default gen_random_uuid(),
  outlet_id uuid not null,
  hari text not null,
  jam_buka time not null,
  jam_tutup time not null,
  status_operasional text not null,
  unique (outlet_id, hari),
  foreign key (outlet_id) references outlet(outlet_id) on delete cascade
);
create index idx_jam_operasional_outlet_outlet_id on jam_operasional_outlet(outlet_id);


-- ===== 2. Modul manajemen karyawan dan akun =====
create table karyawan (
  karyawan_id uuid primary key default gen_random_uuid(),
  outlet_id uuid not null,
  jabatan_id uuid not null,
  nama_karyawan text not null,
  alamat text,
  nomor_telepon text,
  email text,
  tanggal_masuk date not null,
  status_karyawan text not null default 'AKTIF',
  foreign key (outlet_id) references outlet(outlet_id) on delete restrict,
  foreign key (jabatan_id) references jabatan(jabatan_id) on delete restrict
);
create index idx_karyawan_outlet_id on karyawan(outlet_id);
create index idx_karyawan_jabatan_id on karyawan(jabatan_id);

create table akun (
  akun_id uuid primary key,
  karyawan_id uuid unique,
  cafe_id uuid,
  outlet_id uuid,
  role_id uuid not null,
  username text not null unique,
  password_hash text,
  status_akun text not null default 'AKTIF',
  foreign key (karyawan_id) references karyawan(karyawan_id) on delete restrict,
  foreign key (cafe_id) references cafe(cafe_id) on delete restrict,
  foreign key (outlet_id) references outlet(outlet_id) on delete restrict,
  foreign key (role_id) references role(role_id) on delete restrict
);
create index idx_akun_cafe_id on akun(cafe_id);
create index idx_akun_outlet_id on akun(outlet_id);
create index idx_akun_role_id on akun(role_id);

create table jadwal_kerja (
  jadwal_id uuid primary key default gen_random_uuid(),
  karyawan_id uuid not null,
  tanggal_kerja date not null,
  nama_shift text not null,
  jam_mulai time not null,
  jam_selesai time not null,
  status_jadwal text not null,
  foreign key (karyawan_id) references karyawan(karyawan_id) on delete restrict
);
create index idx_jadwal_kerja_karyawan_id on jadwal_kerja(karyawan_id);

create table kehadiran (
  kehadiran_id uuid primary key default gen_random_uuid(),
  jadwal_id uuid not null unique,
  waktu_check_in timestamptz,
  waktu_check_out timestamptz,
  status_kehadiran text not null,
  keterangan text,
  foreign key (jadwal_id) references jadwal_kerja(jadwal_id) on delete restrict
);

create table penggajian (
  penggajian_id uuid primary key default gen_random_uuid(),
  karyawan_id uuid not null,
  periode_gaji date not null,
  jenis_perhitungan text not null,
  jumlah_shift integer not null,
  jumlah_jam numeric(6,2) not null,
  tarif_per_shift numeric(14,2) not null,
  tarif_per_jam numeric(14,2) not null,
  tunjangan numeric(14,2) not null default 0,
  potongan numeric(14,2) not null default 0,
  total_gaji numeric(14,2) not null,
  tanggal_pembayaran date,
  status_pembayaran text not null default 'BELUM_DIBAYAR',
  foreign key (karyawan_id) references karyawan(karyawan_id) on delete restrict
);
create index idx_penggajian_karyawan_id on penggajian(karyawan_id);

create table riwayat_jabatan (
  riwayat_jabatan_id uuid primary key default gen_random_uuid(),
  karyawan_id uuid not null,
  jabatan_id uuid not null,
  tanggal_mulai date not null,
  tanggal_selesai date,
  keterangan text,
  foreign key (karyawan_id) references karyawan(karyawan_id) on delete restrict,
  foreign key (jabatan_id) references jabatan(jabatan_id) on delete restrict
);
create index idx_riwayat_jabatan_karyawan_id on riwayat_jabatan(karyawan_id);
create index idx_riwayat_jabatan_jabatan_id on riwayat_jabatan(jabatan_id);

create table riwayat_penempatan_karyawan (
  riwayat_penempatan_id uuid primary key default gen_random_uuid(),
  karyawan_id uuid not null,
  outlet_id uuid not null,
  tanggal_mulai date not null,
  tanggal_selesai date,
  alasan_perpindahan text,
  akun_pengubah_id uuid not null,
  foreign key (karyawan_id) references karyawan(karyawan_id) on delete restrict,
  foreign key (outlet_id) references outlet(outlet_id) on delete restrict,
  foreign key (akun_pengubah_id) references akun(akun_id) on delete restrict
);
create index idx_riwayat_penempatan_karyawan_karyawan_id on riwayat_penempatan_karyawan(karyawan_id);
create index idx_riwayat_penempatan_karyawan_outlet_id on riwayat_penempatan_karyawan(outlet_id);
create index idx_riwayat_penempatan_karyawan_akun_pengubah_id on riwayat_penempatan_karyawan(akun_pengubah_id);

create table karyawan_keahlian (
  karyawan_keahlian_id uuid primary key default gen_random_uuid(),
  karyawan_id uuid not null,
  keahlian_id uuid not null,
  level_keahlian_id uuid not null,
  tanggal_penilaian date not null,
  keterangan text,
  unique (karyawan_id, keahlian_id),
  foreign key (karyawan_id) references karyawan(karyawan_id) on delete cascade,
  foreign key (keahlian_id) references keahlian(keahlian_id) on delete restrict,
  foreign key (level_keahlian_id) references level_keahlian(level_keahlian_id) on delete restrict
);
create index idx_karyawan_keahlian_karyawan_id on karyawan_keahlian(karyawan_id);
create index idx_karyawan_keahlian_keahlian_id on karyawan_keahlian(keahlian_id);
create index idx_karyawan_keahlian_level_keahlian_id on karyawan_keahlian(level_keahlian_id);

create table pengajuan_tukar_shift (
  tukar_shift_id uuid primary key default gen_random_uuid(),
  jadwal_asal_id uuid not null,
  jadwal_pengganti_id uuid not null,
  tanggal_pengajuan timestamptz not null default now(),
  status_pengajuan text not null default 'DIAJUKAN',
  akun_penyetuju_id uuid,
  catatan text,
  foreign key (jadwal_asal_id) references jadwal_kerja(jadwal_id) on delete restrict,
  foreign key (jadwal_pengganti_id) references jadwal_kerja(jadwal_id) on delete restrict,
  foreign key (akun_penyetuju_id) references akun(akun_id) on delete restrict
);
create index idx_pengajuan_tukar_shift_jadwal_asal_id on pengajuan_tukar_shift(jadwal_asal_id);
create index idx_pengajuan_tukar_shift_jadwal_pengganti_id on pengajuan_tukar_shift(jadwal_pengganti_id);
create index idx_pengajuan_tukar_shift_akun_penyetuju_id on pengajuan_tukar_shift(akun_penyetuju_id);

create table pengajuan_izin_cuti (
  pengajuan_izin_id uuid primary key default gen_random_uuid(),
  karyawan_id uuid not null,
  jenis_pengajuan text not null,
  tanggal_mulai date not null,
  tanggal_selesai date,
  alasan text,
  tanggal_pengajuan timestamptz not null default now(),
  status_pengajuan text not null default 'DIAJUKAN',
  akun_penyetuju_id uuid,
  tanggal_persetujuan timestamptz,
  catatan text,
  foreign key (karyawan_id) references karyawan(karyawan_id) on delete restrict,
  foreign key (akun_penyetuju_id) references akun(akun_id) on delete restrict
);
create index idx_pengajuan_izin_cuti_karyawan_id on pengajuan_izin_cuti(karyawan_id);
create index idx_pengajuan_izin_cuti_akun_penyetuju_id on pengajuan_izin_cuti(akun_penyetuju_id);

create table jatah_cuti_karyawan (
  jatah_cuti_id uuid primary key default gen_random_uuid(),
  karyawan_id uuid not null,
  tahun integer not null,
  jatah_awal integer not null,
  jumlah_terpakai integer not null,
  sisa_cuti integer not null,
  unique (karyawan_id, tahun),
  foreign key (karyawan_id) references karyawan(karyawan_id) on delete restrict
);
create index idx_jatah_cuti_karyawan_karyawan_id on jatah_cuti_karyawan(karyawan_id);

create table evaluasi_kinerja (
  evaluasi_id uuid primary key default gen_random_uuid(),
  karyawan_id uuid not null,
  akun_penilai_id uuid not null,
  tanggal_evaluasi date not null,
  periode_evaluasi text not null,
  nilai_kedisiplinan numeric(6,2) not null,
  nilai_tanggung_jawab numeric(6,2) not null,
  nilai_pelayanan numeric(6,2) not null,
  nilai_kerja_sama numeric(6,2) not null,
  nilai_keterampilan numeric(6,2) not null,
  catatan_evaluasi text,
  rekomendasi text,
  foreign key (karyawan_id) references karyawan(karyawan_id) on delete restrict,
  foreign key (akun_penilai_id) references akun(akun_id) on delete restrict
);
create index idx_evaluasi_kinerja_karyawan_id on evaluasi_kinerja(karyawan_id);
create index idx_evaluasi_kinerja_akun_penilai_id on evaluasi_kinerja(akun_penilai_id);

create table peserta_pelatihan (
  peserta_pelatihan_id uuid primary key default gen_random_uuid(),
  pelatihan_id uuid not null,
  karyawan_id uuid not null,
  status_keikutsertaan text not null,
  nilai numeric(6,2),
  keterangan text,
  unique (pelatihan_id, karyawan_id),
  foreign key (pelatihan_id) references pelatihan(pelatihan_id) on delete cascade,
  foreign key (karyawan_id) references karyawan(karyawan_id) on delete restrict
);
create index idx_peserta_pelatihan_pelatihan_id on peserta_pelatihan(pelatihan_id);
create index idx_peserta_pelatihan_karyawan_id on peserta_pelatihan(karyawan_id);


-- ===== 3. Modul menu dan bahan baku =====
create table kategori_menu (
  kategori_id uuid primary key default gen_random_uuid(),
  cafe_id uuid not null,
  nama_kategori text not null,
  deskripsi text,
  foreign key (cafe_id) references cafe(cafe_id) on delete restrict
);
create index idx_kategori_menu_cafe_id on kategori_menu(cafe_id);

create table menu (
  menu_id uuid primary key default gen_random_uuid(),
  kategori_id uuid not null,
  nama_menu text not null,
  deskripsi text,
  status_menu text not null default 'AKTIF',
  foreign key (kategori_id) references kategori_menu(kategori_id) on delete restrict
);
create index idx_menu_kategori_id on menu(kategori_id);

create table varian_menu (
  varian_id uuid primary key default gen_random_uuid(),
  menu_id uuid not null,
  nama_varian text not null,
  ukuran text,
  status_varian text not null default 'AKTIF',
  foreign key (menu_id) references menu(menu_id) on delete restrict
);
create index idx_varian_menu_menu_id on varian_menu(menu_id);

create table outlet_varian_menu (
  outlet_varian_id uuid primary key default gen_random_uuid(),
  outlet_id uuid not null,
  varian_id uuid not null,
  harga_jual numeric(14,2) not null,
  status_ketersediaan text not null default 'TERSEDIA',
  unique (outlet_id, varian_id),
  check (harga_jual >= 0),
  foreign key (outlet_id) references outlet(outlet_id) on delete restrict,
  foreign key (varian_id) references varian_menu(varian_id) on delete restrict
);
create index idx_outlet_varian_menu_outlet_id on outlet_varian_menu(outlet_id);
create index idx_outlet_varian_menu_varian_id on outlet_varian_menu(varian_id);

create table bahan_baku (
  bahan_id uuid primary key default gen_random_uuid(),
  cafe_id uuid not null,
  nama_bahan text not null,
  satuan_dasar text not null,
  status_bahan text not null default 'AKTIF',
  foreign key (cafe_id) references cafe(cafe_id) on delete restrict
);
create index idx_bahan_baku_cafe_id on bahan_baku(cafe_id);

create table resep (
  resep_id uuid primary key default gen_random_uuid(),
  varian_id uuid not null,
  nomor_versi integer not null,
  tanggal_mulai_berlaku date not null,
  status_resep text not null default 'AKTIF',
  unique (varian_id, nomor_versi),
  foreign key (varian_id) references varian_menu(varian_id) on delete restrict
);
create index idx_resep_varian_id on resep(varian_id);

create table detail_resep (
  detail_resep_id uuid primary key default gen_random_uuid(),
  resep_id uuid not null,
  bahan_id uuid not null,
  jumlah_bahan numeric(14,3) not null,
  unique (resep_id, bahan_id),
  foreign key (resep_id) references resep(resep_id) on delete cascade,
  foreign key (bahan_id) references bahan_baku(bahan_id) on delete restrict
);
create index idx_detail_resep_resep_id on detail_resep(resep_id);
create index idx_detail_resep_bahan_id on detail_resep(bahan_id);


-- ===== 4. Modul gudang dan pengadaan =====
create table cafe_supplier (
  cafe_id uuid,
  supplier_id uuid,
  status_kerja_sama text not null,
  primary key (cafe_id, supplier_id),
  foreign key (cafe_id) references cafe(cafe_id) on delete restrict,
  foreign key (supplier_id) references supplier(supplier_id) on delete restrict
);

create table stok (
  stok_id uuid primary key default gen_random_uuid(),
  gudang_id uuid not null,
  bahan_id uuid not null,
  jumlah_stok numeric(14,3) not null default 0,
  stok_minimum numeric(14,3) not null default 0,
  tanggal_pembaruan timestamptz not null default now(),
  unique (gudang_id, bahan_id),
  check (jumlah_stok >= 0),
  check (stok_minimum >= 0),
  foreign key (gudang_id) references gudang(gudang_id) on delete restrict,
  foreign key (bahan_id) references bahan_baku(bahan_id) on delete restrict
);
create index idx_stok_gudang_id on stok(gudang_id);
create index idx_stok_bahan_id on stok(bahan_id);

create table pengadaan (
  pengadaan_id uuid primary key default gen_random_uuid(),
  outlet_id uuid not null,
  supplier_id uuid not null,
  akun_pengaju_id uuid not null,
  akun_penyetuju_id uuid,
  tanggal_pengajuan timestamptz not null default now(),
  tanggal_persetujuan timestamptz,
  status_pengadaan text not null default 'DIAJUKAN',
  catatan text,
  foreign key (outlet_id) references outlet(outlet_id) on delete restrict,
  foreign key (supplier_id) references supplier(supplier_id) on delete restrict,
  foreign key (akun_pengaju_id) references akun(akun_id) on delete restrict,
  foreign key (akun_penyetuju_id) references akun(akun_id) on delete restrict
);
create index idx_pengadaan_outlet_id on pengadaan(outlet_id);
create index idx_pengadaan_supplier_id on pengadaan(supplier_id);
create index idx_pengadaan_akun_pengaju_id on pengadaan(akun_pengaju_id);
create index idx_pengadaan_akun_penyetuju_id on pengadaan(akun_penyetuju_id);

create table detail_pengadaan (
  detail_pengadaan_id uuid primary key default gen_random_uuid(),
  pengadaan_id uuid not null,
  bahan_id uuid not null,
  jumlah_dipesan numeric(14,3) not null,
  jumlah_diterima numeric(14,3) not null,
  harga_satuan numeric(14,2) not null,
  subtotal numeric(14,2) not null,
  foreign key (pengadaan_id) references pengadaan(pengadaan_id) on delete cascade,
  foreign key (bahan_id) references bahan_baku(bahan_id) on delete restrict
);
create index idx_detail_pengadaan_pengadaan_id on detail_pengadaan(pengadaan_id);
create index idx_detail_pengadaan_bahan_id on detail_pengadaan(bahan_id);


-- ===== 5. Modul area, fasilitas, dan reservasi =====
create table area_outlet (
  area_id uuid primary key default gen_random_uuid(),
  outlet_id uuid not null,
  nama_area text not null,
  jenis_area text not null,
  menggunakan_ac boolean not null,
  status_merokok text not null,
  kapasitas integer not null,
  deskripsi text,
  status_area text not null default 'AKTIF',
  foreign key (outlet_id) references outlet(outlet_id) on delete restrict
);
create index idx_area_outlet_outlet_id on area_outlet(outlet_id);

create table ruangan (
  ruangan_id uuid primary key default gen_random_uuid(),
  outlet_id uuid not null,
  nama_ruangan text not null,
  jenis_ruangan text not null,
  kapasitas integer not null,
  harga_sewa numeric(14,2),
  deskripsi text,
  status_ruangan text not null default 'AKTIF',
  foreign key (outlet_id) references outlet(outlet_id) on delete restrict
);
create index idx_ruangan_outlet_id on ruangan(outlet_id);

create table outlet_fasilitas (
  outlet_fasilitas_id uuid primary key default gen_random_uuid(),
  outlet_id uuid not null,
  fasilitas_id uuid not null,
  status_ketersediaan text not null default 'TERSEDIA',
  jumlah integer not null,
  keterangan text,
  unique (outlet_id, fasilitas_id),
  foreign key (outlet_id) references outlet(outlet_id) on delete cascade,
  foreign key (fasilitas_id) references fasilitas(fasilitas_id) on delete restrict
);
create index idx_outlet_fasilitas_outlet_id on outlet_fasilitas(outlet_id);
create index idx_outlet_fasilitas_fasilitas_id on outlet_fasilitas(fasilitas_id);

create table ruangan_fasilitas (
  ruangan_fasilitas_id uuid primary key default gen_random_uuid(),
  ruangan_id uuid not null,
  fasilitas_id uuid not null,
  status_ketersediaan text not null default 'TERSEDIA',
  jumlah integer not null,
  keterangan text,
  unique (ruangan_id, fasilitas_id),
  foreign key (ruangan_id) references ruangan(ruangan_id) on delete cascade,
  foreign key (fasilitas_id) references fasilitas(fasilitas_id) on delete restrict
);
create index idx_ruangan_fasilitas_ruangan_id on ruangan_fasilitas(ruangan_id);
create index idx_ruangan_fasilitas_fasilitas_id on ruangan_fasilitas(fasilitas_id);

create table foto_ruangan (
  foto_id uuid primary key default gen_random_uuid(),
  ruangan_id uuid not null,
  url_foto text,
  keterangan_foto text,
  foto_utama boolean not null,
  foreign key (ruangan_id) references ruangan(ruangan_id) on delete cascade
);
create index idx_foto_ruangan_ruangan_id on foto_ruangan(ruangan_id);

create table meja (
  meja_id uuid primary key default gen_random_uuid(),
  area_id uuid not null,
  nomor_meja integer not null,
  kode_qr text not null unique,
  kapasitas integer not null,
  status_meja text not null default 'TERSEDIA',
  foreign key (area_id) references area_outlet(area_id) on delete restrict
);
create index idx_meja_area_id on meja(area_id);


-- ===== 6. Modul pelanggan, pesanan, dan pembayaran =====
create table pelanggan (
  pelanggan_id uuid primary key default gen_random_uuid(),
  tipe_pelanggan_id uuid not null,
  nama_pelanggan text,
  nomor_telepon text,
  email text,
  tanggal_daftar timestamptz not null default now(),
  status_pelanggan text not null default 'AKTIF',
  foreign key (tipe_pelanggan_id) references tipe_pelanggan(tipe_pelanggan_id) on delete restrict
);
create index idx_pelanggan_tipe_pelanggan_id on pelanggan(tipe_pelanggan_id);


-- ===== 7. Modul promosi dan ulasan =====
create table promo (
  promo_id uuid primary key default gen_random_uuid(),
  cafe_id uuid not null,
  nama_promo text not null,
  jenis_diskon text not null,
  nilai_diskon numeric(14,2) not null,
  tanggal_mulai date not null,
  tanggal_selesai date,
  syarat_ketentuan text,
  status_promo text not null default 'AKTIF',
  foreign key (cafe_id) references cafe(cafe_id) on delete restrict
);
create index idx_promo_cafe_id on promo(cafe_id);

create table promo_menu (
  promo_menu_id uuid primary key default gen_random_uuid(),
  promo_id uuid not null,
  menu_id uuid not null,
  unique (promo_id, menu_id),
  foreign key (promo_id) references promo(promo_id) on delete cascade,
  foreign key (menu_id) references menu(menu_id) on delete restrict
);
create index idx_promo_menu_promo_id on promo_menu(promo_id);
create index idx_promo_menu_menu_id on promo_menu(menu_id);

create table promo_tipe_pelanggan (
  promo_tipe_id uuid primary key default gen_random_uuid(),
  promo_id uuid not null,
  tipe_pelanggan_id uuid not null,
  unique (promo_id, tipe_pelanggan_id),
  foreign key (promo_id) references promo(promo_id) on delete cascade,
  foreign key (tipe_pelanggan_id) references tipe_pelanggan(tipe_pelanggan_id) on delete restrict
);
create index idx_promo_tipe_pelanggan_promo_id on promo_tipe_pelanggan(promo_id);
create index idx_promo_tipe_pelanggan_tipe_pelanggan_id on promo_tipe_pelanggan(tipe_pelanggan_id);


-- ===== 8. Modul keuangan =====
create table pengeluaran_operasional (
  pengeluaran_id uuid primary key default gen_random_uuid(),
  cafe_id uuid not null,
  outlet_id uuid,
  akun_pencatat_id uuid not null,
  kategori_pengeluaran_id uuid not null,
  jenis_pengeluaran text not null,
  nominal numeric(14,2) not null,
  tanggal_pengeluaran date not null,
  nomor_bukti text,
  tanggal_jatuh_tempo date,
  status_pengeluaran text not null,
  status_persetujuan text not null,
  akun_penyetuju_id uuid,
  tanggal_persetujuan timestamptz,
  deskripsi text,
  foreign key (cafe_id) references cafe(cafe_id) on delete restrict,
  foreign key (outlet_id) references outlet(outlet_id) on delete restrict,
  foreign key (akun_pencatat_id) references akun(akun_id) on delete restrict,
  foreign key (kategori_pengeluaran_id) references kategori_pengeluaran(kategori_pengeluaran_id) on delete restrict,
  foreign key (akun_penyetuju_id) references akun(akun_id) on delete restrict
);
create index idx_pengeluaran_operasional_cafe_id on pengeluaran_operasional(cafe_id);
create index idx_pengeluaran_operasional_outlet_id on pengeluaran_operasional(outlet_id);
create index idx_pengeluaran_operasional_akun_pencatat_id on pengeluaran_operasional(akun_pencatat_id);
create index idx_pengeluaran_operasional_kategori_pengeluaran_id on pengeluaran_operasional(kategori_pengeluaran_id);
create index idx_pengeluaran_operasional_akun_penyetuju_id on pengeluaran_operasional(akun_penyetuju_id);

create table pengaturan_biaya_cafe (
  pengaturan_biaya_id uuid primary key default gen_random_uuid(),
  cafe_id uuid not null,
  tarif_pajak numeric(5,2) not null,
  tarif_layanan numeric(5,2) not null,
  berlaku_mulai date not null,
  berlaku_sampai date,
  status_pengaturan text not null default 'AKTIF',
  foreign key (cafe_id) references cafe(cafe_id) on delete restrict
);
create index idx_pengaturan_biaya_cafe_cafe_id on pengaturan_biaya_cafe(cafe_id);


-- ===== 9. Modul sistem dan hak akses =====
create table notifikasi (
  notifikasi_id uuid primary key default gen_random_uuid(),
  akun_id uuid not null,
  jenis_notifikasi text not null,
  judul text not null,
  isi text not null,
  waktu_dibuat timestamptz not null default now(),
  status_dibaca boolean not null default false,
  referensi_id uuid,
  foreign key (akun_id) references akun(akun_id) on delete restrict
);
create index idx_notifikasi_akun_id on notifikasi(akun_id);


-- ===== 1. Modul manajemen cafe dan outlet =====
create table riwayat_lokasi_outlet (
  riwayat_lokasi_id uuid primary key default gen_random_uuid(),
  outlet_id uuid not null,
  nama_lokasi text not null,
  alamat_lokasi text not null,
  tanggal_mulai date not null,
  tanggal_selesai date,
  keterangan text,
  akun_pengubah_id uuid not null,
  foreign key (outlet_id) references outlet(outlet_id) on delete restrict,
  foreign key (akun_pengubah_id) references akun(akun_id) on delete restrict
);
create index idx_riwayat_lokasi_outlet_outlet_id on riwayat_lokasi_outlet(outlet_id);
create index idx_riwayat_lokasi_outlet_akun_pengubah_id on riwayat_lokasi_outlet(akun_pengubah_id);

create table penutupan_sementara_outlet (
  penutupan_id uuid primary key default gen_random_uuid(),
  outlet_id uuid not null,
  tanggal_mulai date not null,
  tanggal_selesai date,
  alasan_penutupan text,
  status_penutupan text not null,
  akun_pencatat_id uuid not null,
  foreign key (outlet_id) references outlet(outlet_id) on delete restrict,
  foreign key (akun_pencatat_id) references akun(akun_id) on delete restrict
);
create index idx_penutupan_sementara_outlet_outlet_id on penutupan_sementara_outlet(outlet_id);
create index idx_penutupan_sementara_outlet_akun_pencatat_id on penutupan_sementara_outlet(akun_pencatat_id);


-- ===== 5. Modul area, fasilitas, dan reservasi =====
create table reservasi (
  reservasi_id uuid primary key default gen_random_uuid(),
  pelanggan_id uuid,
  outlet_id uuid not null,
  nama_pemesan text not null,
  nomor_telepon text,
  tanggal_reservasi date not null,
  jam_mulai time not null,
  jam_selesai time not null,
  jumlah_tamu integer not null,
  status_reservasi text not null,
  catatan text,
  foreign key (pelanggan_id) references pelanggan(pelanggan_id) on delete restrict,
  foreign key (outlet_id) references outlet(outlet_id) on delete restrict
);
create index idx_reservasi_pelanggan_id on reservasi(pelanggan_id);
create index idx_reservasi_outlet_id on reservasi(outlet_id);

create table detail_reservasi (
  detail_reservasi_id uuid primary key default gen_random_uuid(),
  reservasi_id uuid not null,
  meja_id uuid,
  ruangan_id uuid,
  check ((meja_id is not null) <> (ruangan_id is not null)),
  foreign key (reservasi_id) references reservasi(reservasi_id) on delete cascade,
  foreign key (meja_id) references meja(meja_id) on delete restrict,
  foreign key (ruangan_id) references ruangan(ruangan_id) on delete restrict
);
create index idx_detail_reservasi_reservasi_id on detail_reservasi(reservasi_id);
create index idx_detail_reservasi_meja_id on detail_reservasi(meja_id);
create index idx_detail_reservasi_ruangan_id on detail_reservasi(ruangan_id);


-- ===== 6. Modul pelanggan, pesanan, dan pembayaran =====
create table pesanan (
  pesanan_id uuid primary key default gen_random_uuid(),
  outlet_id uuid not null,
  meja_id uuid,
  pelanggan_id uuid,
  promo_id uuid,
  nama_pelanggan text,
  nomor_telepon text,
  jenis_pesanan text not null default 'DINE_IN',
  nomor_antrean integer,
  waktu_pesanan timestamptz not null default now(),
  status_pesanan text not null default 'MENUNGGU',
  check (status_pesanan in ('MENUNGGU','DIBAYAR','DIPROSES','SELESAI')),
  foreign key (outlet_id) references outlet(outlet_id) on delete restrict,
  foreign key (meja_id) references meja(meja_id) on delete restrict,
  foreign key (pelanggan_id) references pelanggan(pelanggan_id) on delete restrict,
  foreign key (promo_id) references promo(promo_id) on delete restrict
);
create index idx_pesanan_outlet_id on pesanan(outlet_id);
create index idx_pesanan_meja_id on pesanan(meja_id);
create index idx_pesanan_pelanggan_id on pesanan(pelanggan_id);
create index idx_pesanan_promo_id on pesanan(promo_id);

create table detail_pesanan (
  detail_pesanan_id uuid primary key default gen_random_uuid(),
  pesanan_id uuid not null,
  varian_id uuid not null,
  harga_saat_transaksi numeric(14,2) not null,
  jumlah integer not null,
  nominal_diskon numeric(14,2) not null default 0,
  subtotal numeric(14,2) not null,
  kustomisasi text,
  status_item text not null default 'MENUNGGU',
  check (jumlah between 1 and 20),
  check (harga_saat_transaksi >= 0),
  foreign key (pesanan_id) references pesanan(pesanan_id) on delete restrict,
  foreign key (varian_id) references varian_menu(varian_id) on delete restrict
);
create index idx_detail_pesanan_pesanan_id on detail_pesanan(pesanan_id);
create index idx_detail_pesanan_varian_id on detail_pesanan(varian_id);

create table pembayaran (
  pembayaran_id uuid primary key default gen_random_uuid(),
  pesanan_id uuid not null unique,
  subtotal numeric(14,2) not null,
  total_diskon numeric(14,2) not null default 0,
  pajak numeric(14,2) not null default 0,
  biaya_layanan numeric(14,2) not null default 0,
  total_pembayaran numeric(14,2) not null,
  metode_pembayaran text not null,
  nomor_referensi text,
  waktu_pembayaran timestamptz,
  status_pembayaran text not null default 'MENUNGGU',
  check (metode_pembayaran in ('QRIS','TUNAI')),
  check (status_pembayaran in ('MENUNGGU','LUNAS')),
  foreign key (pesanan_id) references pesanan(pesanan_id) on delete restrict
);


-- ===== 7. Modul promosi dan ulasan =====
create table review (
  review_id uuid primary key default gen_random_uuid(),
  pelanggan_id uuid,
  outlet_id uuid not null,
  pesanan_id uuid,
  rating_keseluruhan smallint not null,
  komentar text,
  tanggal_review timestamptz not null default now(),
  status_review text not null default 'TAMPIL',
  check (rating_keseluruhan between 1 and 5),
  foreign key (pelanggan_id) references pelanggan(pelanggan_id) on delete restrict,
  foreign key (outlet_id) references outlet(outlet_id) on delete restrict,
  foreign key (pesanan_id) references pesanan(pesanan_id) on delete restrict
);
create index idx_review_pelanggan_id on review(pelanggan_id);
create index idx_review_outlet_id on review(outlet_id);
create index idx_review_pesanan_id on review(pesanan_id);

create table detail_review (
  detail_review_id uuid primary key default gen_random_uuid(),
  review_id uuid not null,
  aspek_penilaian text not null,
  rating smallint not null,
  komentar_aspek text,
  check (rating between 1 and 5),
  foreign key (review_id) references review(review_id) on delete cascade
);
create index idx_detail_review_review_id on detail_review(review_id);


-- ===== 4. Modul gudang dan pengadaan =====
create table mutasi_stok (
  mutasi_id uuid primary key default gen_random_uuid(),
  gudang_id uuid not null,
  bahan_id uuid not null,
  detail_pesanan_id uuid,
  jenis_mutasi text not null,
  jumlah_mutasi numeric(14,3) not null,
  stok_sebelum numeric(14,3) not null,
  stok_sesudah numeric(14,3) not null,
  tanggal_mutasi timestamptz not null default now(),
  akun_pencatat_id uuid not null,
  alasan text,
  check (jenis_mutasi in ('STOK_MASUK','PENYESUAIAN','PEMAKAIAN')),
  foreign key (gudang_id) references gudang(gudang_id) on delete restrict,
  foreign key (bahan_id) references bahan_baku(bahan_id) on delete restrict,
  foreign key (detail_pesanan_id) references detail_pesanan(detail_pesanan_id) on delete restrict,
  foreign key (akun_pencatat_id) references akun(akun_id) on delete restrict
);
create index idx_mutasi_stok_gudang_id on mutasi_stok(gudang_id);
create index idx_mutasi_stok_bahan_id on mutasi_stok(bahan_id);
create index idx_mutasi_stok_detail_pesanan_id on mutasi_stok(detail_pesanan_id);
create index idx_mutasi_stok_akun_pencatat_id on mutasi_stok(akun_pencatat_id);
