-- Demo data that mirrors the app's mock seed (12 menus, 5 ingredients, 10 tables). Safe to run once; does nothing if a cafe already exists.
-- Staff accounts are separate: create the Auth users first, then run link_staff.sql.
do $$
declare
  v_kc uuid; v_jc uuid; v_cafe uuid; v_outlet uuid; v_gudang uuid; v_area uuid; v_menu uuid; v_var uuid; v_kat uuid;
  v_kasir uuid; v_barista uuid; v_pemilik uuid; v_bahan uuid; m record; b record; i int;
begin
  if exists (select 1 from cafe) then raise notice 'seed skipped: cafe already exists'; return; end if;

  insert into kategori_cafe (nama_kategori) values ('Coffee Shop') returning kategori_cafe_id into v_kc;
  insert into jenis_cafe (nama_jenis) values ('Self Order') returning jenis_cafe_id into v_jc;
  insert into cafe (kategori_cafe_id, jenis_cafe_id, nama_cafe, alamat, nomor_telepon, email, status_cafe)
    values (v_kc, v_jc, 'MUD.CO', 'Surakarta', '0271-000000', 'halo@mud.co', 'AKTIF') returning cafe_id into v_cafe;
  insert into outlet (cafe_id, nama_outlet, jenis_outlet, alamat, nomor_telepon) values (v_cafe, 'MUD.CO Pusat', 'Dine-in', 'Surakarta', '0271-000000') returning outlet_id into v_outlet;
  insert into gudang (outlet_id, nama_gudang, lokasi_gudang) values (v_outlet, 'Gudang Pusat', 'Belakang') returning gudang_id into v_gudang;
  insert into area_outlet (outlet_id, nama_area, jenis_area, menggunakan_ac, status_merokok, kapasitas)
    values (v_outlet, 'Indoor', 'Indoor', true, 'NON_MEROKOK', 40) returning area_id into v_area;
  -- kode_qr is what the printed QR carries: random and unique per table, so table numbers cannot be guessed. Read it back with: select nomor_meja, kode_qr from meja;
  for i in 1..10 loop
    insert into meja (area_id, nomor_meja, kode_qr, kapasitas) values (v_area, i, 'mud-' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 12), 4);
  end loop;
  insert into pengaturan_biaya_cafe (cafe_id, tarif_pajak, tarif_layanan, berlaku_mulai) values (v_cafe, 0, 0, current_date - 1); -- 0 %: totals equal the sum of the items, like the FSD mockups

  insert into role (nama_role, deskripsi) values ('KASIR', 'Konfirmasi pembayaran, cetak nota') returning role_id into v_kasir;
  insert into role (nama_role, deskripsi) values ('BARISTA', 'Antrean dan status pesanan') returning role_id into v_barista;
  insert into role (nama_role, deskripsi) values ('PEMILIK', 'Menu, stok, laporan') returning role_id into v_pemilik;
  insert into hak_akses (nama_hak_akses, modul) values
    ('pesanan.lihat','pesanan'), ('pembayaran.konfirmasi','pembayaran'), ('nota.cetak','pembayaran'), ('pesanan.ubah_status','pesanan'),
    ('menu.kelola','menu'), ('stok.kelola','stok'), ('laporan.lihat','keuangan');
  insert into role_hak_akses (role_id, hak_akses_id) select v_kasir,   hak_akses_id from hak_akses where nama_hak_akses in ('pesanan.lihat','pembayaran.konfirmasi','nota.cetak');
  insert into role_hak_akses (role_id, hak_akses_id) select v_barista, hak_akses_id from hak_akses where nama_hak_akses in ('pesanan.lihat','pesanan.ubah_status');
  insert into role_hak_akses (role_id, hak_akses_id) select v_pemilik, hak_akses_id from hak_akses where nama_hak_akses in ('menu.kelola','stok.kelola','laporan.lihat');

  for m in select * from (values
    ('Americano Series','Americano',15000,true),('Americano Series','Berrycano',20000,true),('Americano Series','Orange Americano',18000,true),
    ('Latte Series','Aren Latte',18000,true),('Latte Series','Vanilla Latte',22000,true),('Latte Series','Butterscotch Latte',19000,true),('Latte Series','Caramel Latte',18000,true),
    ('Non-Kopi','Matcha Latte',18000,true),('Non-Kopi','Air Mineral',4000,true),
    ('Makanan','Croissant',12000,true),('Makanan','Brownies',16000,true),('Makanan','Cheesecake',22000,false)
  ) as t(kategori, nama, harga, tersedia) loop
    select kategori_id into v_kat from kategori_menu where cafe_id = v_cafe and nama_kategori = m.kategori;
    if v_kat is null then insert into kategori_menu (cafe_id, nama_kategori) values (v_cafe, m.kategori) returning kategori_id into v_kat; end if;
    insert into menu (kategori_id, nama_menu) values (v_kat, m.nama) returning menu_id into v_menu;
    insert into varian_menu (menu_id, nama_varian, ukuran) values (v_menu, 'Regular', 'Regular') returning varian_id into v_var;
    insert into outlet_varian_menu (outlet_id, varian_id, harga_jual, status_ketersediaan) values (v_outlet, v_var, m.harga, case when m.tersedia then 'TERSEDIA' else 'HABIS' end);
  end loop;

  for b in select * from (values ('Biji Kopi','gram',2000,1000),('Susu','ml',2500,3000),('Gula Aren','ml',1200,500),('Sirup Vanila','ml',800,300),('Cup 16oz','pcs',40,50)) as t(nama, satuan, stok, minimum) loop
    insert into bahan_baku (cafe_id, nama_bahan, satuan_dasar) values (v_cafe, b.nama, b.satuan) returning bahan_id into v_bahan;
    insert into stok (gudang_id, bahan_id, jumlah_stok, stok_minimum) values (v_gudang, v_bahan, b.stok, b.minimum);
  end loop;
end $$;
