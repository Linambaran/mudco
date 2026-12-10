// SCR-06 Dashboard & Manajemen Menu Pemilik — /pemilik/dashboard (?tab=menu)
import { useEffect, useState } from 'react';
import { useLocation } from '../router.jsx';

import {
  deleteCategory,
  deleteMenu,
  getCategories,
  getMenus,
  getRecipe,
  getStock,
  getReport,
  getMenuImageUrl,
  saveMenu,
  setActive,
  setAvailable,
} from '../api.supabase.js';

import {
  Staff,
  OWNER_NAV,
  useLive,
  State,
  Field,
  Icon,
  Badge,
  rp,
  dt,
  act,
  toast,
  Modal,
} from '../ui.jsx';

export default function Owner() {
  const menu = new URLSearchParams(useLocation().split('?')[1]).get('tab') === 'menu';
  return (
    <Staff nav={OWNER_NAV} title={menu ? 'Manajemen Menu' : 'Laporan Keuangan'} sub={menu ? 'Kelola daftar menu, harga, dan ketersediaan' : 'Rekap penjualan dan estimasi laba'}>
      {menu ? <MenuTab /> : <Report />}
    </Staff>
  );
}

const Tbl = ({ head, children }) => (
  <div className="scroll"><table className="tbl"><thead><tr>{head.map((h, i) => <th key={h} className={i ? 'num' : ''}>{h}</th>)}</tr></thead><tbody>{children}</tbody></table></div>
);

function Report() {
  const today = new Date().toLocaleDateString('sv-SE');
  const [from, setFrom] = useState(today);
  const [to, setTo] = useState(today);
  const [method, setMethod] = useState('');
  const q = useLive(() => getReport(from, to), [from, to]);
  return <>
    <div className="row">
      <Field label="Dari"><input type="date" max={today} value={from} onChange={e => setFrom(e.target.value)} /></Field>
      <Field label="Sampai"><input type="date" max={today} value={to} onChange={e => setTo(e.target.value)} /></Field>
    </div>
    <State q={q}>{r => <>
      <div className="stats">
        <div className="stat"><small>Total Pesanan</small><b>{r.totalOrders}</b></div>
        <div className="stat"><small>Omzet</small><b>{rp(r.totalRevenue)}</b></div>
        <div className="stat"><small>Total HPP</small><b>{rp(r.totalCost)}</b></div>
        <div className="stat"><small>Estimasi Laba</small><b>{rp(r.estimatedProfit)}</b></div>
      </div>
      <h3>Penjualan per Menu</h3>
      {r.menus.length
        ? <Tbl head={['Menu', 'Terjual', 'Omzet', 'HPP', 'Laba']}>{r.menus.map(m => (
          <tr key={m.menuId}><td>{m.name}</td><td className="num">{m.qtySold}</td><td className="num">{rp(m.revenue)}</td><td className="num">{rp(m.cost)}</td><td className="num">{rp(m.revenue - m.cost)}</td></tr>))}</Tbl>
        : <p className="muted center">Belum ada transaksi pada periode ini.</p>}
      <Payments list={r.payments} method={method} setMethod={setMethod} />
      <h3>Riwayat Rekap Harian</h3>
      <Tbl head={['Tanggal', 'Pesanan', 'Omzet', 'HPP', 'Laba']}>{r.history.map(h => (
        <tr key={h.date} className="click" onClick={() => { setFrom(h.date); setTo(h.date); }}>
          <td>{h.date}</td><td className="num">{h.totalOrders}</td><td className="num">{rp(h.totalRevenue)}</td><td className="num">{rp(h.totalCost)}</td><td className="num">{rp(h.estimatedProfit)}</td></tr>))}</Tbl>
    </>}</State>
  </>;
}

function Payments({ list, method, setMethod }) {
  const rows = list.filter(p => !method || p.method === method);
  return <>
    <h3>Daftar Pembayaran Berhasil</h3>
    <div className="row">
      <Field label="Metode"><select value={method} onChange={e => setMethod(e.target.value)}><option value="">Semua</option><option value="QRIS">QRIS</option><option value="TUNAI">Tunai</option></select></Field>
    </div>
    {rows.length
      ? <><Tbl head={['Waktu', 'Pesanan', 'Meja', 'Metode', 'Total']}>{rows.map(p => (
        <tr key={p.id}><td>{dt(p.time)}</td><td>{p.number}{p.customer && <div className="muted">{p.customer}</div>}</td><td className="num">{p.table}</td><td className="num">{p.method === 'TUNAI' ? 'Tunai' : 'QRIS'}</td><td className="num">{rp(p.total)}</td></tr>))}</Tbl>
        <p className="muted">{rows.length} pembayaran · {rp(rows.reduce((a, p) => a + p.total, 0))}</p></>
      : <p className="muted center">Belum ada pembayaran pada periode ini.</p>}
  </>;
}

