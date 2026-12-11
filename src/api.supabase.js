import { supabase } from './lib/supabaseClient.js';
import { ApiError, MSG, soldOutMsg } from './errors.js';
import {
  BahanBaku,
  Inventori,
  MenuItem,
  Nota,
  Pembayaran,
  Pengguna,
  Pesanan,
  PrinterService,
} from './domain.js';

export { ApiError, MSG, soldOutMsg };
export const MOCK = false;

const SES_KEY = 'mudco-session';
const AUTH_DOMAIN = import.meta.env.VITE_AUTH_EMAIL_DOMAIN || 'mudco.local';
const day = (t) => new Date(t).toLocaleDateString('sv-SE'); // YYYY-MM-DD local time

// QR tokens are opaque identifiers; PostgreSQL is the source of truth for validity.
export const isValidTable = (t) => typeof t === 'string' && t.trim().length > 0 && t.length <= 128;

// ---------- error mapping ----------
function toApiError(error, fallbackCode = 'ERR-SYS-01') {
  const raw = error?.message || '';
  const match = raw.match(/^(ERR-[A-Z]+-\d+):\s*(.*)$/);
  if (match) {
    return new ApiError(match[1], match[2] || undefined);
  }
  return new ApiError(fallbackCode, raw || undefined);
}

// ---------- realtime subscriptions ----------
const subs = new Set();
let realtimeChannel = null;
const emit = () => subs.forEach((fn) => fn());
// Wrap every write: re-run all live queries afterwards (even on failure, e.g. an upload that succeeded before a later step threw).
const touch = (fn) => async (...a) => { try { return await fn(...a); } finally { emit(); } };

function ensureRealtime() {
  if (realtimeChannel) return;
  realtimeChannel = supabase
    .channel('mudco-realtime')
    .on('postgres_changes', { event: '*', schema: 'public', table: 'pesanan' }, emit)
    .on('postgres_changes', { event: '*', schema: 'public', table: 'detail_pesanan' }, emit)
    .on('postgres_changes', { event: '*', schema: 'public', table: 'pembayaran' }, emit)
    .on('postgres_changes', { event: '*', schema: 'public', table: 'stok' }, emit)
    .on('postgres_changes', { event: '*', schema: 'public', table: 'notifikasi' }, emit)
    .on('postgres_changes', { event: '*', schema: 'public', table: 'menu' }, emit)
    .on('postgres_changes', { event: '*', schema: 'public', table: 'varian_menu' }, emit)
    .on('postgres_changes', { event: '*', schema: 'public', table: 'outlet_varian_menu' }, emit)
    .on('postgres_changes', { event: '*', schema: 'public', table: 'bahan_baku' }, emit)
    .on('postgres_changes', { event: '*', schema: 'public', table: 'meja' }, emit)
    .on('postgres_changes', { event: '*', schema: 'public', table: 'kategori_menu' }, emit)
    .on('postgres_changes', { event: '*', schema: 'public', table: 'mutasi_stok' }, emit)
    .subscribe();
}

export const subscribe = (fn) => {
  subs.add(fn);
  ensureRealtime();
  return () => {
    subs.delete(fn);
    if (subs.size === 0 && realtimeChannel) {
      supabase.removeChannel(realtimeChannel);
      realtimeChannel = null;
    }
  };
};

// ---------- auth & session ----------
let cachedSession = (() => {
  try {
    return JSON.parse(sessionStorage.getItem(SES_KEY));
  } catch {
    return null;
  }
})();

function setCachedSession(sessionObj) {
  cachedSession = sessionObj;
  if (sessionObj) {
    sessionStorage.setItem(SES_KEY, JSON.stringify(sessionObj));
  } else {
    sessionStorage.removeItem(SES_KEY);
  }
  emit();
}

async function fetchStaffProfile(authUserId) {
  const { data: akun, error } = await supabase
    .from('akun')
    .select('akun_id, username, cafe_id, outlet_id, status_akun, role:role_id(nama_role)')
    .eq('akun_id', authUserId)
    .single();

  if (error || !akun || akun.status_akun !== 'AKTIF') {
    throw new ApiError('ERR-AUTH-02');
  }

  let outletId = akun.outlet_id;
  let cafeId = akun.cafe_id;

  if (!outletId) {
    let q = supabase.from('outlet').select('outlet_id, cafe_id').eq('status_outlet', 'AKTIF').limit(1);
    if (cafeId) q = q.eq('cafe_id', cafeId);
    const { data: outlet } = await q.maybeSingle();
    outletId = outlet?.outlet_id || null;
    cafeId = cafeId || outlet?.cafe_id || null;
  }

  let gudangId = null;
  if (outletId) {
    const { data: gudang } = await supabase
      .from('gudang')
      .select('gudang_id')
      .eq('outlet_id', outletId)
      .maybeSingle();
    gudangId = gudang?.gudang_id || null;
  }

  return {
    userId: akun.akun_id,
    username: akun.username,
    role: akun.role?.nama_role,
    cafeId,
    outletId,
    gudangId,
  };
}

