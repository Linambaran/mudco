import re, docx, sys
# usage: python3 supabase/tools/gen_schema.py "Daftar Entitas Per Modul.docx" supabase/migrations/0001_schema.sql
from collections import OrderedDict
d = docx.Document(sys.argv[1])

def split_top(s):
    out, depth, cur = [], 0, ''
    for ch in s:
        if ch == '(' : depth += 1
        if ch == ')' : depth -= 1
        if ch == ',' and depth == 0: out.append(cur.strip()); cur = ''
        else: cur += ch
    if cur.strip(): out.append(cur.strip())
    return out

modules = []  # (module title, [(entity, [attr tokens])])
titles = [p.text for p in d.paragraphs if re.match(r'^\d+\. Modul', p.text)]
tables = OrderedDict()
for ti, t in enumerate(d.tables):
    ents = []
    for r in t.rows[1:]:
        c = [x.text.strip().replace('\n', ' ') for x in r.cells]
        ents.append((c[1].lower(), split_top(c[2])))
    modules.append((titles[ti], ents))

# ---- parse attributes ----
T = OrderedDict()   # table -> dict(cols=[...], pk=[...], uniques=[...], module=..)
for mt, ents in modules:
    for name, toks in ents:
        cols, pk, uniq = [], [], []
        for tk in toks:
            m = re.match(r'^UNIQUE\s*\((.+)\)$', tk)
            if m: uniq.append([x.strip() for x in m.group(1).split(',')]); continue
            m = re.match(r'^(\w+)\s*\((.+)\)$', tk)
            col, flags = (m.group(1), [f.strip() for f in m.group(2).split(',')]) if m else (tk, [])
            cols.append(dict(name=col, pk='PK' in flags, fk='FK' in flags, unique='UNIQUE' in flags, null='NULL' in flags))
            if 'PK' in flags: pk.append(col)
        T[name] = dict(cols=cols, pk=pk, uniq=uniq, module=mt)

# ---- FK targets ----
FK_OVERRIDE = {
 'akun_pengubah_id':'akun','akun_pencatat_id':'akun','akun_penyetuju_id':'akun','akun_pengaju_id':'akun','akun_penilai_id':'akun',
 'jadwal_asal_id':'jadwal_kerja','jadwal_pengganti_id':'jadwal_kerja','jadwal_id':'jadwal_kerja','legalitas_id':'legalitas_usaha',
 'kategori_id':'kategori_menu','varian_id':'varian_menu','bahan_id':'bahan_baku','level_keahlian_id':'level_keahlian',
 'area_id':'area_outlet','kategori_pengeluaran_id':'kategori_pengeluaran','tipe_pelanggan_id':'tipe_pelanggan',
}
PKCOL = {t: v['pk'][0] for t, v in T.items() if len(v['pk']) == 1}
PKTABLE = {}
for t, v in T.items():
    for c in v['pk']: PKTABLE.setdefault(c, t)
NO_FK = {'referensi_id'}
def fk_target(col):
    if col in FK_OVERRIDE: return FK_OVERRIDE[col]
    base = col[:-3]
    if base in T: return base
    if col in PKTABLE: return PKTABLE[col]
    raise SystemExit('no FK target for ' + col)

# ---- types ----
MONEY = {'harga_jual','harga_sewa','harga_satuan','harga_saat_transaksi','subtotal','total_gaji','tarif_per_shift','tarif_per_jam','tunjangan','potongan','nominal','nominal_diskon','total_diskon','pajak','biaya_layanan','total_pembayaran','nilai_diskon'}
QTY = {'jumlah_bahan','jumlah_stok','stok_minimum','jumlah_dipesan','jumlah_diterima','jumlah_mutasi','stok_sebelum','stok_sesudah'}
INTS = {'nomor_versi','jumlah','jumlah_tamu','kapasitas','nomor_antrean','referensi_id','tahun','jatah_awal','jumlah_terpakai','sisa_cuti','jumlah_shift','nomor_meja'}
TSTZ = {'tanggal_pembaruan','tanggal_mutasi','tanggal_review','tanggal_pengajuan','tanggal_persetujuan','tanggal_daftar'}
BOOL = {'menggunakan_ac','foto_utama','status_dibaca'}
def ctype(table, c):
    n = c['name']
    if c['pk'] or c['fk'] or n.endswith('_id'): return 'uuid'
    if n in BOOL: return 'boolean'
    if n in INTS: return 'integer'
    if n in MONEY: return 'numeric(14,2)'
    if n in QTY: return 'numeric(14,3)'
    if n in ('tarif_pajak','tarif_layanan'): return 'numeric(5,2)'
    if n in ('jumlah_jam','nilai') or n.startswith('nilai_'): return 'numeric(6,2)'
    if n.startswith('rating'): return 'smallint'
    if n.startswith('waktu_') or n in TSTZ: return 'timestamptz'
    if n.startswith('jam_'): return 'time'
    if n.startswith('tanggal_') or n in ('periode_gaji','berlaku_mulai','berlaku_sampai'): return 'date'
    return 'text'

