"""Reporte conf/design.html dans les pages deja generees, sans relancer pandoc.
    python conf/reporter-design.py DOSSIER_DU_PROJET"""
import glob, os, re, sys
R = sys.argv[1]
def lire(p): return open(p, encoding='utf-8', newline='').read()
frag = lire(os.path.join(R, 'conf', 'design.html')).replace('\r\n', '\n').replace('$$', '$').rstrip('\n')
motif = re.compile(r'<!--\r?\n  design\.html :.*?</script>', re.S)
pages = sorted(glob.glob(os.path.join(R, 'target', '**', '*.html'), recursive=True))
neuf = {}
for p in pages:
    s = lire(p); nl = '\r\n' if '\r\n' in s else '\n'
    neuf[p], n = motif.subn(lambda m: frag.replace('\n', nl), s)
    assert n == 1, (p, n)
for p, s in neuf.items(): open(p, 'w', encoding='utf-8', newline='').write(s)
print(len(neuf), 'pages')
