# MUD.CO — QR Self-Ordering Cafe

A React 19 + Vite application for QR-based cafe ordering and staff operations. The application backend is **Supabase** (PostgreSQL, Auth, Storage and Realtime); Vercel hosts the frontend.

## Tech stack

- React 19 + Vite
- Supabase: PostgreSQL, Row Level Security (RLS), Auth, RPC functions, Storage and Realtime
- Vercel: frontend deployment
- Postman: Supabase integration testing

## Main application flows

- Customers open `/order/:tableId`, resolve the table QR, browse the active menu, add items to a cart, submit an order and view its status.
- Staff sign in through `/login`; role-based screens are provided for cashier, barista and owner.
- Owners manage menu data, prices, recipes, availability, stock and reports.
- Menu photos are uploaded to the public Supabase Storage bucket `menu-images`. The database stores the object path in `menu.image_path`; the frontend obtains the public URL with `getPublicUrl()`.

## Recipes, stock and availability

- A menu can have a **recipe**: the ingredients and amounts that **one portion** uses. Owners edit it in the menu form ("Resep"). It is stored in `resep` / `detail_resep` (one active recipe per menu variant) and saved through the RPC `simpan_resep`.
- When an order is placed, `buat_pesanan` deducts stock for every line (recipe amount × quantity) and logs a `PEMAKAIAN` row in `mutasi_stok`. If any ingredient is short, the whole order is rejected with `ERR-VAL-04` and nothing is deducted.
- A cancelled order (cashier: `batalkan_pesanan`) or an expired one (unpaid for more than 15 minutes) gives its stock back (`STOK_MASUK`, reason "Pesanan dibatalkan").
- A menu with a recipe turns **Habis** automatically when any of its ingredients is below the amount one portion needs. It turns **Tersedia** again after a restock, a cancelled/expired order or a recipe edit. Menus without a recipe keep the owner's manual Tersedia/Habis switch (for menus with a recipe the switch is overridden at the next stock change). The owner **cannot** switch such a menu to Tersedia while one of its ingredients is short for one portion (`ERR-BIZ-06`, enforced by a trigger); setting Habis is always allowed.
- Stock is never written directly by the browser: quantities change only through `buat_pesanan`, `catat_stok` and the cancel/expiry functions, and the minimum stock through `set_stok_minimum`.
- Orders created before migration `0007` did not deduct stock, so cancelling them returns nothing.

## Requirements

- Node.js 20+ (use the version configured by the project/CI if different)
- A Supabase project with the MUD.CO schema and RPC migrations applied
- A Supabase public/publishable key (legacy anon key is also supported)

## Local setup

1. Clone the repository and install dependencies:

   ```bash
   npm install
   ```

2. Create `.env.local` in the project root:

   ```env
   VITE_SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co
   VITE_SUPABASE_PUBLISHABLE_KEY=YOUR_SUPABASE_PUBLISHABLE_OR_ANON_KEY
   # Optional: defaults to mudco.local
   VITE_AUTH_EMAIL_DOMAIN=mudco.local
   ```

   `VITE_SUPABASE_ANON_KEY` can be used instead of `VITE_SUPABASE_PUBLISHABLE_KEY` if that is the key configured for the project. Never put a `service_role` or secret key in a Vite environment variable or commit it to Git.

3. Start the frontend:

   ```bash
   npm run dev
   ```

4. Create a production build:

   ```bash
   npm run build
   ```

## Supabase database and security

Apply the SQL files in `supabase/migrations/` in numerical order (or use the migration workflow configured for the repository). Seed data is in `supabase/seed.sql` where applicable.

Migrations after the base schema:

| File | Purpose |
|---|---|
| `0005_owner_ingredient_stock.sql` | `set_stok_minimum`; ingredient units limited to `gram`, `ml`, `pcs` |
| `0006_table_hold_cancel.sql` | `BATAL` status, table hold while an order is unpaid, cashier cancel, 15-minute expiry |
| `0007_resep_stok_otomatis.sql` | recipes: automatic stock deduction, stock give-back on cancel/expiry, automatic Habis (re-defines `buat_pesanan`, `catat_stok`, `batalkan_pesanan`, `kedaluwarsakan_pesanan`) |
| `0008_jaga_ketersediaan.sql` | trigger: a menu with a recipe cannot be set to Tersedia by hand while an ingredient is short |

`supabase/cron_batal.sql` is optional: it schedules the expiry job every minute with `pg_cron` (enable the extension first). Without it, expired orders are cancelled the next time their table orders.

`supabase/tests/run.sh` applies the migrations to a local PostgreSQL and runs the behaviour tests (roles, RLS, orders, stock, recipes).

