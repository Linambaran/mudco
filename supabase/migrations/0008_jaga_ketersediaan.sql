-- The owner cannot switch a menu that has a recipe to Tersedia while one of its ingredients is short for one portion.
-- A trigger, so every path is covered (the menu toggle, direct table edits). Setting Habis is always allowed.
create or replace function jaga_ketersediaan() returns trigger language plpgsql security definer set search_path = public as $$
declare v_bahan text;
begin
  if new.status_ketersediaan = 'TERSEDIA' and (tg_op = 'INSERT' or old.status_ketersediaan is distinct from 'TERSEDIA') then
    select b.nama_bahan into v_bahan
      from resep r join detail_resep dr on dr.resep_id = r.resep_id join bahan_baku b on b.bahan_id = dr.bahan_id
     where r.varian_id = new.varian_id and r.status_resep = 'AKTIF'
       and not exists (select 1 from stok s join gudang g on g.gudang_id = s.gudang_id
                        where g.outlet_id = new.outlet_id and s.bahan_id = dr.bahan_id and s.jumlah_stok >= dr.jumlah_bahan)
     order by b.nama_bahan limit 1;
    if v_bahan is not null then
      perform raise_err('ERR-BIZ-06', 'Menu belum bisa dibuka: stok ' || v_bahan || ' belum cukup untuk 1 porsi. Tambah stok dulu'); end if;
  end if;
  return new;
end $$;
revoke execute on function jaga_ketersediaan() from public;
create trigger jaga_ketersediaan before insert or update of status_ketersediaan on outlet_varian_menu
  for each row execute function jaga_ketersediaan();
