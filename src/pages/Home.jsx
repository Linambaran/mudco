// Public landing page. Customer ordering must start from the unique QR token printed for a table.
import { Link } from '../router.jsx';
import { Logo } from '../ui.jsx';
import scanGuide from '../assets/scan-guide.svg';

const STEPS = [
  ['Pindai QR', 'Scan QR code yang ada di meja Anda.'],
  ['Pilih menu', 'Pilih makanan dan minuman, lalu kirim pesanan.'],
  ['Bayar & tunggu', 'Bayar, lalu pantau status pesanan Anda.'],
];

export default function Home() {
  return (
    <div className="app">
      <header className="top"><Logo /><div className="grow" /><Link to="/login" className="btn sm">Login Staf</Link></header>
      <div className="hero">
        <img src={scanGuide} alt="Contoh stiker QR di meja: pindai untuk memesan" />
        <div className="hero-txt">
          <h1>MUD.CO Self Order</h1>
          <p className="muted">Silakan pindai QR code yang tersedia di meja untuk membuka menu dan memulai pemesanan.</p>
        </div>
      </div>
      <h2 className="how-h">Cara memesan</h2>
      <ol className="how">
        {STEPS.map(([t, d], i) => (
          <li key={t}><span className="how-n">{i + 1}</span><div><b>{t}</b><small className="muted">{d}</small></div></li>
        ))}
      </ol>
    </div>
  );
}
