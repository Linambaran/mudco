-- Run AFTER creating three users in Supabase: Authentication > Users > Add user (tick "Auto Confirm User"):
--   kasir@mudco.local / kasir1234     barista@mudco.local / barista1234     pemilik@mudco.local / pemilik1234
-- It links each Auth user to an akun row (akun_id = auth.users.id) with the matching role. Re-running is harmless.
insert into akun (akun_id, cafe_id, outlet_id, role_id, username, status_akun)
select u.id, o.cafe_id, o.outlet_id, r.role_id, split_part(u.email, '@', 1), 'AKTIF'
from auth.users u
join role r on r.nama_role = upper(split_part(u.email, '@', 1))
cross join lateral (select cafe_id, outlet_id from outlet limit 1) o
where u.email in ('kasir@mudco.local', 'barista@mudco.local', 'pemilik@mudco.local')
on conflict (akun_id) do nothing;
