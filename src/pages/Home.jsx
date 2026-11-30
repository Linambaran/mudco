// Public landing page. Customer ordering must start from the unique QR token printed for a table.
import { Link } from '../router.jsx';
import { Logo } from '../ui.jsx';

export default function Home() {
  return (
    <div className="app">
      <header className="top"><Logo /><div className="grow" /><Link to="/login" className="btn sm">Login Staf</Link></header>
      <h1>MUD.CO Self Order</h1>
      <p className="muted">Silakan pindai QR code yang tersedia di meja untuk membuka menu dan memulai pemesanan.</p>
    </div>
  );
}