// Re-hydrate session on page refresh if Supabase Auth still holds a valid token
supabase.auth.getSession().then(async ({ data }) => {
  if (data?.session?.user && !cachedSession) {
    try {
      const profile = await fetchStaffProfile(data.session.user.id);
      setCachedSession(profile);
    } catch {
      await supabase.auth.signOut();
      setCachedSession(null);
    }
  }
});

supabase.auth.onAuthStateChange((event) => {
  if (event === 'SIGNED_OUT') {
    setCachedSession(null);
  }
});

export const getSession = () => cachedSession;

export async function logout() {
  await supabase.auth.signOut();
  setCachedSession(null);
}

const need = (action) => {
  const s = getSession();
  if (!s) throw new ApiError('ERR-AUTH-01');
  const user = Pengguna.dari(s);
  if (!user.bisa(action)) throw new ApiError('ERR-AUTH-04');
  return { user, session: s };
};

export async function login(username, password) {
  const cleanUser = username?.trim();
  if (!cleanUser) throw new ApiError('ERR-VAL-07', 'Masukkan username');
  if ((password || '').length < 8) throw new ApiError('ERR-VAL-07', 'Password minimal 8 karakter');

  const email = cleanUser.includes('@') ? cleanUser : `${cleanUser}@${AUTH_DOMAIN}`;
  const { data, error } = await supabase.auth.signInWithPassword({ email, password });

  if (error || !data?.user) {
    if (error?.status === 429) throw new ApiError('ERR-AUTH-03');
    throw new ApiError('ERR-AUTH-02');
  }

  try {
    const profile = await fetchStaffProfile(data.user.id);
    setCachedSession(profile);
    return profile;
  } catch (err) {
    await supabase.auth.signOut();
    throw err instanceof ApiError ? err : new ApiError('ERR-AUTH-02');
  }
}

// Resolve active outlet/cafe/gudang for both logged-in staff and anonymous customers
async function getContext() {
  const s = getSession();
  if (s?.outletId && s?.cafeId) {
    return { outletId: s.outletId, cafeId: s.cafeId, gudangId: s.gudangId };
  }

  const { data: outlet, error } = await supabase
    .from('outlet')
    .select('outlet_id, cafe_id')
    .eq('status_outlet', 'AKTIF')
    .limit(1)
    .single();

  if (error || !outlet) throw new ApiError('ERR-REQ-02', 'Outlet aktif tidak ditemukan');

  const { data: gudang } = await supabase
    .from('gudang')
    .select('gudang_id')
    .eq('outlet_id', outlet.outlet_id)
    .maybeSingle();

  return {
    outletId: outlet.outlet_id,
    cafeId: outlet.cafe_id,
    gudangId: gudang?.gudang_id || null,
  };
}

// ---------- printer (local device setting) ----------
export const getPrinter = () => localStorage.getItem('mudco-printer') || 'sim';
export const setPrinter = (v) => localStorage.setItem('mudco-printer', v);
const printer = () => new PrinterService({ mode: getPrinter() });

// ---------- QR table lookup ----------
export async function resolveTable(kodeQr) {
  const token = String(kodeQr || '').trim();
  if (!token) throw new ApiError('ERR-VAL-01', 'QR Code tidak valid');

  const { data, error } = await supabase.rpc('cari_meja', { p_kode_qr: token });
  if (error) throw toApiError(error);
  if (!data?.meja_id || !data?.outlet_id || data.nomor_meja == null) {
    throw new ApiError('ERR-VAL-01', 'QR Code tidak valid, silakan hubungi staf');
  }

  return {
    mejaId: data.meja_id,
    tableNumber: Number(data.nomor_meja),
    outletId: data.outlet_id,
    outletName: data.nama_outlet || '',
    qrCode: token,
  };
}

// Resolve the QR first, then load only the menu belonging to that table's outlet.
export async function getCustomerMenu(kodeQr) {
  const table = await resolveTable(kodeQr);
  const menus = await getMenus({ outletId: table.outletId });
  return { table, menus };
}

// ---------- menus ----------
export async function getMenus({ all = false, outletId: requestedOutletId } = {}) {
  const outletId = requestedOutletId || (await getContext()).outletId;
  const { data, error } = await supabase
    .from('outlet_varian_menu')
    .select(`
      outlet_varian_id,
      harga_jual,
      status_ketersediaan,
      varian:varian_id (
        varian_id,
        nama_varian,
        ukuran,
        status_varian,
        menu:menu_id (
          menu_id,
          nama_menu,
          deskripsi,
          status_menu,
          image_path,
          kategori:kategori_id (
            kategori_id,
            nama_kategori
          )
        )
      )
    `)
    .eq('outlet_id', outletId);

  if (error) throw toApiError(error);

  return (data || [])
    .map((row) => {
      const v = row.varian;
      const m = v?.menu;
      const isActive = m?.status_menu === 'AKTIF' && v?.status_varian === 'AKTIF';
      const displayName =
        v?.nama_varian && v.nama_varian !== 'Regular' && v.nama_varian !== m?.nama_menu
          ? `${m?.nama_menu} (${v.nama_varian})`
          : m?.nama_menu || '';

      return {
        id: v?.varian_id,
        menuId: m?.menu_id,
        outletVarianId: row.outlet_varian_id,
        name: displayName,
        rawMenuName: m?.nama_menu || '',
        variantName: v?.nama_varian || 'Regular',
        category: m?.kategori?.nama_kategori || 'Lainnya',
        description: m?.deskripsi || '',
        price: Number(row.harga_jual ?? 0),
        costPrice: Number(row.harga_pokok ?? 0),
        imagePath: m?.image_path || '',
        isAvailable: row.status_ketersediaan === 'TERSEDIA',
        isActive,
      };
    })
    .filter((item) => item.id && (all || item.isActive))
    .sort((a, b) => a.category.localeCompare(b.category) || a.name.localeCompare(b.name));
}

