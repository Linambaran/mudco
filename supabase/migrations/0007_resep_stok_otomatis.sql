-- Recipes: ordering a menu uses its ingredients, and a menu turns Habis when the stock can no longer make one more portion.
--  * Uses the existing resep / detail_resep tables: one AKTIF recipe per varian (the owner form edits its lines via simpan_resep).
--  * buat_pesanan deducts stock when the order is placed (PEMAKAIAN rows in mutasi_stok). Cancel / expiry give it back.
--  * Habis is derived only for menus that HAVE a recipe; menus without one stay under the owner's manual toggle.
--  * Lock order everywhere is: outlet advisory lock, then pesanan row, then stok rows (no deadlocks between order, cancel and expiry).

alter table mutasi_stok alter column akun_pencatat_id drop not null; -- orders are placed by customers, who have no akun

-- sets Tersedia/Habis for every menu with a recipe in this outlet: Habis if any ingredient is short for one portion
create or replace function sinkron_ketersediaan(p_outlet uuid) returns void language sql security definer set search_path = public as $$
  update outlet_varian_menu ov set status_ketersediaan = case when exists (
           select 1 from detail_resep dr where dr.resep_id = r.resep_id and not exists (
             select 1 from stok s join gudang g on g.gudang_id = s.gudang_id
              where g.outlet_id = p_outlet and s.bahan_id = dr.bahan_id and s.jumlah_stok >= dr.jumlah_bahan))
         then 'HABIS' else 'TERSEDIA' end
    from resep r
   where r.varian_id = ov.varian_id and r.status_resep = 'AKTIF' and ov.outlet_id = p_outlet
     and exists (select 1 from detail_resep d where d.resep_id = r.resep_id) $$;

-- owner replaces the recipe of one menu. p_items = [{"bahan_id": uuid, "jumlah": number}], [] removes the recipe (menu goes back to manual Habis).
create or replace function simpan_resep(p_varian_id uuid, p_items jsonb) returns void language plpgsql security definer set search_path = public as $$
declare v_resep uuid; o record; e jsonb;
begin
  if auth.uid() is null then perform raise_err('ERR-AUTH-01', 'Anda harus login untuk mengakses halaman ini'); end if;
  if app_role() is distinct from 'PEMILIK' then perform raise_err('ERR-AUTH-04', 'Anda tidak memiliki izin untuk mengakses halaman ini'); end if;
  if jsonb_typeof(p_items) is distinct from 'array' then perform raise_err('ERR-REQ-01', 'Format permintaan tidak valid'); end if;
  for e in select * from jsonb_array_elements(p_items) loop
    if jsonb_typeof(e) <> 'object' or (e->>'bahan_id') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       or jsonb_typeof(e->'jumlah') is distinct from 'number' or (e->>'jumlah')::numeric <= 0 or (e->>'jumlah')::numeric > 1000000 then
      perform raise_err('ERR-VAL-15', 'Resep tidak valid: pilih tiap bahan sekali dan isi takaran lebih dari 0'); end if;
  end loop;
  if (select count(distinct e2->>'bahan_id') from jsonb_array_elements(p_items) e2) <> jsonb_array_length(p_items) then
    perform raise_err('ERR-VAL-15', 'Resep tidak valid: pilih tiap bahan sekali dan isi takaran lebih dari 0'); end if;
  if not exists (select 1 from varian_menu where varian_id = p_varian_id) then perform raise_err('ERR-REQ-02', 'Data tidak ditemukan'); end if;
  select resep_id into v_resep from resep where varian_id = p_varian_id and status_resep = 'AKTIF' order by nomor_versi desc limit 1;
  if v_resep is null then
    insert into resep (varian_id, nomor_versi, tanggal_mulai_berlaku) values (p_varian_id, 1, current_date) returning resep_id into v_resep; end if;
  delete from detail_resep where resep_id = v_resep;
  insert into detail_resep (resep_id, bahan_id, jumlah_bahan) select v_resep, (x->>'bahan_id')::uuid, (x->>'jumlah')::numeric from jsonb_array_elements(p_items) x;
  for o in select outlet_id from outlet_varian_menu where varian_id = p_varian_id loop perform sinkron_ketersediaan(o.outlet_id); end loop;