function MenuTab() {
  const q = useLive(() => getMenus({ all: true }));
  const [edit, setEdit] = useState(null);
  const [showCats, setShowCats] = useState(false);

  return <>
    <button
      className="btn green"
      onClick={() => setEdit({
        name: '',
        category: '',
        price: '',
        costPrice: '',
        description: '',
        imagePath: '',
      })}
    >
      <Icon n="plus" size={16} /> Tambah Menu
    </button>
    <button className="btn ghost" style={{ marginTop: 8 }} onClick={() => setShowCats(true)}>Kelola Kategori</button>

    <State q={q}>
      {menus => <div className="list" style={{ marginTop: 12 }}>
        {menus.map(m => (
          <div
            key={m.id}
            className={'card row between' + (m.isActive ? '' : ' off')}
          >
            <div>
              <b>{m.name}</b>
              {!m.isActive && <Badge s="GAGAL">Nonaktif</Badge>}
              <div className="muted">
                {m.category} · {rp(m.price)} · HPP {rp(m.costPrice)}
              </div>
            </div>

            <div className="row">
              <label className="row" title="Tersedia / Habis">
                <span className="switch">
                  <input
                    type="checkbox"
                    checked={m.isAvailable}
                    onChange={e => act(() => setAvailable(m.id, e.target.checked))}
                    aria-label={'Tersedia ' + m.name}
                  />
                  <span />
                </span>
                <small className={m.isAvailable ? 't-ok' : 't-no'}>
                  {m.isAvailable ? 'Tersedia' : 'Habis'}
                </small>
              </label>

              <button
                className="btn sm ghost"
                onClick={() => setEdit(m)}
              >
                Ubah
              </button>
            </div>
          </div>
        ))}
      </div>}
    </State>

    {showCats && <CategoryModal onClose={() => setShowCats(false)} />}

    {edit && (
      <MenuForm
        init={edit}
        onClose={() => setEdit(null)}
      />
    )}
  </>;
}

function CategoryModal({ onClose }) {
  const [tick, setTick] = useState(0);
  const q = useLive(getCategories, [tick]);
  const remove = c => act(async () => { await deleteCategory(c.id); setTick(t => t + 1); toast(`Kategori ${c.name} dihapus`, 'ok'); });
  return (
    <Modal title="Kelola Kategori" onClose={onClose}>
      <State q={q}>{cats => cats.length
        ? <div className="list">{cats.map(c => (
          <div key={c.id} className="card row between">
            <div><b>{c.name}</b><div className="muted">{c.menuCount} menu</div></div>
            <button className="btn sm ghost" disabled={c.menuCount > 0} title={c.menuCount > 0 ? 'Masih dipakai menu' : ''} onClick={() => remove(c)}>Hapus</button>
          </div>))}
          <p className="muted">Kategori yang masih dipakai menu tidak bisa dihapus. Pindahkan menunya lewat tombol “Ubah” terlebih dahulu.</p>
        </div>
        : <p className="muted center">Belum ada kategori.</p>}
      </State>
    </Modal>
  );
}

const NEW_CAT = '__new__';

