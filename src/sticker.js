// Round MUD.CO table sticker as an SVG string (QR + table number), plus a print helper.
import QRCode from 'qrcode';

const BROWN = '#4b2e1e', CREAM = '#f6f1e9', AMBER = '#f2b544', MUTED = '#8a7f76';
const COFFEE = 'M4 9h13v5a5 5 0 01-5 5H9a5 5 0 01-5-5zM17 10h2a2 2 0 010 4h-2M8 2v3M12 2v3';
const FONT = "'Plus Jakarta Sans', Poppins, sans-serif";

const text = (x, y, size, weight, fill, s, extra = '') =>
  `<text x="${x}" y="${y}" text-anchor="middle" font-family="${FONT}" font-size="${size}" font-weight="${weight}" fill="${fill}" ${extra}>${s}</text>`;

function qrRects(url, x0, y0, size) {
  const { size: n, data } = QRCode.create(url, { errorCorrectionLevel: 'M' }).modules;
  const c = size / n;
  let out = '';
  for (let i = 0; i < n; i++) for (let j = 0; j < n; j++) {
    if (data[i * n + j]) out += `<rect x="${(x0 + j * c).toFixed(2)}" y="${(y0 + i * c).toFixed(2)}" width="${(c + 0.4).toFixed(2)}" height="${(c + 0.4).toFixed(2)}"/>`;
  }
  return out;
}

export function stickerSvg(url, meja) {
  const digits = String(meja).length;
  const num = digits <= 1 ? 190 : digits === 2 ? 150 : 115;
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1000 1000">
<circle cx="500" cy="500" r="500" fill="${CREAM}"/>
<circle cx="500" cy="500" r="488" fill="none" stroke="${BROWN}" stroke-width="24"/>
<circle cx="500" cy="500" r="458" fill="none" stroke="${AMBER}" stroke-width="4"/>
<circle cx="500" cy="140" r="54" fill="${BROWN}"/>
<g transform="translate(${500 - 12.5 * 2.6} ${140 - 10.5 * 2.6}) scale(2.6)" fill="none" stroke="#fff" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="${COFFEE}"/></g>
${text(500, 238, 46, 700, BROWN, 'MUD.CO', 'letter-spacing="5"')}
${text(500, 270, 19, 500, MUTED, 'COFFEE &amp; EATERY', 'letter-spacing="6"')}
${text(500, 372, 78, 700, BROWN, 'Scan &amp; Pesan')}
${text(500, 414, 26, 500, MUTED, 'Pindai QR, pilih menu, lalu bayar.')}
<rect x="170" y="450" width="330" height="330" rx="30" fill="#fff" stroke="${BROWN}" stroke-width="4"/>
<g fill="${BROWN}" shape-rendering="crispEdges">${qrRects(url, 203, 483, 264)}</g>
<rect x="530" y="450" width="300" height="330" rx="30" fill="${BROWN}"/>
${text(680, 524, 40, 700, AMBER, 'MEJA', 'letter-spacing="8"')}
${text(680, Math.round(564 + num * 0.72), num, 800, '#fff', meja)}
<rect x="290" y="812" width="420" height="58" rx="29" fill="${AMBER}"/>
${text(500, 850, 24, 700, BROWN, 'Pindai dengan kamera HP')}
</svg>`;
}

// Opens a clean window with only the sticker (90 mm) and prints it. Returns false if the pop-up was blocked.
export function printSticker(svg) {
  const w = window.open('', '_blank');
  if (!w) return false;
  w.document.write(`<!doctype html><title>Stiker QR Meja</title>
<link href="https://fonts.googleapis.com/css2?family=Plus+Jakarta+Sans:wght@500;700;800&display=swap" rel="stylesheet">
<style>@page{margin:0}body{margin:0;display:grid;place-items:center;min-height:100vh}svg{width:90mm;height:90mm}</style>${svg}`);
  w.document.close();
  (w.document.fonts?.ready ?? Promise.resolve()).then(() => w.print());
  return true;
}