async function uploadMenuImage(file, outletId) {
  if (!file) return null;

  const allowedTypes = {
    'image/jpeg': 'jpg',
    'image/png': 'png',
    'image/webp': 'webp',
  };

  const extension = allowedTypes[file.type];

  if (!extension) {
    throw new ApiError(
      'ERR-VAL-08',
      'Format gambar harus JPG, PNG, atau WEBP'
    );
  }

  if (file.size > 5 * 1024 * 1024) {
    throw new ApiError(
      'ERR-VAL-08',
      'Ukuran gambar maksimal 5 MB'
    );
  }

  const path = `${outletId}/${crypto.randomUUID()}.${extension}`;

  const { error } = await supabase.storage
    .from('menu-images')
    .upload(path, file, {
      contentType: file.type,
      upsert: false,
    });

  if (error) throw toApiError(error);

  return path;
}

async function removeMenuImage(path) {
  if (!path) return;

  const { error } = await supabase.storage
    .from('menu-images')
    .remove([path]);

  if (error) {
    console.warn('Could not remove old menu image:', error.message);
  }
}

export async function getCategories() {
  const { cafeId } = await getContext();
  const { data, error } = await supabase
    .from('kategori_menu')
    .select('kategori_id, nama_kategori, menu(count)')
    .eq('cafe_id', cafeId)
    .order('nama_kategori');
  if (error) throw toApiError(error);
  return data.map(c => ({ id: c.kategori_id, name: c.nama_kategori, menuCount: c.menu?.[0]?.count ?? 0 }));
}

// Only empty categories can go: menus (even inactive ones) keep pointing at theirs. The FK (on delete restrict) is the backstop.
async function _deleteCategory(id) {
  need('manageMenu');
  const { count, error: cErr } = await supabase.from('menu').select('menu_id', { count: 'exact', head: true }).eq('kategori_id', id);
  if (cErr) throw toApiError(cErr);
  if (count > 0) throw new ApiError('ERR-VAL-14');
  const { error } = await supabase.from('kategori_menu').delete().eq('kategori_id', id);
  if (error) throw toApiError(error);
}

async function _saveMenu(m) {
  need('manageMenu');

  const bad = MenuItem.fieldsBermasalah(m);
  if (bad.length) throw new ApiError('ERR-VAL-08', undefined, bad);

  const { outletId, cafeId } = await getContext();
  const categoryName = m.category.trim();
  const menuName = m.name.trim();
  const price = Number(m.price);

  // 1. Find or create kategori_menu
  let { data: kat } = await supabase
    .from('kategori_menu')
    .select('kategori_id')
    .eq('cafe_id', cafeId)
    .ilike('nama_kategori', categoryName)
    .maybeSingle();

  if (!kat) {
    const { data: createdKat, error: katErr } = await supabase
      .from('kategori_menu')
      .insert({
        cafe_id: cafeId,
        nama_kategori: categoryName,
      })
      .select('kategori_id')
      .single();

    if (katErr) throw toApiError(katErr);
    kat = createdKat;
  }

  // 2. Update existing menu
  if (m.id) {
    const { data: existingVar, error: varErr } = await supabase
      .from('varian_menu')
      .select('varian_id, menu_id')
      .eq('varian_id', m.id)
      .maybeSingle();

    if (varErr) throw toApiError(varErr);

    if (existingVar) {
      const { data: existingMenu, error: menuFetchErr } = await supabase
        .from('menu')
        .select('image_path')
        .eq('menu_id', existingVar.menu_id)
        .single();

      if (menuFetchErr) throw toApiError(menuFetchErr);

      // Upload a replacement only if the user selected a new file
      const newImagePath = m.imageFile
        ? await uploadMenuImage(m.imageFile, outletId)
        : null;

      const menuUpdate = {
        nama_menu: menuName,
        kategori_id: kat.kategori_id,
        deskripsi: (m.description || '').trim() || null,
      };

      if (newImagePath) {
        menuUpdate.image_path = newImagePath;
      }

      const { error: upMenuErr } = await supabase
        .from('menu')
        .update(menuUpdate)
        .eq('menu_id', existingVar.menu_id);

      if (upMenuErr) {
        if (newImagePath) await removeMenuImage(newImagePath);
        throw toApiError(upMenuErr);
      }

      const { error: upOvErr } = await supabase
        .from('outlet_varian_menu')
        .update({ harga_jual: price })
        .eq('outlet_id', outletId)
        .eq('varian_id', existingVar.varian_id);

      if (upOvErr) throw toApiError(upOvErr);

      // Remove the previous image only after the database update succeeds
      if (newImagePath && existingMenu?.image_path) {
        await removeMenuImage(existingMenu.image_path);
      }

      if (Array.isArray(m.recipe)) await saveRecipe(existingVar.varian_id, m.recipe);
      return;
    }
  }

  // 3. Create new menu
  const newImagePath = m.imageFile
    ? await uploadMenuImage(m.imageFile, outletId)
    : null;

  const { data: newMenu, error: menuErr } = await supabase
    .from('menu')
    .insert({
      kategori_id: kat.kategori_id,
      nama_menu: menuName,
      deskripsi: (m.description || '').trim() || null,
      status_menu: 'AKTIF',
      image_path: newImagePath,
    })
    .select('menu_id')
    .single();

  if (menuErr) {
    if (newImagePath) await removeMenuImage(newImagePath);
    throw toApiError(menuErr);
  }

  const { data: newVar, error: newVarErr } = await supabase
    .from('varian_menu')
    .insert({
      menu_id: newMenu.menu_id,
      nama_varian: 'Regular',
      status_varian: 'AKTIF',
    })
    .select('varian_id')
    .single();

  if (newVarErr) throw toApiError(newVarErr);

  const { error: ovErr } = await supabase
    .from('outlet_varian_menu')
    .insert({
      outlet_id: outletId,
      varian_id: newVar.varian_id,
      harga_jual: price,
      status_ketersediaan: m.isAvailable === false
        ? 'HABIS'
        : 'TERSEDIA',
    });

  if (ovErr) throw toApiError(ovErr);
  if (Array.isArray(m.recipe)) await saveRecipe(newVar.varian_id, m.recipe);
}

