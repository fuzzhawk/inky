# Device file formats (little-endian)

## `.ink`: pre-rendered pages (PDF/comics, made by the phone app)
`"INKP"` · u16 version=1 · u16 width · u16 height · u16 bpp=1 · u32 pageCount, then `pageCount` raw pages of `ceil(w/8)*h` bytes. Bit set = black, MSB first. Pages are 480×800 by default.

## `.ivid`: 1-bit video
`"IVID"` · u16 version=1 · u16 w · u16 h · u16 fps · u32 frames, then per frame: u32 len · u8 type · payload.
- type 0: raw bitmap
- type 1: XOR delta against the previous frame: repeated `[varint skip][varint n][n bytes XORed in]`

Frames are scaled up by an integer factor (240×400 → 2×). Made by `tools/mkvideo.py` or the phone app (Bayer dither, which shimmers less than error diffusion).

## SD layout
`books/` (+ `.pos/` reading positions) · `video/` · `feed/sources.txt` (`Name|url` per line), `feed/items.tsv` · `inky/settings.txt` (`key=value`)

## HTTP API (Transfer app, port 80)
`GET /api/info` · `POST /api/pair` (body: code → `{token}`). The following need `X-Inky-Token`:
`GET /api/ls?path=` · `GET|PUT|DELETE /api/file?path=` (PUT streams to `.part`, then renames) · `POST /api/wifi` (`ssid\npass`) · `GET|PUT /api/feeds` · `GET|POST /api/settings?key=&value=` · `GET /api/log` · `POST /api/open?path=` · `GET /api/screen` (raw framebuffer)
