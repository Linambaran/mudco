-- OPTIONAL. Keeps the kasir list and customer status page tidy by cancelling unpaid orders every minute.
-- Without it, an expired order is cancelled the next time someone orders from that table (ordering is never blocked either way).
-- Supabase Dashboard > Database > Extensions > enable pg_cron first, then run this.
select cron.schedule('batal-pesanan-kedaluwarsa', '* * * * *', 'select kedaluwarsakan_pesanan()');