// recipe = what ONE portion of a menu uses; stock is deducted from it when an order is placed (migration 0007)
export async function getRecipe(varianId) {
  need('manageMenu');
  const { data, error } = await supabase
    .from('resep')
    .select('detail_resep(bahan_id, jumlah_bahan)')
    .eq('varian_id', varianId)
    .eq('status_resep', 'AKTIF')
    .order('nomor_versi', { ascending: false })
    .limit(1);
  if (error) throw toApiError(error);
  return (data?.[0]?.detail_resep || []).map((d) => ({ ingredientId: d.bahan_id, qty: Number(d.jumlah_bahan) }));
}

async function saveRecipe(varianId, recipe) {
  const items = recipe.filter((r) => r.ingredientId).map((r) => ({ bahan_id: r.ingredientId, jumlah: Number(r.qty) }));
  const { error } = await supabase.rpc('simpan_resep', { p_varian_id: varianId, p_items: items });
  if (error) throw toApiError(error);
}

async function _setAvailable(id, v) {
  need('manageMenu');
  const { outletId } = await getContext();
  const { error } = await supabase
    .from('outlet_varian_menu')
    .update({ status_ketersediaan: v ? 'TERSEDIA' : 'HABIS' })
    .eq('outlet_id', outletId)
    .eq('varian_id', id);
  if (error) throw toApiError(error);
}

async function _setActive(id, v) {
  need('manageMenu');
  const status = v ? 'AKTIF' : 'NONAKTIF';
  const { data: variant, error: fetchErr } = await supabase
    .from('varian_menu')
    .select('varian_id, menu_id')
    .eq('varian_id', id)
    .single();
  if (fetchErr) throw toApiError(fetchErr);

  const { error: varErr } = await supabase
    .from('varian_menu')
    .update({ status_varian: status })
    .eq('varian_id', id);
  if (varErr) throw toApiError(varErr);

  const { error: menuErr } = await supabase
    .from('menu')
    .update({ status_menu: status })
    .eq('menu_id', variant.menu_id);
  if (menuErr) throw toApiError(menuErr);
}

async function _deleteMenu(id) {
  need('manageMenu');
  // BR-35: soft delete only if ever ordered
  const { count, error: countErr } = await supabase
    .from('detail_pesanan')
    .select('detail_pesanan_id', { count: 'exact', head: true })
    .eq('varian_id', id);
  if (countErr) throw toApiError(countErr);
  if ((count ?? 0) > 0) throw new ApiError('ERR-VAL-09');

  const { data: variant } = await supabase
    .from('varian_menu')
    .select('menu_id')
    .eq('varian_id', id)
    .maybeSingle();

  const { error: ovErr } = await supabase.from('outlet_varian_menu').delete().eq('varian_id', id);
  if (ovErr) throw toApiError(ovErr);

  const { error: varErr } = await supabase.from('varian_menu').delete().eq('varian_id', id);
  if (varErr) throw toApiError(varErr);

  if (variant?.menu_id) {
    const { count: remaining } = await supabase
      .from('varian_menu')
      .select('varian_id', { count: 'exact', head: true })
      .eq('menu_id', variant.menu_id);
    if ((remaining ?? 0) === 0) {
      await supabase.from('menu').delete().eq('menu_id', variant.menu_id);
    }
  }
}

export function getMenuImageUrl(path) {
  if (!path) return '';

  const { data } = supabase.storage
    .from('menu-images')
    .getPublicUrl(path);

  return data.publicUrl;
}