end $$;

-- takes the ingredients of every line of the order; raises if any is short (the caller's whole order is then rolled back)
create or replace function pakai_stok_pesanan(p_pid uuid) returns void language plpgsql security definer set search_path = public as $$
declare r record; s stok%rowtype; v_gudang uuid;
begin
  select g.gudang_id into v_gudang from pesanan p join gudang g on g.outlet_id = p.outlet_id where p.pesanan_id = p_pid;
  for r in
    select d.detail_pesanan_id, m.nama_menu, dr.bahan_id, dr.jumlah_bahan * d.jumlah as butuh
      from detail_pesanan d
      join varian_menu vm on vm.varian_id = d.varian_id join menu m on m.menu_id = vm.menu_id
      join resep rs on rs.varian_id = d.varian_id and rs.status_resep = 'AKTIF'
      join detail_resep dr on dr.resep_id = rs.resep_id
     where d.pesanan_id = p_pid order by dr.bahan_id, d.detail_pesanan_id
  loop
    select * into s from stok where gudang_id = v_gudang and bahan_id = r.bahan_id for update;
    if not found or s.jumlah_stok < r.butuh then
      perform raise_err('ERR-VAL-04', 'Stok ' || r.nama_menu || ' tidak cukup untuk jumlah ini, kurangi jumlah atau hapus dari keranjang'); end if;
    update stok set jumlah_stok = s.jumlah_stok - r.butuh, tanggal_pembaruan = now() where stok_id = s.stok_id;
    insert into mutasi_stok (gudang_id, bahan_id, detail_pesanan_id, jenis_mutasi, jumlah_mutasi, stok_sebelum, stok_sesudah, alasan)
    values (v_gudang, r.bahan_id, r.detail_pesanan_id, 'PEMAKAIAN', -r.butuh, s.jumlah_stok, s.jumlah_stok - r.butuh, 'Pesanan');
  end loop;
end $$;

-- gives back what pakai_stok_pesanan took; called once, when an order turns BATAL
create or replace function kembalikan_stok_pesanan(p_pid uuid) returns void language plpgsql security definer set search_path = public as $$
declare r record; s stok%rowtype;
begin
  for r in select m.* from mutasi_stok m join detail_pesanan d on d.detail_pesanan_id = m.detail_pesanan_id
            where d.pesanan_id = p_pid and m.jenis_mutasi = 'PEMAKAIAN' order by m.bahan_id loop
    select * into s from stok where gudang_id = r.gudang_id and bahan_id = r.bahan_id for update;
    if found then
      update stok set jumlah_stok = s.jumlah_stok - r.jumlah_mutasi, tanggal_pembaruan = now() where stok_id = s.stok_id; -- jumlah_mutasi is negative
      insert into mutasi_stok (gudang_id, bahan_id, detail_pesanan_id, jenis_mutasi, jumlah_mutasi, stok_sebelum, stok_sesudah, akun_pencatat_id, alasan)
      values (r.gudang_id, r.bahan_id, r.detail_pesanan_id, 'STOK_MASUK', -r.jumlah_mutasi, s.jumlah_stok, s.jumlah_stok - r.jumlah_mutasi, auth.uid(), 'Pesanan dibatalkan');
    end if;
  end loop;
end $$;

revoke execute on function sinkron_ketersediaan(uuid), simpan_resep(uuid, jsonb), pakai_stok_pesanan(uuid), kembalikan_stok_pesanan(uuid) from public;
grant execute on function simpan_resep(uuid, jsonb) to authenticated; -- the others run only inside the functions below

-- redefined from 0006: cancelling or expiring an order gives its stock back
create or replace function kedaluwarsakan_pesanan(p_meja uuid default null, p_menit int default 15)
returns int language plpgsql security definer set search_path = public as $$
declare n int := 0; o record; r record;
begin
  for o in select distinct outlet_id from pesanan
            where status_pesanan = 'MENUNGGU' and waktu_pesanan < now() - make_interval(mins => p_menit) and (p_meja is null or meja_id = p_meja) loop
    perform pg_advisory_xact_lock(hashtext(o.outlet_id::text));
    for r in select pesanan_id from pesanan
              where outlet_id = o.outlet_id and status_pesanan = 'MENUNGGU' and waktu_pesanan < now() - make_interval(mins => p_menit) and (p_meja is null or meja_id = p_meja)
              for update loop
      update pesanan set status_pesanan = 'BATAL' where pesanan_id = r.pesanan_id;
      update pembayaran set status_pembayaran = 'BATAL' where pesanan_id = r.pesanan_id;
      perform kembalikan_stok_pesanan(r.pesanan_id);
      n := n + 1;
    end loop;
    perform sinkron_ketersediaan(o.outlet_id);
  end loop;
  return n;
end $$;
revoke execute on function kedaluwarsakan_pesanan(uuid, int) from public;

create or replace function batalkan_pesanan(p_pesanan_id uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare p pesanan%rowtype; v_outlet uuid;
begin
  if auth.uid() is null then perform raise_err('ERR-AUTH-01', 'Anda harus login untuk mengakses halaman ini'); end if;
  if app_role() is distinct from 'KASIR' then perform raise_err('ERR-AUTH-04', 'Anda tidak memiliki izin untuk mengakses halaman ini'); end if;
  select outlet_id into v_outlet from pesanan where pesanan_id = p_pesanan_id;
  if v_outlet is not null then perform pg_advisory_xact_lock(hashtext(v_outlet::text)); end if; -- before the row lock, same order as buat_pesanan
  select * into p from pesanan where pesanan_id = p_pesanan_id for update; -- same row lock as konfirmasi_pembayaran: pay and cancel cannot both win
  if not found or not (p.outlet_id = app_outlet() or app_outlet() is null) then perform raise_err('ERR-BIZ-01', 'Pesanan tidak tersedia'); end if;
  if p.status_pesanan = 'BATAL' then perform raise_err('ERR-BIZ-05', 'Pesanan sudah dibatalkan'); end if;
  if p.status_pesanan <> 'MENUNGGU' then perform raise_err('ERR-BIZ-02', 'Pesanan ini sudah dikonfirmasi sebelumnya'); end if;
  update pesanan set status_pesanan = 'BATAL' where pesanan_id = p.pesanan_id;
  update pembayaran set status_pembayaran = 'BATAL' where pesanan_id = p.pesanan_id;
  perform kembalikan_stok_pesanan(p.pesanan_id);
  perform sinkron_ketersediaan(p.outlet_id);
  return jsonb_build_object('pesanan_id', p.pesanan_id, 'status_pesanan', 'BATAL');
end $$;
revoke execute on function batalkan_pesanan(uuid) from public;
grant execute on function batalkan_pesanan(uuid) to authenticated;

-- redefined from 0006 (buat_pesanan: two lines before the payment row) and 0002 (catat_stok: sync at the end)
create or replace function buat_pesanan(p_kode_qr text, p_metode text, p_items jsonb, p_nama text default null, p_telepon text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_meja meja%rowtype; v_outlet uuid; v_cafe uuid; v_pid uuid; v_antrean int; it jsonb; v_qty numeric; v_r record;
  v_sub numeric := 0; v_tp numeric := 0; v_tl numeric := 0; v_pajak numeric; v_layanan numeric; v_total numeric; v_did uuid;
begin
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    perform raise_err('ERR-VAL-03', 'Pilih minimal 1 menu sebelum checkout'); end if;
  select * into v_meja from meja where kode_qr = p_kode_qr and status_meja <> 'NONAKTIF';
  if not found then perform raise_err('ERR-VAL-01', 'QR Code tidak valid, silakan hubungi staf'); end if;
  select o.outlet_id, o.cafe_id into v_outlet, v_cafe from area_outlet a join outlet o on o.outlet_id = a.outlet_id where a.area_id = v_meja.area_id;
  if p_metode is null or p_metode not in ('QRIS','TUNAI') then perform raise_err('ERR-VAL-06', 'Pilih metode pembayaran'); end if;
  for it in select * from jsonb_array_elements(p_items) loop
    if jsonb_typeof(it) <> 'object' or (it->>'varian_id') is null or (it->>'varian_id') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      perform raise_err('ERR-REQ-01', 'Format permintaan tidak valid'); end if;
    if jsonb_typeof(it->'jumlah') is distinct from 'number' then perform raise_err('ERR-VAL-02', 'Jumlah item minimal 1 dan maksimal 20'); end if;
    v_qty := (it->>'jumlah')::numeric;
    if v_qty <> trunc(v_qty) or v_qty < 1 or v_qty > 20 then perform raise_err('ERR-VAL-02', 'Jumlah item minimal 1 dan maksimal 20'); end if;
  end loop;
  for it in select * from jsonb_array_elements(p_items) loop  -- availability re-check (BR-06)
    select m.nama_menu, ov.status_ketersediaan, vm.status_varian, m.status_menu into v_r
    from outlet_varian_menu ov join varian_menu vm on vm.varian_id = ov.varian_id join menu m on m.menu_id = vm.menu_id
    where ov.outlet_id = v_outlet and ov.varian_id = (it->>'varian_id')::uuid;
    if not found then perform raise_err('ERR-REQ-02', 'Data tidak ditemukan'); end if;
    if v_r.status_ketersediaan <> 'TERSEDIA' or v_r.status_varian <> 'AKTIF' or v_r.status_menu <> 'AKTIF' then
      perform raise_err('ERR-VAL-04', 'Menu ' || v_r.nama_menu || ' sedang habis, silakan hapus dari keranjang'); end if;
  end loop;

  perform pg_advisory_xact_lock(hashtext(v_outlet::text)); -- queue numbers are per outlet per day
  perform kedaluwarsakan_pesanan(v_meja.meja_id); -- an abandoned order must not hold the table, even if the cron job is not running
  if exists (select 1 from pesanan where meja_id = v_meja.meja_id and status_pesanan = 'MENUNGGU') then
    perform raise_err('ERR-BIZ-04', 'Meja ini masih punya pesanan yang belum dibayar. Selesaikan pembayaran di kasir dulu'); end if;
  select coalesce(max(nomor_antrean), 0) + 1 into v_antrean from pesanan
   where outlet_id = v_outlet and (waktu_pesanan at time zone 'Asia/Jakarta')::date = (now() at time zone 'Asia/Jakarta')::date;
  insert into pesanan (outlet_id, meja_id, nama_pelanggan, nomor_telepon, nomor_antrean) values (v_outlet, v_meja.meja_id, p_nama, p_telepon, v_antrean) returning pesanan_id into v_pid;
  for it in select * from jsonb_array_elements(p_items) loop
    insert into detail_pesanan (pesanan_id, varian_id, harga_saat_transaksi, jumlah, subtotal, kustomisasi)
    select v_pid, ov.varian_id, ov.harga_jual, (it->>'jumlah')::int, ov.harga_jual * (it->>'jumlah')::int, nullif(it->>'kustomisasi', '')
    from outlet_varian_menu ov where ov.outlet_id = v_outlet and ov.varian_id = (it->>'varian_id')::uuid
    returning subtotal into v_qty;
    v_sub := v_sub + v_qty;
  end loop;
  perform pakai_stok_pesanan(v_pid);        -- recipes: stock is taken now; an order the stock cannot cover is rejected as a whole
  perform sinkron_ketersediaan(v_outlet);   -- ...and menus that can no longer be made turn Habis
  select tarif_pajak, tarif_layanan into v_tp, v_tl from pengaturan_biaya_cafe
   where cafe_id = v_cafe and status_pengaturan = 'AKTIF' and berlaku_mulai <= current_date and (berlaku_sampai is null or berlaku_sampai >= current_date)
   order by berlaku_mulai desc limit 1;
  v_pajak := round(v_sub * coalesce(v_tp, 0) / 100); v_layanan := round(v_sub * coalesce(v_tl, 0) / 100); v_total := v_sub + v_pajak + v_layanan;
  insert into pembayaran (pesanan_id, subtotal, pajak, biaya_layanan, total_pembayaran, metode_pembayaran) values (v_pid, v_sub, v_pajak, v_layanan, v_total, p_metode);
  insert into notifikasi (akun_id, jenis_notifikasi, judul, isi, referensi_id)
  select a.akun_id, 'PESANAN_BARU', 'Pesanan baru', 'Meja ' || v_meja.nomor_meja || ' - antrean ' || v_antrean, v_pid
  from akun a join role r on r.role_id = a.role_id where r.nama_role = 'KASIR' and a.status_akun = 'AKTIF' and (a.outlet_id = v_outlet or a.outlet_id is null);
  return jsonb_build_object('pesanan_id', v_pid, 'nomor_antrean', v_antrean, 'nomor_meja', v_meja.nomor_meja, 'status_pesanan', 'MENUNGGU',
                            'metode_pembayaran', p_metode, 'total_pembayaran', v_total);
end $$;

create or replace function catat_stok(p_gudang_id uuid, p_bahan_id uuid, p_jenis text, p_jumlah numeric, p_alasan text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare s stok%rowtype; v_baru numeric; v_o uuid;
begin
  if auth.uid() is null then perform raise_err('ERR-AUTH-01', 'Anda harus login untuk mengakses halaman ini'); end if;
  if app_role() is distinct from 'PEMILIK' then perform raise_err('ERR-AUTH-04', 'Anda tidak memiliki izin untuk mengakses halaman ini'); end if;
  if p_jenis is null or p_jenis not in ('STOK_MASUK','PENYESUAIAN') then perform raise_err('ERR-REQ-01', 'Format permintaan tidak valid'); end if;
  select * into s from stok where gudang_id = p_gudang_id and bahan_id = p_bahan_id for update;
  if not found then perform raise_err('ERR-REQ-02', 'Data tidak ditemukan'); end if;
  if p_jumlah is null or (p_jenis = 'STOK_MASUK' and p_jumlah <= 0) or (p_jenis = 'PENYESUAIAN' and p_jumlah < 0) then
    perform raise_err('ERR-VAL-11', 'Jumlah stok tidak valid'); end if;
  v_baru := case p_jenis when 'STOK_MASUK' then s.jumlah_stok + p_jumlah else p_jumlah end;
  update stok set jumlah_stok = v_baru, tanggal_pembaruan = now() where stok_id = s.stok_id;
  insert into mutasi_stok (gudang_id, bahan_id, jenis_mutasi, jumlah_mutasi, stok_sebelum, stok_sesudah, akun_pencatat_id, alasan)
  values (p_gudang_id, p_bahan_id, p_jenis, v_baru - s.jumlah_stok, s.jumlah_stok, v_baru, auth.uid(), p_alasan);
  select outlet_id into v_o from gudang where gudang_id = p_gudang_id;
  perform sinkron_ketersediaan(v_o); -- restocking can turn a menu back to Tersedia
  return jsonb_build_object('stok_id', s.stok_id, 'jumlah_stok', v_baru, 'stok_minimum', s.stok_minimum, 'menipis', v_baru <= s.stok_minimum);
end $$;
