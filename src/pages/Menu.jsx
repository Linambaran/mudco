// SCR-01 Halaman Menu Pembeli — /order/:tableId
import { useState } from 'react';
import { Link } from '../router.jsx';
import { Icon, Logo, Modal, State, rp, useCart, useLive } from '../ui.jsx';
import {
  getCustomerMenu,
  getMenuImageUrl
} from '../api.supabase.js';

const initials = n => n.split(' ').map(w => w[0]).join('').slice(0, 2).toUpperCase();

export default function Menu({ tableId }) {
  const { cart, setQty, remove } = useCart(tableId);
  const q = useLive(() => getCustomerMenu(tableId), [tableId]);
  const [cat, setCat] = useState('Semua');
  const [s, setS] = useState('');
  const [detailId, setDetailId] = useState(null);
  const count = Object.values(cart).reduce((a, b) => a + b, 0);
  const checkout = `/order/${tableId}/checkout`;

  return (
    <div className="app">
      <header className="top">
        <Logo /><div className="grow" />
        <span className="pill">Self Order</span>
        <Link to={checkout} className="icon" aria-label="Keranjang"><Icon n="cart" />{count > 0 && <i>{count}</i>}</Link>
      </header>
      <State q={q}>{data => {
        const { table, menus } = data;
        const cats = ['Semua', ...new Set(menus.map(m => m.category))];
        const list = menus.filter(m => (cat === 'Semua' || m.category === cat) && m.name.toLowerCase().includes(s.toLowerCase()))
          .sort((a, b) => b.isAvailable - a.isAvailable); // sold-out last; sort is stable, so the original order is kept within each group
        const detail = menus.find(x => x.id === detailId);
        const total = menus.reduce((a, m) => a + (m.isAvailable ? (cart[m.id] || 0) * m.price : 0), 0);
        return <>
          <label className="search"><Icon n="search" size={18} /><input value={s} onChange={e => setS(e.target.value)} placeholder="Cari menu favorit..." aria-label="Cari menu" /></label>
          <div className="chips">{cats.map(c => <button key={c} className={'chip' + (c === cat ? ' on' : '')} onClick={() => setCat(c)}>{c}</button>)}</div>
          <h3>Menu</h3>
          {!list.length && <p className="muted center">Menu tidak ditemukan.</p>}
          <div className="grid">{list.map(m => {
            const n = cart[m.id] || 0;
            return (
              <div
                key={m.id}
                className={'card menu' + (m.isAvailable ? '' : ' off')}
                tabIndex={0}
                onClick={e => { if (!e.target.closest('button')) setDetailId(m.id); }}
                onKeyDown={e => { if (e.key === 'Enter' && e.target === e.currentTarget) setDetailId(m.id); }}
              >
                <div className="thumb">
                  {m.imagePath
                    ? <img src={getMenuImageUrl(m.imagePath)} alt={m.name} />
                    : initials(m.name)}
                  {n > 0
                    ? <span className="qty">
                      <button className="plus" aria-label={'Kurangi ' + m.name} onClick={() => n > 1 ? setQty(m.id, n - 1) : remove(m.id)}><Icon n="minus" size={16} /></button>
                      <b>{n}</b>
                      <button className="plus" disabled={!m.isAvailable} aria-label={'Tambah lagi ' + m.name} onClick={() => setQty(m.id, n + 1)}><Icon n="plus" size={16} /></button>
                    </span>
                    : <button className="plus" disabled={!m.isAvailable} aria-label={'Tambah ' + m.name} onClick={() => setQty(m.id, n + 1)}><Icon n="plus" size={16} /></button>}
                </div>
                <b>{m.name}</b>
                <div className={m.isAvailable ? 't-ok' : 't-no'}>{m.isAvailable ? 'Tersedia' : 'Habis'}</div>
                <div>{rp(m.price)}</div>
              </div>
            );
          })}</div>
          {detail && <MenuDetail m={detail} n={cart[detail.id] || 0} onClose={() => setDetailId(null)} setQty={setQty} remove={remove} />}
          {total > 0 && <Link to={checkout} className="total-bar"><div><small>TOTAL PESANAN</small><b>{rp(total)}</b></div><span className="btn sm amber">Lihat Pesanan →</span></Link>}
        </>;
      }}</State>
    </div>
  );
}

function MenuDetail({ m, n, onClose, setQty, remove }) {
  return (
    <Modal title={m.name} onClose={onClose}>
      {m.imagePath
        ? <img className="detail-img" src={getMenuImageUrl(m.imagePath)} alt={m.name} />
        : <div className="detail-img detail-ph">{initials(m.name)}</div>}
      <div className="row between">
        <span className="muted">{m.category}</span>
        <span className={m.isAvailable ? 't-ok' : 't-no'}>{m.isAvailable ? 'Tersedia' : 'Habis'}</span>
      </div>
      <b className="detail-price">{rp(m.price)}</b>
      <p className={m.description ? '' : 'muted'}>{m.description || 'Belum ada deskripsi untuk menu ini.'}</p>
      {n > 0
        ? <span className="step detail-step">
          <button aria-label={'Kurangi ' + m.name} onClick={() => n > 1 ? setQty(m.id, n - 1) : remove(m.id)}><Icon n="minus" size={14} /></button>
          <b>{n}</b>
          <button aria-label={'Tambah lagi ' + m.name} disabled={!m.isAvailable} onClick={() => setQty(m.id, n + 1)}><Icon n="plus" size={14} /></button>
        </span>
        : <button className="btn green" disabled={!m.isAvailable} onClick={() => setQty(m.id, 1)}>{m.isAvailable ? 'Tambah ke Pesanan' : 'Menu Habis'}</button>}
    </Modal>
  );
}