// ---------- orders ----------
function mapOrderRow(row) {
  const pb = Array.isArray(row.pembayaran) ? row.pembayaran[0] : row.pembayaran;
  const items = (row.detail_pesanan || []).map((d) => {
    const menuName = d.varian?.menu?.nama_menu || '';
    const varName = d.varian?.nama_varian || '';
    const name = varName && varName !== 'Regular' && varName !== menuName ? `${menuName} (${varName})` : menuName;
    return {
      id: d.detail_pesanan_id,
      menuId: d.varian_id,
      name,
      price: Number(d.harga_saat_transaksi),
      quantity: d.jumlah,
      subtotal: Number(d.subtotal),
      customization: d.kustomisasi || '',
      status: d.status_item,
    };
  });

  const queueCode = row.nomor_antrean != null ? `OR${String(row.nomor_antrean).padStart(4, '0')}` : '';

  return {
    id: row.pesanan_id,
    pesanan_id: row.pesanan_id,
    number: queueCode,
    nomor_antrean: row.nomor_antrean,
    tableNumber: row.meja?.nomor_meja ?? null,
    nomor_meja: row.meja?.nomor_meja ?? null,
    customerName: row.nama_pelanggan || '',
    paymentMethod: pb?.metode_pembayaran || 'TUNAI',
    metode_pembayaran: pb?.metode_pembayaran || 'TUNAI',
    status: row.status_pesanan,
    status_pesanan: row.status_pesanan,
    createdAt: row.waktu_pesanan ? new Date(row.waktu_pesanan).getTime() : Date.now(),
    paidAt: pb?.waktu_pembayaran ? new Date(pb.waktu_pembayaran).getTime() : null,
    updatedAt: pb?.waktu_pembayaran ? new Date(pb.waktu_pembayaran).getTime() : new Date(row.waktu_pesanan).getTime(),
    total: Number(pb?.total_pembayaran ?? items.reduce((s, i) => s + i.subtotal, 0)),
    subtotal: Number(pb?.subtotal ?? 0),
    tax: Number(pb?.pajak ?? 0),
    serviceCharge: Number(pb?.biaya_layanan ?? 0),
    items,
    tx: pb && pb.status_pembayaran === 'LUNAS'
      ? {
          id: pb.pembayaran_id,
          orderId: row.pesanan_id,
          amount: Number(pb.total_pembayaran),
          printStatus: pb.status_cetak || 'BERHASIL',
          confirmedAt: pb.waktu_pembayaran ? new Date(pb.waktu_pembayaran).getTime() : null,
        }
      : null,
  };
}

async function _createOrder({ qrCode, paymentMethod, items, customerName, customerPhone }) {
  const token = String(qrCode || '').trim();
  if (!token) throw new ApiError('ERR-VAL-01', 'QR Code tidak valid');
  if (!Array.isArray(items) || items.length === 0) throw new ApiError('ERR-VAL-03');

  const payloadItems = items.map((it) => ({
    // The customer menu's `id` is varian_menu.varian_id, not menu.menu_id.
    varian_id: it.varianId,
    jumlah: Number(it.quantity),
    kustomisasi: it.kustomisasi || it.customization || '',
  }));

  if (payloadItems.some((it) => !it.varian_id || !Number.isInteger(it.jumlah) || it.jumlah < 1 || it.jumlah > 20)) {
    throw new ApiError('ERR-VAL-02');
  }

  const { data, error } = await supabase.rpc('buat_pesanan', {
    p_kode_qr: token,
    p_metode: paymentMethod,
    p_items: payloadItems,
    p_nama: customerName || null,
    p_telepon: customerPhone || null,
  });

  if (error) throw toApiError(error);
  if (!data?.pesanan_id) throw new ApiError('ERR-SYS-01', 'Supabase tidak mengembalikan data pesanan');

  return {
    ...data,
    id: data.pesanan_id,
    number: `OR${String(data.nomor_antrean).padStart(4, '0')}`,
    tableNumber: data.nomor_meja,
    status: data.status_pesanan,
    paymentMethod: data.metode_pembayaran,
    total: Number(data.total_pembayaran),
  };
}

export async function getOrder(id) {
  const { data, error } = await supabase.rpc('lihat_pesanan', { p_pesanan_id: id });
  if (error) throw toApiError(error);

  return {
    ...data,
    id: data.pesanan_id,
    number: `OR${String(data.nomor_antrean).padStart(4, '0')}`,
    tableNumber: data.nomor_meja,
    status: data.status_pesanan,
    paymentMethod: data.metode_pembayaran,
    total: Number(data.total_pembayaran),
    createdAt: data.waktu_pesanan ? new Date(data.waktu_pesanan).getTime() : Date.now(),
    items: (data.items || []).map((it) => ({
      name:
        it.nama_varian && it.nama_varian !== 'Regular' && it.nama_varian !== it.nama_menu
          ? `${it.nama_menu} (${it.nama_varian})`
          : it.nama_menu,
      quantity: it.jumlah,
      subtotal: Number(it.subtotal),
    })),
  };
}

