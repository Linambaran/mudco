-- Realtime only fires for published tables. 0002 published 5; the app also listens to these.
do $$
declare t text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['menu','varian_menu','outlet_varian_menu','kategori_menu','bahan_baku','meja','mutasi_stok'] loop
      if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
        execute format('alter publication supabase_realtime add table public.%I', t);
      end if;
    end loop;
  end if;
end $$;