NULLABLE = {'waktu_pembayaran','password_hash','keterangan','catatan','deskripsi','deskripsi_jabatan','email','alamat','nomor_telepon','tanggal_selesai','tanggal_kedaluwarsa','tanggal_persetujuan','waktu_check_in','waktu_check_out',
 'nomor_referensi','kustomisasi','komentar','komentar_aspek','catatan_evaluasi','rekomendasi','alasan','alasan_perpindahan','alasan_penutupan','syarat_ketentuan','nama_pelanggan',
 'tanggal_pembayaran','berlaku_sampai','nomor_dokumen','nama_penerbit','tanggal_jatuh_tempo','nomor_bukti','url_foto','keterangan_foto','ukuran','nilai','lokasi_gudang','jenis_outlet','harga_sewa',
 'nama_penyelenggara','penyelenggara','kategori_pelatihan','jenis_pelatihan','nomor_antrean','referensi_id','jumlah_dipesan'.replace('jumlah_dipesan','__x')}
NULLABLE.discard('__x')
DEFAULTS = {
 ('cafe','status_cafe'):"'AKTIF'",('outlet','status_outlet'):"'AKTIF'",('gudang','status_gudang'):"'AKTIF'",('karyawan','status_karyawan'):"'AKTIF'",
 ('akun','status_akun'):"'AKTIF'",('jabatan','status_jabatan'):"'AKTIF'",('menu','status_menu'):"'AKTIF'",('varian_menu','status_varian'):"'AKTIF'",
 ('bahan_baku','status_bahan'):"'AKTIF'",('area_outlet','status_area'):"'AKTIF'",('ruangan','status_ruangan'):"'AKTIF'",('pelanggan','status_pelanggan'):"'AKTIF'",
 ('role','status_role'):"'AKTIF'",('resep','status_resep'):"'AKTIF'",('promo','status_promo'):"'AKTIF'",('pengaturan_biaya_cafe','status_pengaturan'):"'AKTIF'",
 ('meja','status_meja'):"'TERSEDIA'",('outlet_varian_menu','status_ketersediaan'):"'TERSEDIA'",('outlet_fasilitas','status_ketersediaan'):"'TERSEDIA'",('ruangan_fasilitas','status_ketersediaan'):"'TERSEDIA'",
 ('pesanan','status_pesanan'):"'MENUNGGU'",('pembayaran','status_pembayaran'):"'MENUNGGU'",('detail_pesanan','status_item'):"'MENUNGGU'",
 ('pengajuan_tukar_shift','status_pengajuan'):"'DIAJUKAN'",('pengajuan_izin_cuti','status_pengajuan'):"'DIAJUKAN'",('pengadaan','status_pengadaan'):"'DIAJUKAN'",
 ('penggajian','status_pembayaran'):"'BELUM_DIBAYAR'",('review','status_review'):"'TAMPIL'",('notifikasi','status_dibaca'):'false',
 ('pesanan','waktu_pesanan'):'now()',('stok','tanggal_pembaruan'):'now()',('mutasi_stok','tanggal_mutasi'):'now()',('notifikasi','waktu_dibuat'):'now()',
 ('pelanggan','tanggal_daftar'):'now()',('review','tanggal_review'):'now()',('pengajuan_tukar_shift','tanggal_pengajuan'):'now()',('pengajuan_izin_cuti','tanggal_pengajuan'):'now()',
 ('pengadaan','tanggal_pengajuan'):'now()',('pesanan','jenis_pesanan'):"'DINE_IN'",('stok','jumlah_stok'):'0',('stok','stok_minimum'):'0',
 ('detail_pesanan','nominal_diskon'):'0',('pembayaran','total_diskon'):'0',('pembayaran','pajak'):'0',('pembayaran','biaya_layanan'):'0',
 ('penggajian','tunjangan'):'0',('penggajian','potongan'):'0',('akun','password_hash'):None,
}
CASCADE_PARENT = {'detail_resep','detail_pengadaan','detail_review','detail_reservasi','role_hak_akses','promo_menu','promo_tipe_pelanggan','foto_ruangan','ruangan_fasilitas','outlet_fasilitas','jam_operasional_outlet','karyawan_keahlian','peserta_pelatihan'}
PARENT = {'detail_resep':'resep_id','detail_pengadaan':'pengadaan_id','detail_review':'review_id','detail_reservasi':'reservasi_id','role_hak_akses':'role_id','promo_menu':'promo_id','promo_tipe_pelanggan':'promo_id','foto_ruangan':'ruangan_id','ruangan_fasilitas':'ruangan_id','outlet_fasilitas':'outlet_id','jam_operasional_outlet':'outlet_id','karyawan_keahlian':'karyawan_id','peserta_pelatihan':'pelatihan_id'}
CHECKS = {
 'pesanan': ["status_pesanan in ('MENUNGGU','DIBAYAR','DIPROSES','SELESAI')"],
 'pembayaran': ["metode_pembayaran in ('QRIS','TUNAI')","status_pembayaran in ('MENUNGGU','LUNAS')"],
 'detail_pesanan': ['jumlah between 1 and 20','harga_saat_transaksi >= 0'],
 'stok': ['jumlah_stok >= 0','stok_minimum >= 0'],
 'review': ['rating_keseluruhan between 1 and 5'], 'detail_review': ['rating between 1 and 5'],
 'detail_reservasi': ['(meja_id is not null) <> (ruangan_id is not null)'],
 'outlet_varian_menu': ['harga_jual >= 0'],
 'mutasi_stok': ["jenis_mutasi in ('STOK_MASUK','PENYESUAIAN','PEMAKAIAN')"],
}
UNIQ_EXTRA = {
 'role_hak_akses':[['role_id','hak_akses_id']],'promo_menu':[['promo_id','menu_id']],'promo_tipe_pelanggan':[['promo_id','tipe_pelanggan_id']],
 'outlet_fasilitas':[['outlet_id','fasilitas_id']],'ruangan_fasilitas':[['ruangan_id','fasilitas_id']],'karyawan_keahlian':[['karyawan_id','keahlian_id']],
 'peserta_pelatihan':[['pelatihan_id','karyawan_id']],'outlet_varian_menu':[['outlet_id','varian_id']],'detail_resep':[['resep_id','bahan_id']],
 'jatah_cuti_karyawan':[['karyawan_id','tahun']],'jam_operasional_outlet':[['outlet_id','hari']],'resep':[['varian_id','nomor_versi']],
}
PK_DEFAULT_NONE = {('akun','akun_id')}

