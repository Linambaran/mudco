-- Row Level Security, order/payment/stock functions and realtime for MUD.CO.
-- Rule of thumb: the browser never writes pesanan/pembayaran/stok directly. It calls the functions below (the TSD's stored procedures),
-- which check the role, validate input, compute prices on the server (AC-06) and raise the FSD error codes ("ERR-XXX-nn: message").

-- ---------- helpers ----------
create or replace function raise_err(code text, txt text) returns void language plpgsql as $$
begin raise exception '%: %', code, txt using errcode = 'P0001'; end $$;

create or replace function app_role() returns text language sql stable security definer set search_path = public as $$
  select r.nama_role from akun a join role r on r.role_id = a.role_id where a.akun_id = auth.uid() and a.status_akun = 'AKTIF' $$;
create or replace function app_outlet() returns uuid language sql stable security definer set search_path = public as $$
  select outlet_id from akun where akun_id = auth.uid() and status_akun = 'AKTIF' $$;

-- may the caller read this order? KASIR/PEMILIK: all of their outlet; BARISTA: only paid orders (FSD: the barista never sees unpaid ones)
create or replace function boleh_lihat_pesanan(pid uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from pesanan p
    where p.pesanan_id = pid
      and case app_role()
            when 'PEMILIK' then true
            when 'KASIR'   then p.outlet_id = app_outlet() or app_outlet() is null
            when 'BARISTA' then p.status_pesanan <> 'MENUNGGU' and (p.outlet_id = app_outlet() or app_outlet() is null)
            else false end) $$;

-- ---------- RLS ----------
do $$ declare t text; begin
  for t in select tablename from pg_tables where schemaname = 'public' loop
    execute format('alter table %I enable row level security', t);
    -- the owner manages master data directly; transactional tables are excluded (they change only through the functions below)
    if t not in ('pesanan','detail_pesanan','pembayaran','stok','mutasi_stok','notifikasi') then
      execute format('create policy pemilik_all on %I for all to authenticated using (app_role() = ''PEMILIK'') with check (app_role() = ''PEMILIK'')', t);
    end if;
  end loop;
end $$;

-- public catalogue (customer menu page). meja is NOT public: kode_qr stays secret, the customer resolves it with cari_meja().
create policy public_read on kategori_menu       for select to anon, authenticated using (true);
create policy public_read on menu                for select to anon, authenticated using (status_menu = 'AKTIF');
create policy public_read on varian_menu         for select to anon, authenticated using (status_varian = 'AKTIF');
create policy public_read on outlet_varian_menu  for select to anon, authenticated using (true);
create policy public_read on outlet              for select to anon, authenticated using (status_outlet = 'AKTIF');
create policy public_read on cafe                for select to anon, authenticated using (true);
create policy public_read on pengaturan_biaya_cafe for select to anon, authenticated using (true);
create policy staff_read  on meja                for select to authenticated using (app_role() in ('KASIR','BARISTA','PEMILIK'));
create policy staff_read  on area_outlet         for select to authenticated using (app_role() in ('KASIR','BARISTA','PEMILIK'));

create policy self_read on akun for select to authenticated using (akun_id = auth.uid());
create policy staff_read on role for select to authenticated using (app_role() is not null);

create policy staff_read on pesanan        for select to authenticated using (boleh_lihat_pesanan(pesanan_id));
create policy staff_read on detail_pesanan for select to authenticated using (boleh_lihat_pesanan(pesanan_id));
create policy staff_read on pembayaran     for select to authenticated using (app_role() in ('KASIR','PEMILIK') and boleh_lihat_pesanan(pesanan_id));
create policy owner_read on stok           for select to authenticated using (app_role() = 'PEMILIK');
create policy owner_read on mutasi_stok    for select to authenticated using (app_role() = 'PEMILIK');
create policy own_read   on notifikasi     for select to authenticated using (akun_id = auth.uid());
create policy own_update on notifikasi     for update to authenticated using (akun_id = auth.uid()) with check (akun_id = auth.uid());

-- explicit grants (RLS still decides which rows)
grant select, insert, update, delete on all tables in schema public to authenticated;
grant select on kategori_menu, menu, varian_menu, outlet_varian_menu, outlet, cafe, pengaturan_biaya_cafe to anon;
revoke insert, delete on pesanan, detail_pesanan, pembayaran, stok, mutasi_stok, notifikasi from authenticated; -- functions only
revoke update on pesanan, detail_pesanan, pembayaran, stok, mutasi_stok from authenticated;

-- ---------- customer functions (anon) ----------
-- QR landing: kode_qr -> table + outlet. Unknown or inactive table = ERR-VAL-01.
create or replace function cari_meja(p_kode_qr text) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r record;
begin
  select m.meja_id, m.nomor_meja, o.outlet_id, o.nama_outlet into r
  from meja m join area_outlet a on a.area_id = m.area_id join outlet o on o.outlet_id = a.outlet_id
  where m.kode_qr = p_kode_qr and m.status_meja <> 'NONAKTIF' and o.status_outlet = 'AKTIF';
  if not found then perform raise_err('ERR-VAL-01', 'QR Code tidak valid, silakan hubungi staf'); end if;
  return to_jsonb(r);
end $$;

-- Create an order. Prices come from outlet_varian_menu, never from the client (AC-06). Validation order: 03, 01/05, 06, 02, 04.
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

-- Order status page. The uuid is the only secret; no customer data is returned.
create or replace function lihat_pesanan(p_pesanan_id uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  select jsonb_build_object('pesanan_id', p.pesanan_id, 'nomor_antrean', p.nomor_antrean, 'nomor_meja', m.nomor_meja, 'status_pesanan', p.status_pesanan,
    'waktu_pesanan', p.waktu_pesanan, 'metode_pembayaran', pb.metode_pembayaran, 'total_pembayaran', pb.total_pembayaran,
    'items', (select coalesce(jsonb_agg(jsonb_build_object('nama_menu', mn.nama_menu, 'nama_varian', vm.nama_varian, 'jumlah', d.jumlah, 'subtotal', d.subtotal) order by d.detail_pesanan_id), '[]')
              from detail_pesanan d join varian_menu vm on vm.varian_id = d.varian_id join menu mn on mn.menu_id = vm.menu_id where d.pesanan_id = p.pesanan_id))
  into r from pesanan p left join meja m on m.meja_id = p.meja_id left join pembayaran pb on pb.pesanan_id = p.pesanan_id where p.pesanan_id = p_pesanan_id;
  if r is null then perform raise_err('ERR-BIZ-01', 'Pesanan tidak tersedia'); end if;
  return r;
end $$;

-- ---------- staff functions ----------
create or replace function konfirmasi_pembayaran(p_pesanan_id uuid) returns jsonb language plpgsql security definer set search_path = public as $$
declare p pesanan%rowtype; v_nomor int;
begin
  if auth.uid() is null then perform raise_err('ERR-AUTH-01', 'Anda harus login untuk mengakses halaman ini'); end if;
  if app_role() is distinct from 'KASIR' then perform raise_err('ERR-AUTH-04', 'Anda tidak memiliki izin untuk mengakses halaman ini'); end if;
  select * into p from pesanan where pesanan_id = p_pesanan_id for update; -- row lock: two cashiers cannot both confirm (BR-23)
  if not found or not (p.outlet_id = app_outlet() or app_outlet() is null) then perform raise_err('ERR-BIZ-01', 'Pesanan tidak tersedia'); end if;
  if p.status_pesanan <> 'MENUNGGU' then perform raise_err('ERR-BIZ-02', 'Pesanan ini sudah dikonfirmasi sebelumnya'); end if;
  update pesanan set status_pesanan = 'DIBAYAR' where pesanan_id = p.pesanan_id;
  update pembayaran set status_pembayaran = 'LUNAS', waktu_pembayaran = now() where pesanan_id = p.pesanan_id;
  select nomor_meja into v_nomor from meja where meja_id = p.meja_id;
  insert into notifikasi (akun_id, jenis_notifikasi, judul, isi, referensi_id)
  select a.akun_id, 'PESANAN_DIBAYAR', 'Pesanan masuk antrean', 'Meja ' || coalesce(v_nomor::text, '-') || ' - antrean ' || p.nomor_antrean, p.pesanan_id
  from akun a join role r on r.role_id = a.role_id where r.nama_role = 'BARISTA' and a.status_akun = 'AKTIF' and (a.outlet_id = p.outlet_id or a.outlet_id is null);
  return jsonb_build_object('pesanan_id', p.pesanan_id, 'status_pesanan', 'DIBAYAR');
end $$;

create or replace function ubah_status_pesanan(p_pesanan_id uuid, p_ke text) returns jsonb language plpgsql security definer set search_path = public as $$
declare p pesanan%rowtype;
begin
  if auth.uid() is null then perform raise_err('ERR-AUTH-01', 'Anda harus login untuk mengakses halaman ini'); end if;
  if app_role() is distinct from 'BARISTA' then perform raise_err('ERR-AUTH-04', 'Anda tidak memiliki izin untuk mengakses halaman ini'); end if;
  if p_ke is null or p_ke not in ('DIPROSES','SELESAI') then perform raise_err('ERR-BIZ-03', 'Mulai proses pesanan terlebih dahulu'); end if;
  select * into p from pesanan where pesanan_id = p_pesanan_id for update;
  if not found or p.status_pesanan = 'MENUNGGU' or not (p.outlet_id = app_outlet() or app_outlet() is null) then perform raise_err('ERR-BIZ-01', 'Pesanan tidak tersedia'); end if;
  if p.status_pesanan = p_ke then perform raise_err('ERR-SYS-05', ''); end if;                                  -- already done: handled silently by the client
  if not ((p.status_pesanan = 'DIBAYAR' and p_ke = 'DIPROSES') or (p.status_pesanan = 'DIPROSES' and p_ke = 'SELESAI')) then
    perform raise_err('ERR-BIZ-03', 'Mulai proses pesanan terlebih dahulu'); end if;                              -- no skipping (BR-30)
  update pesanan set status_pesanan = p_ke where pesanan_id = p.pesanan_id;
  update detail_pesanan set status_item = p_ke where pesanan_id = p.pesanan_id;
  return jsonb_build_object('pesanan_id', p.pesanan_id, 'status_pesanan', p_ke);
end $$;

-- STOK_MASUK adds a positive quantity; PENYESUAIAN sets the stock to an absolute value (>= 0, BR-40). Every change leaves a mutasi_stok row (BR-39).
create or replace function catat_stok(p_gudang_id uuid, p_bahan_id uuid, p_jenis text, p_jumlah numeric, p_alasan text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare s stok%rowtype; v_baru numeric;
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
  return jsonb_build_object('stok_id', s.stok_id, 'jumlah_stok', v_baru, 'stok_minimum', s.stok_minimum, 'menipis', v_baru <= s.stok_minimum);
end $$;

-- Low-stock list (BR-41). security_invoker: the owner's RLS on stok applies.
create or replace view v_stok_menipis with (security_invoker = true) as
  select s.stok_id, s.gudang_id, s.bahan_id, b.nama_bahan, b.satuan_dasar, s.jumlah_stok, s.stok_minimum
  from stok s join bahan_baku b on b.bahan_id = s.bahan_id where b.status_bahan = 'AKTIF' and s.jumlah_stok <= s.stok_minimum;
grant select on v_stok_menipis to authenticated;

-- ---------- who may call what ----------
revoke execute on all functions in schema public from public;
grant execute on function cari_meja(text), buat_pesanan(text, text, jsonb, text, text), lihat_pesanan(uuid) to anon, authenticated;
grant execute on function konfirmasi_pembayaran(uuid), ubah_status_pesanan(uuid, text), catat_stok(uuid, uuid, text, numeric, text) to authenticated;
grant execute on function app_role(), app_outlet(), boleh_lihat_pesanan(uuid) to authenticated, anon; -- used inside RLS policies

-- ---------- realtime ----------
do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table pesanan, detail_pesanan, pembayaran, stok, notifikasi;
  end if;
end $$;