export async function listOrders() {
  need('listOrders');
  const { data, error } = await supabase
    .from('pesanan')
    .select(`
      pesanan_id,
      nomor_antrean,
      nama_pelanggan,
      waktu_pesanan,
      status_pesanan,
      meja:meja_id ( nomor_meja ),
      pembayaran ( * ),
      detail_pesanan (
        detail_pesanan_id,
        varian_id,
        harga_saat_transaksi,
        jumlah,
        subtotal,
        kustomisasi,
        status_item,
        varian:varian_id (
          nama_varian,
          menu:menu_id ( nama_menu )
        )
      )
    `)
    .order('waktu_pesanan', { ascending: false });

  if (error) throw toApiError(error);
  return (data || []).map(mapOrderRow);
}

async function fetchSingleOrderForDomain(orderId) {
  const { data, error } = await supabase
    .from('pesanan')
    .select(`
      pesanan_id,
      nomor_antrean,
      nama_pelanggan,
      waktu_pesanan,
      status_pesanan,
      meja:meja_id ( nomor_meja ),
      pembayaran ( * ),
      detail_pesanan (
        detail_pesanan_id,
        varian_id,
        harga_saat_transaksi,
        jumlah,
        subtotal,
        kustomisasi,
        status_item,
        varian:varian_id (
          nama_varian,
          menu:menu_id ( nama_menu )
        )
      )
    `)
    .eq('pesanan_id', orderId)
    .single();

  if (error || !data) throw new ApiError('ERR-BIZ-01');
  return mapOrderRow(data);
}

async function _confirmPayment(orderId, uangDiterima) {
  const { user: kasir } = need('confirmPayment');
  const mapped = await fetchSingleOrderForDomain(orderId);
  const pesanan = Pesanan.from(mapped);

  // Validate cash tendered / payment rules via domain layer before committing on server
  const pembayaran = Pembayaran.untuk(pesanan.metode, mapped.total, uangDiterima);
  const pesan = kasir.konfirmasi(pesanan, pembayaran);

  const { error } = await supabase.rpc('konfirmasi_pembayaran', { p_pesanan_id: orderId });
  if (error) throw toApiError(error);

  const cetak = await printer().cetak(pesanan, new Nota());
  return { printStatus: cetak.status, message: pesan, nota: cetak.teks };
}

async function _cancelOrder(orderId) {
  need('cancelOrder');
  const { error } = await supabase.rpc('batalkan_pesanan', { p_pesanan_id: orderId });
  if (error) throw toApiError(error);
  return true;
}

async function _reprint(orderId) {
  need('reprint');
  const mapped = await fetchSingleOrderForDomain(orderId);
  if (!mapped.tx) throw new ApiError('ERR-BIZ-01');
  const { status } = await printer().cetak(Pesanan.from(mapped), new Nota());
  return status;
}

async function _setPrintStatus(orderId, status) {
  need('reprint');
  // Safe no-op if optional status_cetak column is not added to pembayaran
  await supabase.from('pembayaran').update({ status_cetak: status }).eq('pesanan_id', orderId);
}

async function _setStatus(orderId, to) {
  need('setStatus');
  const { error } = await supabase.rpc('ubah_status_pesanan', {
    p_pesanan_id: orderId,
    p_ke: to,
  });
  if (error) {
    const apiErr = toApiError(error);
    if (apiErr.code === 'ERR-SYS-05') return; // already in target status
    throw apiErr;
  }
}

// ---------- ingredients & stock ----------
export async function getStock() {
  need('manageStock');
  const { gudangId } = await getContext();
  if (!gudangId) throw new ApiError('ERR-REQ-02', 'Gudang tidak ditemukan');

  const [{ data: stokRows, error: stokErr }, { data: mutasiRows, error: mutasiErr }] = await Promise.all([
    supabase
      .from('stok')
      .select(`
        stok_id,
        jumlah_stok,
        stok_minimum,
        tanggal_pembaruan,
        bahan:bahan_id (
          bahan_id,
          nama_bahan,
          satuan_dasar,
          status_bahan
        )
      `)
      .eq('gudang_id', gudangId),
    supabase
      .from('mutasi_stok')
      .select(`
        mutasi_id,
        bahan_id,
        jenis_mutasi,
        jumlah_mutasi,
        stok_sebelum,
        stok_sesudah,
        tanggal_mutasi,
        alasan,
        bahan:bahan_id ( nama_bahan ),
        akun:akun_pencatat_id ( username )
      `)
      .eq('gudang_id', gudangId)
      .order('tanggal_mutasi', { ascending: false })
      .limit(100),
  ]);

  if (stokErr) throw toApiError(stokErr);
  if (mutasiErr) throw toApiError(mutasiErr);

  const mappedIngredients = (stokRows || []).map((r) => ({
    id: r.bahan?.bahan_id,
    stokId: r.stok_id,
    name: r.bahan?.nama_bahan || '',
    unit: r.bahan?.satuan_dasar || '',
    stockQty: Number(r.jumlah_stok ?? 0),
    minStock: Number(r.stok_minimum ?? 0),
    isActive: r.bahan?.status_bahan === 'AKTIF',
    updatedAt: r.tanggal_pembaruan ? new Date(r.tanggal_pembaruan).getTime() : Date.now(),
    riwayat: [],
  }));

  const inv = Inventori.dari(mappedIngredients);
  const lowSet = new Set(inv.menipis().map((b) => b.id));

  return {
    ingredients: inv.semua.map((b) => ({
      ...b.toJSON(),
      lowStock: lowSet.has(b.id),
    })),
    history: (mutasiRows || []).map((m) => ({
      id: m.mutasi_id,
      ingredientId: m.bahan_id,
      name: m.bahan?.nama_bahan || '',
      username: m.akun?.username || '',
      changeType: m.jenis_mutasi,
      quantity: Number(m.jumlah_mutasi),
      before: Number(m.stok_sebelum),
      after: Number(m.stok_sesudah),
      reason: m.alasan || '',
      createdAt: new Date(m.tanggal_mutasi).getTime(),
    })),
  };
}