# ---- topo order ----
deps = {t: set() for t in T}
for t, v in T.items():
    for c in v['cols']:
        if c['name'] in NO_FK: continue
        if (c['fk'] or (c['name'].endswith('_id') and not c['pk'])):
            x = fk_target(c['name'])
            if x != t: deps[t].add(x)
        elif c['pk'] and c['fk']: deps[t].add(fk_target(c['name']))
order, done = [], set()
while len(order) < len(T):
    prog = False
    for t in T:
        if t not in done and deps[t] <= done:
            order.append(t); done.add(t); prog = True
    if not prog: raise SystemExit('cycle: ' + str({t: deps[t] - done for t in T if t not in done}))

out = ['-- GENERATED from "Daftar Entitas Per Modul" (65 entitas, 9 modul). Table and column names are exactly as in the document.',
 '-- Assumptions where the document is silent (types, NOT NULL, defaults, CHECKs, extra UNIQUEs, ON DELETE) are listed in supabase/README.md.', '']
cur_mod = None
nfk = nidx = 0
for t in order:
    v = T[t]
    if v['module'] != cur_mod:
        cur_mod = v['module']; out += ['', f'-- ===== {cur_mod} =====']
    lines, fks = [], []
    for c in v['cols']:
        n = c['name']; ty = ctype(t, c)
        parts = [f'  {n} {ty}']
        if c['pk'] and len(v['pk']) == 1 and (t, n) not in PK_DEFAULT_NONE: parts.append('primary key default gen_random_uuid()')
        elif c['pk'] and len(v['pk']) == 1: parts.append('primary key')
        else:
            nullable = c['null'] or (n in NULLABLE and not c['fk'] and not c['pk'])
            if not nullable and not c['pk']: parts.append('not null')
            if (t, n) in DEFAULTS and DEFAULTS[(t, n)] is not None: parts.append('default ' + DEFAULTS[(t, n)])
            if c['unique']: parts.append('unique')
        if (t, n) in DEFAULTS and c['pk'] is False and 'default' not in ' '.join(parts) and DEFAULTS[(t, n)]: parts.append('default ' + DEFAULTS[(t, n)])
        lines.append(' '.join(parts))
    if len(v['pk']) > 1: lines.append(f"  primary key ({', '.join(v['pk'])})")
    for u in v['uniq'] + UNIQ_EXTRA.get(t, []): lines.append(f"  unique ({', '.join(u)})")
    for i, ck in enumerate(CHECKS.get(t, [])): lines.append(f'  check ({ck})')
    for c in v['cols']:
        if c['name'] in NO_FK: continue
        if (c['fk'] or c['name'].endswith('_id')) and not (c['pk'] and not c['fk']):
            tgt = fk_target(c['name'])
            if tgt == t and c['pk']: continue
            od = 'cascade' if PARENT.get(t) == c['name'] else 'restrict'
            lines.append(f"  foreign key ({c['name']}) references {tgt}({PKCOL[tgt]}) on delete {od}")
            nfk += 1
    out.append(f'create table {t} (\n' + ',\n'.join(lines) + '\n);')
    for c in v['cols']:
        if c['name'] not in NO_FK and (c['fk'] or c['name'].endswith('_id')) and not c['pk'] and not c['unique']:
            out.append(f"create index idx_{t}_{c['name']} on {t}({c['name']});"); nidx += 1
    out.append('')
open(sys.argv[2], 'w').write('\n'.join(out))
print(len(T), 'tables', nfk, 'fks', nidx, 'indexes')
for mt, ents in modules: print(mt, len(ents))
