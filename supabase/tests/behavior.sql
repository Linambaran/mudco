\set ON_ERROR_STOP 1
insert into auth.users(id) values ('00000000-0000-0000-0000-00000000000a'),('00000000-0000-0000-0000-00000000000b'),('00000000-0000-0000-0000-00000000000c');
-- link_staff.sql keys on e-mail; the stub auth.users has no e-mail column, so add it for the test
alter table auth.users add column email text;
update auth.users set email = case id when '00000000-0000-0000-0000-00000000000a' then 'kasir@mudco.local' when '00000000-0000-0000-0000-00000000000b' then 'barista@mudco.local' else 'pemilik@mudco.local' end;
\i supabase/link_staff.sql
\i supabase/link_staff.sql
do $$
declare
  kasir uuid := '00000000-0000-0000-0000-00000000000a'; barista uuid := '00000000-0000-0000-0000-00000000000b'; pemilik uuid := '00000000-0000-0000-0000-00000000000c';
  kode text; kode2 text; kode3 text; americano uuid; cheese uuid; gudang uuid; susu uuid; r jsonb; r2 jsonb; n int; msg text; oid1 uuid; oid2 uuid;
  procedure_dummy int;
begin
  assert (select count(*) from akun) = 3, 'link_staff: 3 akun (idempotent)';
  select kode_qr into kode from meja where nomor_meja = 3; select kode_qr into kode2 from meja where nomor_meja = 4;
  select varian_id into americano from varian_menu vm join menu m on m.menu_id = vm.menu_id where m.nama_menu = 'Americano';
  select varian_id into cheese from varian_menu vm join menu m on m.menu_id = vm.menu_id where m.nama_menu = 'Cheesecake';
  select gudang_id into gudang from gudang; select bahan_id into susu from bahan_baku where nama_bahan = 'Susu';

  -- ===== anon (customer) =====
  perform set_config('role', 'anon', true); perform set_config('request.jwt.claim.sub', '', true);
  select count(*) into n from menu; assert n = 12, 'anon sees 12 menus';
  begin perform 1 from meja; assert false, 'anon must not read meja'; exception when insufficient_privilege then null; end;
  begin perform 1 from pesanan; assert false, 'anon must not read pesanan'; exception when insufficient_privilege then null; end;
  begin insert into pesanan(outlet_id) select outlet_id from outlet; assert false, 'anon must not insert pesanan'; exception when insufficient_privilege then null; end;
  assert (cari_meja(kode)->>'nomor_meja')::int = 3, 'cari_meja';
  begin perform cari_meja('salah'); assert false; exception when others then assert sqlerrm like 'ERR-VAL-01:%', sqlerrm; end;
  begin perform buat_pesanan(kode, 'TUNAI', '[]'); assert false; exception when others then assert sqlerrm like 'ERR-VAL-03:%', sqlerrm; end;
  begin perform buat_pesanan('salah', 'TUNAI', jsonb_build_array(jsonb_build_object('varian_id', americano, 'jumlah', 1))); assert false; exception when others then assert sqlerrm like 'ERR-VAL-01:%', sqlerrm; end;
  begin perform buat_pesanan(kode, 'DANA', jsonb_build_array(jsonb_build_object('varian_id', americano, 'jumlah', 1))); assert false; exception when others then assert sqlerrm like 'ERR-VAL-06:%', sqlerrm; end;
  begin perform buat_pesanan(kode, 'TUNAI', jsonb_build_array(jsonb_build_object('varian_id', americano, 'jumlah', 21))); assert false; exception when others then assert sqlerrm like 'ERR-VAL-02:%', sqlerrm; end;
  begin perform buat_pesanan(kode, 'TUNAI', jsonb_build_array(jsonb_build_object('varian_id', americano, 'jumlah', 1.5))); assert false; exception when others then assert sqlerrm like 'ERR-VAL-02:%', sqlerrm; end;
  begin perform buat_pesanan(kode, 'TUNAI', jsonb_build_array(jsonb_build_object('varian_id', cheese, 'jumlah', 1))); assert false; exception when others then assert sqlerrm = 'ERR-VAL-04: Menu Cheesecake sedang habis, silakan hapus dari keranjang', sqlerrm; end;
  begin perform buat_pesanan(kode, 'TUNAI', jsonb_build_array(jsonb_build_object('varian_id', gen_random_uuid(), 'jumlah', 1))); assert false; exception when others then assert sqlerrm like 'ERR-REQ-02:%', sqlerrm; end;
  begin perform buat_pesanan(kode, 'TUNAI', jsonb_build_array(jsonb_build_object('varian_id', 'bukan-uuid', 'jumlah', 1))); assert false; exception when others then assert sqlerrm like 'ERR-REQ-01:%', sqlerrm; end;
  r  := buat_pesanan(kode, 'TUNAI', jsonb_build_array(jsonb_build_object('varian_id', americano, 'jumlah', 2, 'harga', 1))); -- client price is ignored
  assert (r->>'total_pembayaran')::numeric = 30000 and (r->>'nomor_antrean')::int = 1 and r->>'status_pesanan' = 'MENUNGGU', r::text;
  begin perform buat_pesanan(kode, 'QRIS', jsonb_build_array(jsonb_build_object('varian_id', americano, 'jumlah', 1))); assert false; exception when others then assert sqlerrm like 'ERR-BIZ-04:%', sqlerrm; end; -- table hold: first order unpaid
  r2 := buat_pesanan(kode2, 'QRIS', jsonb_build_array(jsonb_build_object('varian_id', americano, 'jumlah', 1))); -- another table is not blocked
  assert (r2->>'nomor_antrean')::int = 2, 'queue number increments';
  oid1 := (r->>'pesanan_id')::uuid; oid2 := (r2->>'pesanan_id')::uuid;
  assert (lihat_pesanan(oid1)->>'status_pesanan') = 'MENUNGGU' and jsonb_array_length(lihat_pesanan(oid1)->'items') = 1, 'lihat_pesanan';
  begin perform lihat_pesanan(gen_random_uuid()); assert false; exception when others then assert sqlerrm like 'ERR-BIZ-01:%', sqlerrm; end;
  begin perform konfirmasi_pembayaran(oid1); assert false; exception when insufficient_privilege then null; end; -- anon cannot even call it

  -- ===== kasir / barista =====
  perform set_config('request.jwt.claim.sub', kasir::text, true); perform set_config('role', 'authenticated', true);
  select count(*) into n from pesanan; assert n = 2, 'kasir sees 2 orders';
  assert (select count(*) from notifikasi) = 2, 'kasir got 2 notifications, not the barista ones';
  begin update pesanan set status_pesanan = 'SELESAI'; assert false; exception when insufficient_privilege then null; end;
  begin perform ubah_status_pesanan(oid1, 'DIPROSES'); assert false; exception when others then assert sqlerrm like 'ERR-AUTH-04:%', sqlerrm; end;
  r := konfirmasi_pembayaran(oid1); assert r->>'status_pesanan' = 'DIBAYAR';
  begin perform konfirmasi_pembayaran(oid1); assert false; exception when others then assert sqlerrm like 'ERR-BIZ-02:%', sqlerrm; end;
  assert (select status_pembayaran from pembayaran where pesanan_id = oid1) = 'LUNAS' and (select waktu_pembayaran from pembayaran where pesanan_id = oid1) is not null, 'payment LUNAS';
  assert (select count(*) from akun) = 1, 'kasir sees only own akun';

  perform set_config('request.jwt.claim.sub', barista::text, true);
  assert (select count(*) from pesanan) = 1, 'barista sees only paid orders';
  assert (select count(*) from pembayaran) = 0, 'barista does not see payments';
  assert (select count(*) from notifikasi) = 1, 'barista got the paid notification';
  begin perform konfirmasi_pembayaran(oid2); assert false; exception when others then assert sqlerrm like 'ERR-AUTH-04:%', sqlerrm; end;
  begin perform ubah_status_pesanan(oid2, 'DIPROSES'); assert false; exception when others then assert sqlerrm like 'ERR-BIZ-01:%', sqlerrm; end; -- unpaid order is invisible
  begin perform ubah_status_pesanan(oid1, 'SELESAI'); assert false; exception when others then assert sqlerrm like 'ERR-BIZ-03:%', sqlerrm; end;
  begin perform ubah_status_pesanan(oid1, 'BATAL'); assert false; exception when others then assert sqlerrm like 'ERR-BIZ-03:%', sqlerrm; end;
  perform ubah_status_pesanan(oid1, 'DIPROSES');
  begin perform ubah_status_pesanan(oid1, 'DIPROSES'); assert false; exception when others then assert sqlerrm like 'ERR-SYS-05:%', sqlerrm; end;
  perform ubah_status_pesanan(oid1, 'SELESAI');
  assert (select status_item from detail_pesanan where pesanan_id = oid1 limit 1) = 'SELESAI', 'status_item follows';

  -- ===== pemilik =====
  perform set_config('request.jwt.claim.sub', pemilik::text, true);
  assert (select count(*) from stok) = 5 and (select count(*) from v_stok_menipis) = 2, 'stok + low stock view (Susu, Cup)';
  assert (select count(*) from pesanan) = 2 and (select count(*) from akun) = 3, 'owner reads orders and accounts';
  begin perform konfirmasi_pembayaran(oid2); assert false; exception when others then assert sqlerrm like 'ERR-AUTH-04:%', sqlerrm; end; -- BR: owner has no cashier rights
  begin perform catat_stok(gudang, susu, 'STOK_MASUK', 0); assert false; exception when others then assert sqlerrm like 'ERR-VAL-11:%', sqlerrm; end;
  begin perform catat_stok(gudang, susu, 'PENYESUAIAN', -1); assert false; exception when others then assert sqlerrm like 'ERR-VAL-11:%', sqlerrm; end;
  begin perform catat_stok(gudang, susu, 'LAIN', 1); assert false; exception when others then assert sqlerrm like 'ERR-REQ-01:%', sqlerrm; end;
  begin perform catat_stok(gudang, gen_random_uuid(), 'STOK_MASUK', 1); assert false; exception when others then assert sqlerrm like 'ERR-REQ-02:%', sqlerrm; end;
  r := catat_stok(gudang, susu, 'STOK_MASUK', 1000, 'beli');  assert (r->>'jumlah_stok')::numeric = 3500 and not (r->>'menipis')::boolean, r::text;
  r := catat_stok(gudang, susu, 'PENYESUAIAN', 4000, 'opname'); assert (r->>'jumlah_stok')::numeric = 4000 and not (r->>'menipis')::boolean, r::text;
  assert (select count(*) from v_stok_menipis) = 1, 'Susu no longer low';
  select count(*) into n from mutasi_stok where bahan_id = susu and stok_sebelum is not null; assert n = 2, 'two mutasi rows';
  assert (select jumlah_mutasi from mutasi_stok where bahan_id = susu order by tanggal_mutasi desc, stok_sesudah desc limit 1) = 500, 'delta of the adjustment (3500 -> 4000)';
  assert (select akun_pencatat_id from mutasi_stok limit 1) = pemilik, 'recorded by the owner';
  perform set_stok_minimum(gudang, susu, 123); assert (select stok_minimum from stok where bahan_id = susu) = 123, 'set_stok_minimum updates';
  begin perform set_stok_minimum(gudang, susu, -1); assert false; exception when others then assert sqlerrm like 'ERR-VAL-10:%', sqlerrm; end;
  begin insert into bahan_baku (cafe_id, nama_bahan, satuan_dasar) select cafe_id, 'x', 'Gram' from bahan_baku limit 1; assert false; exception when check_violation then null; end;
  begin update stok set jumlah_stok = 9; assert false; exception when insufficient_privilege then null; end; -- direct stock edits bypass history
  begin update stok set jumlah_stok = -1 where false; exception when others then null; end;
  update outlet_varian_menu set harga_jual = 16000 where varian_id = americano;                              -- owner edits master data directly
  perform set_config('role', 'anon', true); perform set_config('request.jwt.claim.sub', '', true);
  r := buat_pesanan(kode, 'TUNAI', jsonb_build_array(jsonb_build_object('varian_id', americano, 'jumlah', 1)));
  assert (r->>'total_pembayaran')::numeric = 16000 and (r->>'nomor_antrean')::int = 3, 'new price applies to new orders';
  execute 'reset role';
  assert (select harga_saat_transaksi from detail_pesanan where pesanan_id = oid1) = 15000, 'old order keeps its price snapshot';
  assert (select count(*) from pg_publication_tables where pubname = 'supabase_realtime') = 5, 'realtime publication has 5 tables';
  begin insert into stok (gudang_id, bahan_id, jumlah_stok) values (gudang, susu, -5); assert false; exception when unique_violation or check_violation then null; end;
  begin insert into detail_pesanan (pesanan_id, varian_id, harga_saat_transaksi, jumlah, subtotal) values (oid1, americano, 1, 21, 1); assert false; exception when check_violation then null; end;
  -- ===== table hold, kasir cancel, expiry =====
  perform set_config('role', 'anon', true); perform set_config('request.jwt.claim.sub', '', true);
  begin perform buat_pesanan(kode2, 'TUNAI', jsonb_build_array(jsonb_build_object('varian_id', americano, 'jumlah', 1))); assert false; exception when others then assert sqlerrm like 'ERR-BIZ-04:%', sqlerrm; end; -- table 4: oid2 unpaid
  execute 'reset role';
  perform set_config('request.jwt.claim.sub', kasir::text, true); perform set_config('role', 'authenticated', true);
  begin perform batalkan_pesanan(oid1); assert false; exception when others then assert sqlerrm like 'ERR-BIZ-02:%', sqlerrm; end; -- already paid
  r := batalkan_pesanan(oid2); assert r->>'status_pesanan' = 'BATAL', r::text;
  begin perform batalkan_pesanan(oid2); assert false; exception when others then assert sqlerrm like 'ERR-BIZ-05:%', sqlerrm; end;
  begin perform konfirmasi_pembayaran(oid2); assert false; exception when others then assert sqlerrm like 'ERR-BIZ-05:%', sqlerrm; end;
  assert (select status_pembayaran from pembayaran where pesanan_id = oid2) = 'BATAL', 'payment BATAL too';
  perform set_config('request.jwt.claim.sub', barista::text, true);
  assert (select count(*) from pesanan where status_pesanan = 'BATAL') = 0, 'barista never sees cancelled orders';
  begin perform batalkan_pesanan(oid1); assert false; exception when others then assert sqlerrm like 'ERR-AUTH-04:%', sqlerrm; end;
  execute 'reset role';
  perform set_config('role', 'anon', true); perform set_config('request.jwt.claim.sub', '', true);
  r := buat_pesanan(kode2, 'TUNAI', jsonb_build_array(jsonb_build_object('varian_id', americano, 'jumlah', 1))); -- cancelled order released the table
  execute 'reset role';
  update pesanan set waktu_pesanan = now() - interval '20 minutes' where pesanan_id = (r->>'pesanan_id')::uuid;
  perform set_config('role', 'anon', true);
  r2 := buat_pesanan(kode2, 'TUNAI', jsonb_build_array(jsonb_build_object('varian_id', americano, 'jumlah', 1))); -- old unpaid order expired, table free
  execute 'reset role';
  assert (select status_pesanan from pesanan where pesanan_id = (r->>'pesanan_id')::uuid) = 'BATAL', 'expired order is BATAL';
  assert kedaluwarsakan_pesanan() = 0, 'nothing else to expire';
  -- ===== recipes: stock deduction, give-back, automatic Habis =====
  select kode_qr into kode3 from meja where nomor_meja = 5;
  update stok set jumlah_stok = 1000 where bahan_id = susu;                       -- known starting point
  perform set_config('request.jwt.claim.sub', kasir::text, true); perform set_config('role', 'authenticated', true);
  begin perform simpan_resep(americano, '[]'); assert false; exception when others then assert sqlerrm like 'ERR-AUTH-04:%', sqlerrm; end; -- only the owner
  perform set_config('request.jwt.claim.sub', pemilik::text, true);
  begin perform simpan_resep(americano, jsonb_build_array(jsonb_build_object('bahan_id', susu, 'jumlah', 0))); assert false; exception when others then assert sqlerrm like 'ERR-VAL-15:%', sqlerrm; end;
  begin perform simpan_resep(americano, jsonb_build_array(jsonb_build_object('bahan_id', susu, 'jumlah', 1), jsonb_build_object('bahan_id', susu, 'jumlah', 2))); assert false; exception when others then assert sqlerrm like 'ERR-VAL-15:%', sqlerrm; end;
  perform simpan_resep(americano, jsonb_build_array(jsonb_build_object('bahan_id', susu, 'jumlah', 300)));
  perform simpan_resep(americano, jsonb_build_array(jsonb_build_object('bahan_id', susu, 'jumlah', 300))); -- saving again replaces, never duplicates
  execute 'reset role';
  assert (select count(*) from detail_resep dr join resep rs on rs.resep_id = dr.resep_id where rs.varian_id = americano) = 1, 'one recipe line';
  assert (select status_ketersediaan from outlet_varian_menu where varian_id = americano) = 'TERSEDIA', '1000 >= 300';
  perform set_config('role', 'anon', true); perform set_config('request.jwt.claim.sub', '', true);
  r := buat_pesanan(kode3, 'TUNAI', jsonb_build_array(jsonb_build_object('varian_id', americano, 'jumlah', 2)));      -- uses 600
  execute 'reset role';
  assert (select jumlah_stok from stok where bahan_id = susu) = 400, 'stock deducted at order time';
  assert (select jumlah_mutasi from mutasi_stok where jenis_mutasi = 'PEMAKAIAN' and detail_pesanan_id in (select detail_pesanan_id from detail_pesanan where pesanan_id = (r->>'pesanan_id')::uuid)) = -600, 'PEMAKAIAN row';
  assert (select status_ketersediaan from outlet_varian_menu where varian_id = americano) = 'TERSEDIA', '400 >= 300 is still one more portion';
  -- kasir cancels: stock comes back
  perform set_config('request.jwt.claim.sub', kasir::text, true); perform set_config('role', 'authenticated', true);
  perform batalkan_pesanan((r->>'pesanan_id')::uuid);
  execute 'reset role';
  assert (select jumlah_stok from stok where bahan_id = susu) = 1000, 'cancel gives stock back';
  -- 3 portions = 900 -> 100 left < 300 -> Habis; the whole order is rejected when stock cannot cover it
  perform set_config('role', 'anon', true); perform set_config('request.jwt.claim.sub', '', true);
  begin perform buat_pesanan(kode3, 'TUNAI', jsonb_build_array(jsonb_build_object('varian_id', americano, 'jumlah', 4))); assert false; exception when others then assert sqlerrm like 'ERR-VAL-04: Stok Americano%', sqlerrm; end;
  r := buat_pesanan(kode3, 'TUNAI', jsonb_build_array(jsonb_build_object('varian_id', americano, 'jumlah', 3)));
  execute 'reset role';
  assert (select jumlah_stok from stok where bahan_id = susu) = 100, '900 used';
  assert (select count(*) from pesanan where status_pesanan = 'MENUNGGU' and meja_id = (select meja_id from meja where nomor_meja = 5)) = 1, 'rejected order left nothing behind';
  assert (select status_ketersediaan from outlet_varian_menu where varian_id = americano) = 'HABIS', 'automatic Habis';
  -- expiry also gives it back and turns the menu Tersedia again
  update pesanan set waktu_pesanan = now() - interval '20 minutes' where pesanan_id = (r->>'pesanan_id')::uuid;
  assert kedaluwarsakan_pesanan() >= 1, 'expired';
  assert (select jumlah_stok from stok where bahan_id = susu) = 1000 and (select status_ketersediaan from outlet_varian_menu where varian_id = americano) = 'TERSEDIA', 'expiry restores stock and Tersedia';
  -- owner restock fixes Habis
  update stok set jumlah_stok = 100 where bahan_id = susu; perform sinkron_ketersediaan((select outlet_id from gudang)); assert (select status_ketersediaan from outlet_varian_menu where varian_id = americano) = 'HABIS';
  perform set_config('request.jwt.claim.sub', pemilik::text, true); perform set_config('role', 'authenticated', true);
  begin update outlet_varian_menu set status_ketersediaan = 'TERSEDIA' where varian_id = americano; assert false; exception when others then assert sqlerrm like 'ERR-BIZ-06: Menu belum bisa dibuka: stok Susu%', sqlerrm; end; -- 100 < 300: cannot be opened by hand
  perform catat_stok(gudang, susu, 'STOK_MASUK', 500);
  execute 'reset role';
  perform set_config('request.jwt.claim.sub', pemilik::text, true); perform set_config('role', 'authenticated', true);
  update outlet_varian_menu set status_ketersediaan = 'HABIS' where varian_id = americano;     -- closing by hand is always allowed
  update outlet_varian_menu set status_ketersediaan = 'TERSEDIA' where varian_id = americano;  -- 600 >= 300: opening is allowed again
  update outlet_varian_menu set harga_jual = harga_jual where varian_id = americano;            -- unrelated edits are untouched
  execute 'reset role';
  assert (select status_ketersediaan from outlet_varian_menu where varian_id = americano) = 'TERSEDIA', 'restock turns Tersedia';
  -- removing the recipe returns the menu to manual control
  perform set_config('request.jwt.claim.sub', pemilik::text, true); perform set_config('role', 'authenticated', true);
  perform simpan_resep(americano, '[]');
  execute 'reset role';
  raise notice 'ALL CHECKS PASSED';
end $$;
