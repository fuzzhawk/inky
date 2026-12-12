#!/usr/bin/env python3
"""Build a simulator SD card: text PDF, FB2, TXT, RSS fixtures (file:// feeds), a test video.
usage: make_fixtures.py SD_DIR [book.epub ...]"""
import sys, os, zlib, random, shutil, subprocess, textwrap
sd = os.path.abspath(sys.argv[1]); fix = os.path.join(sd, "_fixtures")
for d in ("books", "video", "feed", "_fixtures"): os.makedirs(os.path.join(sd, d), exist_ok=True)
for e in sys.argv[2:]: shutil.copy(e, os.path.join(sd, "books"))
words = "the of a minister talks summit ceasefire election storm climate markets rally protest border trade deal vote court ruling aid crisis report capital leaders agree new plan".split()
random.seed(1)
para = lambda n: " ".join(random.choice(words) for _ in range(n)).capitalize() + "."
txt = "\n\n".join(para(random.randint(30, 90)) for _ in range(120))
open(os.path.join(sd, "books", "sample.txt"), "w").write("Chapter 1\n\n" + txt)
open(os.path.join(sd, "books", "tiny.fb2"), "w").write('<?xml version="1.0" encoding="utf-8"?><FictionBook><description><title-info><book-title>A Tiny FB2</book-title></title-info></description><body><section><title><p>Chapter One</p></title><p>It was a quiet night, and the e-ink screen glowed with nothing at all.</p><p>Entities &amp; dashes &#8212; and “quotes”.</p></section></body></FictionBook>')
# text PDF: Helvetica, Flate content streams
lines = []
for p in txt.split("\n\n")[:30]: lines += textwrap.wrap(p, 80) + [""]
pages = [lines[i:i + 50] for i in range(0, min(len(lines), 150), 50)]
objs = []
def add(b): objs.append(b); return len(objs)
font = add(b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>")
pagesid = len(objs) + 1 + 2 * len(pages); kids = []
for pg in pages:
    c = "BT /F1 10 Tf 50 780 Td 14 TL\n" + "".join("(%s) Tj T*\n" % l for l in pg) + "ET"
    data = zlib.compress(c.encode("cp1252"))
    cs = add(b"<< /Length %d /Filter /FlateDecode >>\nstream\n" % len(data) + data + b"\nendstream")
    kids.append(add(b"<< /Type /Page /Parent %d 0 R /MediaBox [0 0 612 792] /Contents %d 0 R /Resources << /Font << /F1 %d 0 R >> >> >>" % (pagesid, cs, font)))
add(b"<< /Type /Pages /Kids [%s] /Count %d >>" % (b" ".join(b"%d 0 R" % k for k in kids), len(kids)))
cat = add(b"<< /Type /Catalog /Pages %d 0 R >>" % pagesid)
out = b"%PDF-1.4\n"; offs = []
for i, o in enumerate(objs): offs.append(len(out)); out += b"%d 0 obj\n" % (i + 1) + o + b"\nendobj\n"
x = len(out); out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1) + b"".join(b"%010d 00000 n \n" % o for o in offs)
out += b"trailer << /Size %d /Root %d 0 R >>\nstartxref\n%d\n%%%%EOF" % (len(objs) + 1, cat, x)
open(os.path.join(sd, "books", "sample-text.pdf"), "wb").write(out)
src = []
for s in ("alpha", "beta", "gamma"):
    items = "".join('<item><title><![CDATA[%s (%s #%d)]]></title><link>https://example.org/%s/%d</link><description>&lt;p&gt;%s&lt;/p&gt;</description><pubDate>Sat, 12 Dec 2026 %02d:%02d:00 +0000</pubDate></item>' % (para(random.randint(6, 12))[:-1], s, i, s, i, para(random.randint(15, 45)), 20 - i % 20, i) for i in range(25))
    f = os.path.join(fix, s + ".xml"); open(f, "w").write('<?xml version="1.0"?><rss><channel><title>%s</title>%s</channel></rss>' % (s, items))
    src.append("%s Wire|file://%s" % (s.title(), f))
open(os.path.join(sd, "feed", "sources.txt"), "w").write("\n".join(src) + "\n")
here = os.path.dirname(os.path.abspath(__file__))
subprocess.run([sys.executable, os.path.join(here, "mkvideo.py"), "testsrc", os.path.join(sd, "video", "mandelbrot.ivid"), "--fps", "10", "--max-seconds", "6"], check=True)
print("fixtures in", sd)
