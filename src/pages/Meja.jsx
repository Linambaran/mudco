// SCR-09 Manajemen Meja Pemilik — /pemilik/meja  (add tables, print each table's QR sticker)
import { useState } from 'react';
import QRCode from 'qrcode';
import { addTables, listTables, setTableActive } from '../api.supabase.js';
import { printSticker, stickerSvg } from '../sticker.js';
import { Badge, Field, Icon, Modal, OWNER_NAV, Staff, State, act, toast, useLive } from '../ui.jsx';

// Domain printed into the QR. Set VITE_PUBLIC_URL (e.g. https://mudco.vercel.app) in .env.local and in Vercel; falls back to the current address.
const BASE = (import.meta.env.VITE_PUBLIC_URL || location.origin).replace(/\/$/, '');

export default function Meja() {
  const [tick, setTick] = useState(0);
  const q = useLive(listTables, [tick]);
  const [adding, setAdding] = useState(false);
  const [qr, setQr] = useState(null);
  const reload = () => setTick(t => t + 1);
  const toggle = t => act(async () => { await setTableActive(t.id, !t.active); reload(); toast(`Meja ${t.number} ${t.active ? 'dinonaktifkan' : 'diaktifkan'}`, 'ok'); });
  return (
    <Staff nav={OWNER_NAV} title="Manajemen Meja" sub="Tambah meja dan cetak stiker QR"
      right={<button className="btn sm green" onClick={() => setAdding(true)}><Icon n="plus" size={14} /> Meja</button>}>
      <State q={q}>{tables => tables.length
        ? <div className="scroll"><table className="tbl"><thead><tr><th>Meja</th><th className="num">Kapasitas</th><th>Status</th><th /></tr></thead><tbody>
          {tables.map(t => (
            <tr key={t.id} className={t.active ? '' : 'off'}>
              <td><b>{t.number}</b></td><td className="num">{t.capacity}</td>
              <td>{t.active ? <Badge s="SELESAI">Aktif</Badge> : <Badge s="GAGAL">Nonaktif</Badge>}</td>
              <td className="num">
                <button className="btn sm green" onClick={() => setQr(t)}>QR</button>{' '}
                <button className="btn sm ghost" onClick={() => toggle(t)}>{t.active ? 'Nonaktifkan' : 'Aktifkan'}</button>
              </td>
            </tr>))}
        </tbody></table></div>
        : <p className="muted center">Belum ada meja.</p>}
      </State>
      {adding && <AddForm onClose={() => setAdding(false)} onDone={reload} />}
      {qr && <QrModal t={qr} onClose={() => setQr(null)} />}
    </Staff>
  );
}

function AddForm({ onClose, onDone }) {
  const [n, setN] = useState('1');
  const submit = async e => {
    e.preventDefault();
    try { await addTables(n); onDone(); onClose(); toast(`${n} meja ditambahkan`, 'ok'); } catch (err) { toast(err.message); }
  };
  return (
    <Modal title="Tambah Meja" onClose={onClose}>
      <form className="list" onSubmit={submit}>
        <Field label="Jumlah meja yang ditambah (1–50)"><input type="number" min="1" max="50" value={n} onChange={e => setN(e.target.value)} /></Field>
        <p className="muted">Nomor dilanjutkan dari meja terakhir. Kode QR dibuat otomatis.</p>
        <button className="btn green">Tambah</button>
      </form>
    </Modal>
  );
}

function QrModal({ t, onClose }) {
  const url = `${BASE}/order/${t.qrCode}`;
  const svg = stickerSvg(url, t.number);
  const raw = async () => {
    const a = document.createElement('a');
    a.href = await QRCode.toDataURL(url, { width: 1000, margin: 4, errorCorrectionLevel: 'H' });
    a.download = `table-${t.number}.png`;
    a.click();
  };
  return (
    <Modal title={`Stiker QR Meja ${t.number}`} onClose={onClose}>
      <div className="sticker" dangerouslySetInnerHTML={{ __html: svg }} />
      <button className="btn green" onClick={() => printSticker(svg) || toast('Izinkan pop-up untuk mencetak')}>Cetak stiker</button>
      <button className="btn ghost" onClick={raw}>Unduh QR (PNG)</button>
      <p className="muted">QR mengarah ke {BASE}</p>
    </Modal>
  );
}
