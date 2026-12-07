-- Owner "Tambah/Ubah Bahan" wrote to stok directly, which 0002 revokes ("permission denied for table stok").
-- Fix: one function creates the stok row / sets the minimum; quantities still go through catat_stok (BR-39).
create or replace function set_stok_minimum(p_gudang_id uuid, p_bahan_id uuid, p_minimum numeric)
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then perform raise_err('ERR-AUTH-01', 'Anda harus login untuk mengakses halaman ini'); end if;
  if app_role() is distinct from 'PEMILIK' then perform raise_err('ERR-AUTH-04', 'Anda tidak memiliki izin untuk mengakses halaman ini'); end if;
  if p_minimum is null or p_minimum < 0 then perform raise_err('ERR-VAL-10', 'Periksa kembali data bahan baku'); end if;
  insert into stok (gudang_id, bahan_id, stok_minimum) values (p_gudang_id, p_bahan_id, p_minimum)
  on conflict (gudang_id, bahan_id) do update set stok_minimum = excluded.stok_minimum, tanggal_pembaruan = now();
end $$;
revoke execute on function set_stok_minimum(uuid, uuid, numeric) from public;
grant execute on function set_stok_minimum(uuid, uuid, numeric) to authenticated;

-- satuan is a fixed list (matches the dropdown); free text made "gram"/"Gram"/"g" count as different units.
alter table bahan_baku add constraint bahan_baku_satuan_dasar_check check (satuan_dasar in ('gram', 'ml', 'pcs'));