async function _saveIngredient(i) {
  need('manageStock');
  const bad = BahanBaku.fieldsBermasalah(i);
  if (bad.length) throw new ApiError('ERR-VAL-10', undefined, bad);

  const { cafeId, gudangId } = await getContext();
  const cleanName = i.name.trim();

  // Duplicate name check
  let dupQuery = supabase
    .from('bahan_baku')
    .select('bahan_id')
    .eq('cafe_id', cafeId)
    .ilike('nama_bahan', cleanName);
  if (i.id) dupQuery = dupQuery.neq('bahan_id', i.id);
  const { data: dup } = await dupQuery.maybeSingle();
  if (dup) throw new ApiError('ERR-VAL-10', undefined, ['name']);

  if (i.id) {
    const { error: bahanErr } = await supabase
      .from('bahan_baku')
      .update({ nama_bahan: cleanName, satuan_dasar: i.unit.trim() })
      .eq('bahan_id', i.id);
    if (bahanErr) throw toApiError(bahanErr);

    // Update minimum threshold only; stock quantity changes exclusively via addStock (BR-39)
    const { error: stokErr } = await supabase.rpc('set_stok_minimum', {
      p_gudang_id: gudangId, p_bahan_id: i.id, p_minimum: Number(i.minStock),
    });
    if (stokErr) throw toApiError(stokErr);
    return;
  }

  const { data: newBahan, error: insBahanErr } = await supabase
    .from('bahan_baku')
    .insert({
      cafe_id: cafeId,
      nama_bahan: cleanName,
      satuan_dasar: i.unit.trim(),
      status_bahan: 'AKTIF',
    })
    .select('bahan_id')
    .single();
  if (insBahanErr) throw toApiError(insBahanErr);

  const { error: insStokErr } = await supabase.rpc('set_stok_minimum', {
    p_gudang_id: gudangId, p_bahan_id: newBahan.bahan_id, p_minimum: Number(i.minStock ?? 0),
  });
  if (insStokErr) throw toApiError(insStokErr);
  if (Number(i.stockQty) > 0) await _addStock({ ingredientId: newBahan.bahan_id, changeType: 'STOK_MASUK', quantity: i.stockQty, reason: 'Stok awal' });
}

async function _setIngredientActive(id, isActive) {
  need('manageStock');
  // BR-37: deactivate, never delete
  const { error } = await supabase
    .from('bahan_baku')
    .update({ status_bahan: isActive ? 'AKTIF' : 'NONAKTIF' })
    .eq('bahan_id', id);
  if (error) throw toApiError(error);
}

async function _addStock({ ingredientId, changeType, quantity, reason }) {
  need('manageStock');
  const { gudangId } = await getContext();
  const { data, error } = await supabase.rpc('catat_stok', {
    p_gudang_id: gudangId,
    p_bahan_id: ingredientId,
    p_jenis: changeType,
    p_jumlah: Number(quantity),
    p_alasan: reason || null,
  });
  if (error) throw toApiError(error);
  return {
    id: ingredientId,
    stockQty: Number(data.jumlah_stok),
    minStock: Number(data.stok_minimum),
    lowStock: Boolean(data.menipis),
  };
}

// ---------- tables (owner) ----------
async function outletAreaIds() {
  const { outletId } = await getContext();
  const { data, error } = await supabase.from('area_outlet').select('area_id').eq('outlet_id', outletId).order('area_id');
  if (error) throw toApiError(error);
  if (!data?.length) throw new ApiError('ERR-REQ-02', 'Area outlet belum ada');
  return data.map(a => a.area_id);
}

export async function listTables() {
  need('manageTables');
  const areas = await outletAreaIds();
  const { data, error } = await supabase
    .from('meja')
    .select('meja_id, nomor_meja, kode_qr, kapasitas, status_meja')
    .in('area_id', areas)
    .order('nomor_meja');
  if (error) throw toApiError(error);
  return data.map(r => ({ id: r.meja_id, number: Number(r.nomor_meja), qrCode: r.kode_qr, capacity: r.kapasitas, active: r.status_meja !== 'NONAKTIF' }));
}