function MenuForm({ init, onClose }) {
  const [f, setF] = useState(init);
  const [bad, setBad] = useState([]);
  const [imageFile, setImageFile] = useState(null);
  const [preview, setPreview] = useState('');
  const cats = useLive(getCategories).data ?? [];
  const ingredients = (useLive(getStock).data?.ingredients ?? []).filter(i => i.isActive);
  const [recipe, setRecipe] = useState(f.id ? undefined : []); // undefined = still loading; saving it then would wipe the recipe
  const [newCat, setNewCat] = useState(false); // true = the owner is typing a brand-new category

  useEffect(() => { if (f.id) getRecipe(f.id).then(setRecipe).catch(e => toast(e.message)); }, []); // eslint-disable-line react-hooks/exhaustive-deps
  const setRow = (i, patch) => setRecipe(recipe.map((r, j) => (j === i ? { ...r, ...patch } : r)));

  // Create and clean up the local image preview URL
  useEffect(() => {
    if (!imageFile) {
      setPreview('');
      return;
    }

    const url = URL.createObjectURL(imageFile);
    setPreview(url);

    return () => URL.revokeObjectURL(url);
  }, [imageFile]);

  const set = k => e => {
    setF({ ...f, [k]: e.target.value });
  };

  const handleImageChange = e => {
    const file = e.target.files?.[0];
    if (!file) return;

    const allowedTypes = [
      'image/jpeg',
      'image/png',
      'image/webp',
    ];

    if (!allowedTypes.includes(file.type)) {
      toast('Format gambar harus JPG, PNG, atau WEBP');
      e.target.value = '';
      return;
    }

    if (file.size > 5 * 1024 * 1024) {
      toast('Ukuran gambar maksimal 5 MB');
      e.target.value = '';
      return;
    }

    setImageFile(file);
  };

  const run = async (fn, ok) => {
    try {
      await fn();
      if (ok) toast(ok, 'ok');
      onClose();
    } catch (e) {
      setBad(e.fields || []);
      toast(e.message);
    }
  };

  return (
    <Modal
      title={f.id ? 'Ubah Menu' : 'Tambah Menu'}
      onClose={onClose}
    >
      <form
        className="list"
        onSubmit={e => {
          e.preventDefault();
          if (recipe === undefined) return toast('Resep masih dimuat, coba lagi sebentar');
          run(() => saveMenu({ ...f, imageFile, recipe }), f.id ? `Menu ${f.name.trim()} diperbarui` : `Menu ${f.name.trim()} ditambahkan`);
        }}
      >
        <Field
          label="Nama Menu (3–100 karakter)"
          bad={bad.includes('name')}
        >
          <input
            value={f.name}
            onChange={set('name')}
          />
        </Field>

        <Field
          label="Kategori"
          bad={bad.includes('category')}
        >
          <select
            value={newCat ? NEW_CAT : f.category}
            onChange={e => {
              const v = e.target.value;
              setNewCat(v === NEW_CAT);
              setF({ ...f, category: v === NEW_CAT ? '' : v });
            }}
          >
            <option value="" disabled>Pilih kategori</option>
            {[...new Set([...cats.map(c => c.name), f.category].filter(Boolean))].map(c => <option key={c} value={c}>{c}</option>)}
            <option value={NEW_CAT}>+ Kategori baru…</option>
          </select>
          {newCat && (
            <input
              autoFocus
              placeholder="Nama kategori baru"
              value={f.category}
              onChange={set('category')}
            />
          )}
        </Field>

        <Field
          label="Harga Jual (> 0)"
          bad={bad.includes('price')}
        >
          <input
            type="number"
            min="0"
            value={f.price}
            onChange={set('price')}
          />
        </Field>

        <Field
          label="HPP / Harga Pokok (≥ 0)"
          bad={bad.includes('costPrice')}
        >
          <input
            type="number"
            min="0"
            value={f.costPrice}
            onChange={set('costPrice')}
          />
        </Field>

        <Field label="Deskripsi (opsional)">
          <textarea
            rows="3"
            maxLength="300"
            value={f.description || ''}
            onChange={set('description')}
          />
        </Field>

        <Field label="Resep: bahan untuk 1 porsi (opsional)">
          {recipe === undefined && <small className="muted">Memuat resep…</small>}
          {(recipe ?? []).map((r, i) => {
            const unit = ingredients.find(b => b.id === r.ingredientId)?.unit;
            return (
              <div key={i} className="row" style={{ gap: 6, marginBottom: 6 }}>
                <select value={r.ingredientId} onChange={e => setRow(i, { ingredientId: e.target.value })}>
                  <option value="" disabled>Pilih bahan</option>
                  {ingredients.map(b => <option key={b.id} value={b.id}>{b.name}</option>)}
                </select>
                <input type="number" min="0" step="any" style={{ width: 90 }} value={r.qty} onChange={e => setRow(i, { qty: e.target.value })} aria-label="Takaran" />
                <span className="muted">{unit}</span>
                <button type="button" className="btn ghost sm" aria-label="Hapus bahan" onClick={() => setRecipe(recipe.filter((_, j) => j !== i))}>×</button>
              </div>
            );
          })}
          <button type="button" className="btn ghost sm" disabled={recipe === undefined} onClick={() => setRecipe([...recipe, { ingredientId: '', qty: '' }])}>+ Bahan</button>
          <small className="muted">Stok berkurang otomatis tiap pesanan dibuat, dan menu otomatis Habis bila bahan kurang untuk 1 porsi. Kosongkan bila stok menu ini tidak dilacak.</small>
        </Field>

        <Field label="Foto Menu (opsional)">
          <input
            type="file"
            accept="image/jpeg,image/png,image/webp"
            onChange={handleImageChange}
          />
        </Field>

        {(preview || f.imagePath) && (
          <div className="list">
            <small className="muted">
              {imageFile ? 'Preview gambar baru' : 'Gambar saat ini'}
            </small>

            <img
              src={preview || getMenuImageUrl(f.imagePath)}
              alt="Preview menu"
              style={{
                width: '100%',
                maxWidth: 220,
                height: 150,
                objectFit: 'cover',
                borderRadius: 10,
              }}
            />
          </div>
        )}

        <button className="btn green" type="submit">
          Simpan Perubahan
        </button>

        {f.id && <>
          <button
            type="button"
            className="btn ghost"
            onClick={() => run(() => setActive(f.id, !f.isActive), f.isActive ? 'Menu dinonaktifkan' : 'Menu diaktifkan')}
          >
            {f.isActive ? 'Nonaktifkan Menu' : 'Aktifkan Menu'}
          </button>

          <button
            type="button"
            className="btn danger"
            onClick={() => run(() => deleteMenu(f.id), 'Menu dihapus')}
          >
            Hapus Permanen
          </button>
        </>}
      </form>
    </Modal>
  );
}