The database uses:
- `akun` linked to Supabase Auth users through `akun.akun_id = auth.uid()`
- `role` and `app_role()` for staff role checks
- `app_outlet()` for the authenticated staff outlet
- RLS policies for public menu reads, staff-specific reads and owner-managed master data
- RPC functions for QR resolution and transactional operations, including `cari_meja`, `buat_pesanan`, `lihat_pesanan`, `konfirmasi_pembayaran`, `batalkan_pesanan`, `ubah_status_pesanan`, `catat_stok`, `set_stok_minimum` and `simpan_resep`
- Realtime subscriptions for selected operational tables

### Menu image setup

1. Create a Storage bucket named `menu-images`.
2. Set the bucket to **Public** so customer browsers can display menu images.
3. Restrict uploads to `image/jpeg`, `image/png` and `image/webp`, with a 5 MB file-size limit.
4. Add the `image_path` column to `public.menu` if it is not already present:

   ```sql
   alter table public.menu
   add column if not exists image_path text;
   ```

5. Add Storage INSERT and DELETE policies for authenticated `PEMILIK` users, scoped to their outlet folder. The app stores paths in the form `<outlet_uuid>/<random_filename>.<ext>`.

Do not expose a Supabase service-role key in the frontend. Public bucket access is for downloading images; upload/delete permissions must remain restricted by Storage policies.

## Deployment to Vercel

1. Import the Git repository into Vercel with the Vite framework preset.
2. Set these Environment Variables for the relevant deployment environments:

   - `VITE_SUPABASE_URL`
   - `VITE_SUPABASE_PUBLISHABLE_KEY` (or `VITE_SUPABASE_ANON_KEY`)
   - `VITE_AUTH_EMAIL_DOMAIN` only if the default `mudco.local` domain is changed

3. Redeploy after changing environment variables. Vite variables are embedded at build time.
4. Ensure the SPA rewrite in `vercel.json` is present so direct QR routes such as `/order/...` resolve to the app.

## Postman — Supabase integration tests

The collection **`MUDCO_Supabase_Integration.postman_collection.json`** tests the actual Supabase project. It does not start a local mock HTTP server.

### Configure the collection variables

Open the collection → Variables and set:

| Variable | Value |
|---|---|
| `supabaseUrl` | Project URL, e.g. `https://<project-ref>.supabase.co` |
| `anonKey` | Supabase publishable key or legacy anon key |
| `ownerEmail` | Owner's Supabase Auth email; normally `pemilik@mudco.local` |
| `ownerPassword` | Owner's Supabase Auth password |
| `qrCode` | Exact QR token stored in `meja.kode_qr` |
| `variantId` | Existing active `varian_menu.varian_id` for the optional order test |

Do not export/share a Postman environment containing passwords or access tokens.

### Recommended test order

1. **01 - Connectivity & public catalogue**
   - Supabase Auth endpoint responds.
   - An active outlet can be read.
   - Public menu/variant/pricing data can be read, including `image_path`.
   - `cari_meja` resolves the configured QR token.

2. **02 - Owner authentication & protected reads**
   - Owner can sign in through Supabase Auth.
   - The owner can read their own `akun` row and the returned role is `PEMILIK`.
   - Owner-only stock reads are allowed by RLS.

3. **03 - Supabase Storage: public menu image**
   - Finds an active menu with a non-null `image_path`.
   - Downloads that object from the public `menu-images` bucket.

4. **04 - Optional write test: create a real customer order**
   - Creates an actual `MENUNGGU` order through `buat_pesanan`.
   - Reads it back through `lihat_pesanan`.
   - This writes data to the connected database. Run only against a staging/test project and a dedicated test QR/menu variant. It deliberately does not confirm payment.

Run folders 01–03 first. Run folder 04 only when you intentionally want to create a test order.

### What this collection verifies

- Supabase URL/key connectivity
- PostgREST access and public catalogue RLS
- Supabase Auth password login
- Staff profile and owner role mapping
- Owner-protected reads
- Public Storage image retrieval
- QR resolution and (optional) customer order RPC

It does **not** test the Vercel UI, browser cart behavior, image upload UI interaction, realtime rendering, or payment hardware/thermal printing. Those require frontend/manual or dedicated end-to-end tests.

## Legacy mock API tests

The old `scripts/http-server.mjs`, `scripts/http-check.mjs` and `mudco.postman_collection.json` were built for the earlier in-memory mock API and TSD v1.2 HTTP contract. They do not test the live Supabase backend and should not be described as Supabase integration tests. Keep them only if the course requires evidence for the earlier mock API contract; otherwise use the new Supabase collection as the current backend test artifact.

## Important security notes

- Never commit `.env.local`, passwords, access tokens, or Supabase secret/service-role keys.
- Only use the publishable/anon key in browser and Postman requests.
- RLS and Storage policies—not hidden frontend controls—must enforce permissions.
- Use a separate Supabase staging project for destructive or write-enabled testing.

## Project Members
- Linambaran Faradha Qisthas (L0224022)
- Medina Amry Safarida (L0225038)
- Rizka Zalikha Putri Istiwantoro (L0225045)
- Sari Nugraheni Setiasih (L0225048)
