
import QRCode from 'qrcode';
import fs from 'node:fs/promises';
import path from 'node:path';
import { stickerSvg } from '../src/sticker.js';

// Domain printed into the QR. Override per run:  BASE_URL=https://other.example npm run qr
const BASE_URL = (process.env.BASE_URL || 'https://mudco.vercel.app').replace(/\/$/, '');

const tables = [
  { number: 1, token: 'mud-e3e3d1bc1bf4' },
  { number: 2, token: 'mud-cca25a7b2750' },
  { number: 3, token: 'mud-cff47b7c86a1' },
  { number: 4, token: 'mud-1e90f37039b1' },
  { number: 5, token: 'mud-12bd1e01dcdd' },
  { number: 6, token: 'mud-00325c3352ce' },
  { number: 7, token: 'mud-d4ee766ed469' },
  { number: 8, token: 'mud-64ad58731b42' },
  { number: 9, token: 'mud-774ecf494b09' },
  { number: 10, token: 'mud-3661d5ee5adc' },
];

const output = path.resolve('generated-qr');
await fs.mkdir(output, { recursive: true });

for (const table of tables) {
  if (!table.token || table.token.startsWith('PASTE_')) {
    throw new Error(`Missing QR token for table ${table.number}`);
  }

  const url = `${BASE_URL}/order/${encodeURIComponent(table.token)}`;

  await QRCode.toFile(
    path.join(output, `table-${table.number}.png`),
    url,
    {
      type: 'png',
      width: 1000,
      margin: 4,
      errorCorrectionLevel: 'H',
      color: {
        dark: '#000000',
        light: '#FFFFFF',
      },
    }
  );

  await fs.writeFile(path.join(output, `sticker-${table.number}.svg`), stickerSvg(url, table.number));

  console.log(`Generated Table ${table.number}: ${url}`);
}

console.log(`\n${tables.length} QR codes + stickers saved in: ${output}`);
