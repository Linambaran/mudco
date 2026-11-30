import { useEffect } from 'react';
import { HOME, match, navigate, useLocation } from './router.jsx';
import { MSG, getSession } from './api.supabase.js';
import { ErrorBox, Logo, ToastHost, toast } from './ui.jsx';
import Home from './pages/Home.jsx';
import Menu from './pages/Menu.jsx';
import Checkout from './pages/Checkout.jsx';
import Status from './pages/Status.jsx';
import Login from './pages/Login.jsx';
import Kasir from './pages/Kasir.jsx';
import Barista from './pages/Barista.jsx';
import Owner from './pages/Owner.jsx';
import Stok from './pages/Stok.jsx';
import Meja from './pages/Meja.jsx';

// [path, page, required role] — QR validity is checked by the cari_meja RPC
const routes = [
  ['/', Home],
  ['/order/:tableId', Menu],
  ['/order/:tableId/checkout', Checkout],
  ['/order/:tableId/status/:orderId', Status],
  ['/login', Login],
  ['/kasir/pesanan', Kasir, 'KASIR'],
  ['/barista/antrian', Barista, 'BARISTA'],
  ['/pemilik/dashboard', Owner, 'PEMILIK'],
  ['/pemilik/stok', Stok, 'PEMILIK'],
  ['/pemilik/meja', Meja, 'PEMILIK'],
];

function Redirect({ to, msg }) {
  useEffect(() => { toast(msg); navigate(to, true); }, []);
  return null;
}
const Fail = ({ message, code }) => <div className="app"><header className="top"><Logo /></header><ErrorBox e={{ message, code }} /></div>;

export default function App() {
  const path = useLocation().split('?')[0].replace(/(.)\/$/, '$1');
  let page = <Fail message="Halaman tidak ditemukan" />;
  for (const [p, C, role] of routes) {
    const params = match(p, path);
    if (!params) continue;
    const s = getSession();
    if (role && !s) page = <Redirect to="/login" msg={MSG['ERR-AUTH-01']} />;      // BR-16
    else if (role && s.role !== role) page = <Redirect to={HOME[s.role]} msg={MSG['ERR-AUTH-04']} />; // BR-19 RBAC
    else page = <C key={path} {...params} />;
    break;
  }
  return <>{page}<ToastHost /></>;
}
