-- Cancelled orders and the table hold.
--  * pesanan.status_pesanan / pembayaran.status_pembayaran gain 'BATAL' (orders are cancelled, never deleted: BR-35).
--  * A table with an unpaid (MENUNGGU) order cannot order again until it is paid, cancelled by the kasir, or expired.
--  * MENUNGGU orders older than 15 minutes become BATAL (swept when the table orders again, and by the optional pg_cron job in cron_batal.sql).

alter table pesanan    drop constraint if exists pesanan_status_pesanan_check;
alter table pesanan    add  constraint pesanan_status_pesanan_check check (status_pesanan in ('MENUNGGU','DIBAYAR','DIPROSES','SELESAI','BATAL'));
alter table pembayaran drop constraint if exists pembayaran_status_pembayaran_check;
alter table pembayaran add  constraint pembayaran_status_pembayaran_check check (status_pembayaran in ('MENUNGGU','LUNAS','BATAL'));

-- cancels unpaid orders older than p_menit (all tables, or just p_meja). Returns how many.
create or replace function kedaluwarsakan_pesanan(p_meja uuid default null, p_menit int default 15)
returns int language plpgsql security definer set search_path = public as $$
declare n int;
begin
  with x as (
    update pesanan set status_pesanan = 'BATAL'
     where status_pesanan = 'MENUNGGU' and waktu_pesanan < now() - make_interval(mins => p_menit) and (p_meja is null or meja_id = p_meja)
    returning pesanan_id)
  update pembayaran set status_pembayaran = 'BATAL' where status_pembayaran = 'MENUNGGU' and pesanan_id in (select pesanan_id from x);
  get diagnostics n = row_count;
  return n;
end $$;
revoke execute on function kedaluwarsakan_pesanan(uuid, int) from public;  -- cron and buat_pesanan only

-- kasir cancels an unpaid order (customer left, wrong order, ...)
create or replace function batalkan_pesanan(p_pesanan_id uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare p pesanan%rowtype;
begin
  if auth.uid() is null then perform raise_err('ERR-AUTH-01', 'Anda harus login untuk mengakses halaman ini'); end if;
  if app_role() is distinct from 'KASIR' then perform raise_err('ERR-AUTH-04', 'Anda tidak memiliki izin untuk mengakses halaman ini'); end if;
  select * into p from pesanan where pesanan_id = p_pesanan_id for update; -- same row lock as konfirmasi_pembayaran: pay and cancel cannot both win
  if not found or not (p.outlet_id = app_outlet() or app_outlet() is null) then perform raise_err('ERR-BIZ-01', 'Pesanan tidak tersedia'); end if;
  if p.status_pesanan = 'BATAL' then perform raise_err('ERR-BIZ-05', 'Pesanan sudah dibatalkan'); end if;
  if p.status_pesanan <> 'MENUNGGU' then perform raise_err('ERR-BIZ-02', 'Pesanan ini sudah dikonfirmasi sebelumnya'); end if;
  update pesanan set status_pesanan = 'BATAL' where pesanan_id = p.pesanan_id;
  update pembayaran set status_pembayaran = 'BATAL' where pesanan_id = p.pesanan_id;
  return jsonb_build_object('pesanan_id', p.pesanan_id, 'status_pesanan', 'BATAL');
end $$;
revoke execute on function batalkan_pesanan(uuid) from public;
grant execute on function batalkan_pesanan(uuid) to authenticated;

-- redefined from 0002 (changes marked in the text): barista never sees BATAL; BATAL gets its own message; table hold in buat_pesanan
create or replace function boleh_lihat_pesanan(pid uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from pesanan p
    where p.pesanan_id = pid
      and case app_role()
            when 'PEMILIK' then true
            when 'KASIR'   then p.outlet_id = app_outlet() or app_outlet() is null
            when 'BARISTA' then p.status_pesanan not in ('MENUNGGU','BATAL') and (p.outlet_id = app_outlet() or app_outlet() is null)
            else false end) $$;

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

create or replace function konfirmasi_pembayaran(p_pesanan_id uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare p pesanan%rowtype; v_nomor int;
begin
  if auth.uid() is null then perform raise_err('ERR-AUTH-01', 'Anda harus login untuk mengakses halaman ini'); end if;
  if app_role() is distinct from 'KASIR' then perform raise_err('ERR-AUTH-04', 'Anda tidak memiliki izin untuk mengakses halaman ini'); end if;
  select * into p from pesanan where pesanan_id = p_pesanan_id for update; -- row lock: two cashiers cannot both confirm (BR-23)
  if not found or not (p.outlet_id = app_outlet() or app_outlet() is null) then perform raise_err('ERR-BIZ-01', 'Pesanan tidak tersedia'); end if;
  if p.status_pesanan = 'BATAL' then perform raise_err('ERR-BIZ-05', 'Pesanan sudah dibatalkan'); end if;
  if p.status_pesanan <> 'MENUNGGU' then perform raise_err('ERR-BIZ-02', 'Pesanan ini sudah dikonfirmasi sebelumnya'); end if;
  update pesanan set status_pesanan = 'DIBAYAR' where pesanan_id = p.pesanan_id;
  update pembayaran set status_pembayaran = 'LUNAS', waktu_pembayaran = now() where pesanan_id = p.pesanan_id;
  select nomor_meja into v_nomor from meja where meja_id = p.meja_id;
  insert into notifikasi (akun_id, jenis_notifikasi, judul, isi, referensi_id)
  select a.akun_id, 'PESANAN_DIBAYAR', 'Pesanan masuk antrean', 'Meja ' || coalesce(v_nomor::text, '-') || ' - antrean ' || p.nomor_antrean, p.pesanan_id
  from akun a join role r on r.role_id = a.role_id where r.nama_role = 'BARISTA' and a.status_akun = 'AKTIF' and (a.outlet_id = p.outlet_id or a.outlet_id is null);
  return jsonb_build_object('pesanan_id', p.pesanan_id, 'status_pesanan', 'DIBAYAR');
end $$;