// Adds `count` tables numbered after the current highest one, each with a random kode_qr (same format as seed.sql).
async function _addTables(count) {
  need('manageTables');
  const n = Number(count);
  if (!Number.isInteger(n) || n < 1 || n > 50) throw new ApiError('ERR-VAL-13');
  const areas = await outletAreaIds();
  const { data: last, error: lastErr } = await supabase
    .from('meja').select('nomor_meja').in('area_id', areas).order('nomor_meja', { ascending: false }).limit(1);
  if (lastErr) throw toApiError(lastErr);
  const start = Number(last?.[0]?.nomor_meja ?? 0) + 1;
  const rows = Array.from({ length: n }, (_, i) => ({
    area_id: areas[0], // ponytail: first area only; add an area picker when an outlet has several areas
    nomor_meja: start + i,
    kode_qr: 'mud-' + [...crypto.getRandomValues(new Uint8Array(6))].map(b => b.toString(16).padStart(2, '0')).join(''),
    kapasitas: 4,
  }));
  const { error } = await supabase.from('meja').insert(rows);
  if (error) throw toApiError(error);
}

// Deactivate, never delete: old orders keep pointing at the table. cari_meja / buat_pesanan reject NONAKTIF.
async function _setTableActive(id, active) {
  need('manageTables');
  const { error } = await supabase.from('meja').update({ status_meja: active ? 'TERSEDIA' : 'NONAKTIF' }).eq('meja_id', id);
  if (error) throw toApiError(error);
}

// ---------- report (BR-43) ----------
export async function getReport(from, to) {
  need('viewReport');
  const today = day(Date.now());
  if (!from || !to || from > to || to > today) throw new ApiError('ERR-VAL-12');

  const startIso = `${from}T00:00:00+07:00`;
  const endIso = `${to}T23:59:59.999+07:00`;

  const { data, error } = await supabase
    .from('pembayaran')
    .select(`
      pembayaran_id,
      total_pembayaran,
      metode_pembayaran,
      waktu_pembayaran,
      pesanan:pesanan_id (
        pesanan_id,
        nomor_antrean,
        nama_pelanggan,
        meja:meja_id ( nomor_meja ),
        detail_pesanan (
          varian_id,
          jumlah,
          subtotal,
          varian:varian_id (
            nama_varian,
            menu:menu_id ( nama_menu )
          )
        )
      )
    `)
    .eq('status_pembayaran', 'LUNAS')
    .gte('waktu_pembayaran', startIso)
    .lte('waktu_pembayaran', endIso)
    .order('waktu_pembayaran', { ascending: false });

  if (error) throw toApiError(error);

  const byMenu = {};
  const byDate = {};
  let totalOrders = 0;
  let totalRevenue = 0;

  for (const tx of data || []) {
    const txDate = day(tx.waktu_pembayaran);
    const txTotal = Number(tx.total_pembayaran ?? 0);
    totalOrders += 1;
    totalRevenue += txTotal;

    const dRow = (byDate[txDate] ||= {
      date: txDate,
      totalOrders: 0,
      totalRevenue: 0,
      totalCost: 0,
      estimatedProfit: 0,
      menus: [],
    });
    dRow.totalOrders += 1;
    dRow.totalRevenue += txTotal;
    dRow.estimatedProfit += txTotal;

    for (const item of tx.pesanan?.detail_pesanan || []) {
      const mName = item.varian?.menu?.nama_menu || '';
      const vName = item.varian?.nama_varian || '';
      const label = vName && vName !== 'Regular' && vName !== mName ? `${mName} (${vName})` : mName;

      const mRow = (byMenu[item.varian_id] ||= {
        menuId: item.varian_id,
        name: label,
        qtySold: 0,
        revenue: 0,
        cost: 0,
      });
      mRow.qtySold += item.jumlah;
      mRow.revenue += Number(item.subtotal ?? 0);
    }
  }

  return {
    totalOrders,
    totalRevenue,
    totalCost: 0,
    estimatedProfit: totalRevenue,
    payments: (data || []).map((tx) => ({
      id: tx.pembayaran_id,
      time: new Date(tx.waktu_pembayaran).getTime(),
      number: tx.pesanan?.nomor_antrean != null ? `OR${String(tx.pesanan.nomor_antrean).padStart(4, '0')}` : '',
      table: tx.pesanan?.meja?.nomor_meja ?? '',
      customer: tx.pesanan?.nama_pelanggan || '',
      method: tx.metode_pembayaran,
      total: Number(tx.total_pembayaran ?? 0),
    })),
    menus: Object.values(byMenu).sort((a, b) => b.qtySold - a.qtySold),
    history: Object.values(byDate).sort((a, b) => b.date.localeCompare(a.date)),
  };
}

// ---------- writes (each refreshes every live screen when done) ----------
export const deleteCategory = touch(_deleteCategory);
export const saveMenu = touch(_saveMenu);
export const setAvailable = touch(_setAvailable);
export const setActive = touch(_setActive);
export const deleteMenu = touch(_deleteMenu);
export const createOrder = touch(_createOrder);
export const confirmPayment = touch(_confirmPayment);
export const cancelOrder = touch(_cancelOrder);
export const reprint = touch(_reprint);
export const setPrintStatus = touch(_setPrintStatus);
export const setStatus = touch(_setStatus);
export const saveIngredient = touch(_saveIngredient);
export const setIngredientActive = touch(_setIngredientActive);
export const addStock = touch(_addStock);
export const addTables = touch(_addTables);
export const setTableActive = touch(_setTableActive);