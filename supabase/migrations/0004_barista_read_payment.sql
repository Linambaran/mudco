drop policy if exists staff_read on pembayaran;
create policy staff_read on pembayaran for select to authenticated
  using (app_role() in ('KASIR','PEMILIK','BARISTA') and boleh_lihat_pesanan(pesanan_id));