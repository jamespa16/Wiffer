#!/usr/bin/env python3
"""Generates the WebP test fixtures under lib/image/fixtures (run from the repo root).

Needs Pillow with WebP support, and libwebp (libwebp.so.7) itself, driven
through ctypes, for the encoder options Pillow does not expose (filter type,
segments, token partitions, alpha compression/filtering). The reference decode is Pillow's,
i.e. libwebp's decoder with its default fancy upsampling. Lossless fixtures
must match exactly: webps.txt lists `name width height fnv1a64(RGBA)`. Lossy
ones get a w_<name>.pam (P7 RGB_ALPHA) and are compared within a small
tolerance (RGB conversion and upsampling rounding).
"""
import ctypes as C, os, random, sys
from PIL import Image, ImageDraw

OUT = 'lib/image/fixtures'

def picture(w, h, seed=1, alpha=False):
    r = random.Random(seed)
    im = Image.new('RGBA', (w, h))
    px = im.load()
    for y in range(h):
        for x in range(w):
            a = 255
            if alpha:
                a = (x * 255 // max(1, w - 1) + y * 97) % 256
            px[x, y] = (x * 255 // max(1, w - 1), y * 255 // max(1, h - 1), (x + y) * 255 // max(1, w + h - 2), a)
    d = ImageDraw.Draw(im)
    for _ in range(10):
        c = tuple(r.randrange(256) for _ in range(3)) + ((r.randrange(256) if alpha else 255),)
        x, y, s = r.randrange(w), r.randrange(h), r.randrange(2, max(3, min(w, h) // 2))
        d.ellipse((x - s, y - s, x + s, y + s), fill=c)
    for _ in range(w * h // 8):
        x, y = r.randrange(w), r.randrange(h)
        p = px[x, y]
        px[x, y] = tuple(max(0, min(255, v + r.randrange(-14, 15))) for v in p[:3]) + (p[3],)
    d.text((2, 2), 'Wiffer', fill=(255, 255, 255, 255))
    return im if alpha else im.convert('RGB')

def palette_image(w, h, n, seed=3):
    r = random.Random(seed)
    cols = [tuple(r.randrange(256) for _ in range(3)) for _ in range(n)]
    im = Image.new('RGB', (w, h))
    px = im.load()
    for y in range(h):
        for x in range(w):
            px[x, y] = cols[r.randrange(n)]
    return im

def pam(path, im):
    im = im.convert('RGBA')
    with open(path, 'wb') as f:
        f.write(b'P7\nWIDTH %d\nHEIGHT %d\nDEPTH 4\nMAXVAL 255\nTUPLTYPE RGB_ALPHA\nENDHDR\n' % im.size)
        f.write(im.tobytes())

def fnv(data):
    h = 0xcbf29ce484222325
    for b in data: h = ((h ^ b) * 0x100000001b3) & 0xffffffffffffffff
    return h

MANIFEST = []

def ref(name, im=None):
    im = (im or Image.open(f'{OUT}/w_{name}.webp')).convert('RGBA')
    if name.startswith('ll_') or name == 'anim':
        MANIFEST.append(f'w_{name}.webp {im.size[0]} {im.size[1]} {fnv(im.tobytes()):016x}')
    else:
        pam(f'{OUT}/w_{name}.pam', im)

def pil(name, im, **kw):
    im.save(f'{OUT}/w_{name}.webp', 'WEBP', **kw)
    ref(name)

# libwebp's advanced encoding API (encode.h), for WebPConfig fields Pillow
# does not pass through. Struct layouts are libwebp 1.x's.
lib = C.CDLL('libwebp.so.7')
class Config(C.Structure):
    _fields_ = [(n, C.c_float if n in ('quality', 'target_PSNR') else C.c_int) for n in (
        'lossless quality method image_hint target_size target_PSNR segments sns_strength filter_strength '
        'filter_sharpness filter_type autofilter alpha_compression alpha_filtering alpha_quality pass '
        'show_compressed preprocessing partitions partition_limit emulate_jpeg_size thread_level low_memory '
        'near_lossless exact use_delta_palette use_sharp_yuv qmin qmax').split()]
class Writer(C.Structure):
    _fields_ = [('mem', C.c_void_p), ('size', C.c_size_t), ('max_size', C.c_size_t), ('pad', C.c_uint32 * 1)]
class Picture(C.Structure):
    _fields_ = [('use_argb', C.c_int), ('colorspace', C.c_int), ('width', C.c_int), ('height', C.c_int),
                ('y', C.c_void_p), ('u', C.c_void_p), ('v', C.c_void_p), ('y_stride', C.c_int), ('uv_stride', C.c_int),
                ('a', C.c_void_p), ('a_stride', C.c_int), ('pad1', C.c_uint32 * 2), ('argb', C.c_void_p),
                ('argb_stride', C.c_int), ('pad2', C.c_uint32 * 3), ('writer', C.c_void_p), ('custom_ptr', C.c_void_p),
                ('extra_info_type', C.c_int), ('extra_info', C.c_void_p), ('stats', C.c_void_p), ('error_code', C.c_int),
                ('progress_hook', C.c_void_p), ('user_data', C.c_void_p), ('pad3', C.c_uint32 * 3),
                ('pad4', C.c_void_p), ('pad5', C.c_void_p), ('pad6', C.c_uint32 * 8), ('memory_', C.c_void_p),
                ('memory_argb_', C.c_void_p), ('pad7', C.c_void_p * 2), ('guard', C.c_uint8 * 256)]
ABI = 0x020f      # WEBP_ENCODER_ABI_VERSION of libwebp 1.x
def encode(im, quality=75, **kw):
    cfg = Config()
    assert lib.WebPConfigInitInternal(C.byref(cfg), 0, C.c_float(quality), ABI)
    for k, v in kw.items(): setattr(cfg, k, v)
    assert lib.WebPValidateConfig(C.byref(cfg))
    pic = Picture()
    assert lib.WebPPictureInitInternal(C.byref(pic), ABI)
    pic.width, pic.height = im.size
    pic.use_argb = 1 if cfg.lossless else 0
    w = Writer(); lib.WebPMemoryWriterInit(C.byref(w))
    pic.writer = C.cast(lib.WebPMemoryWrite, C.c_void_p).value
    pic.custom_ptr = C.cast(C.pointer(w), C.c_void_p).value
    rgba = im.mode == 'RGBA'
    data = im.tobytes()
    imp = lib.WebPPictureImportRGBA if rgba else lib.WebPPictureImportRGB
    assert imp(C.byref(pic), data, im.size[0] * (4 if rgba else 3))
    ok = lib.WebPEncode(C.byref(cfg), C.byref(pic))
    assert ok, pic.error_code
    out = C.string_at(w.mem, w.size)
    lib.WebPPictureFree(C.byref(pic)); lib.WebPMemoryWriterClear(C.byref(w))
    return out

def vp8(name, im, quality=75, **cfg):
    cfg.setdefault('method', 2)     # libwebp honors `partitions` only below method 3
    open(f'{OUT}/w_{name}.webp', 'wb').write(encode(im, quality, **cfg))
    ref(name)

def main():
    os.makedirs(OUT, exist_ok=True)
    photo = picture(61, 47)
    # Lossless (VP8L): transforms, color cache, backward references, meta codes.
    pil('ll_photo', photo, lossless=True, method=6, quality=100)
    pil('ll_fast', photo, lossless=True, method=0, quality=0)
    pil('ll_alpha', picture(53, 41, seed=2, alpha=True), lossless=True, method=4, exact=True)
    pil('ll_big', picture(200, 150, seed=5), lossless=True, method=6, quality=100)
    pil('ll_one', Image.new('RGB', (1, 1), (12, 200, 77)), lossless=True)
    for n in (2, 4, 11, 100):
        pil(f'll_pal{n}', palette_image(64 if n == 4 else 37, 40 if n == 4 else 13, n), lossless=True, method=6, quality=100)
    ex = Image.Exif(); ex[0x010e] = 'Wiffer fixture'
    pil('ll_exif', palette_image(19, 9, 5), lossless=True, exif=ex.tobytes())
    # Lossy (VP8): sizes, both loop filters, segmentation, token partitions.
    pil('ly_64x48', picture(64, 48, seed=6), quality=75, method=4)
    vp8('ly_odd', photo, 80, method=4)
    vp8('ly_simple', photo, 60, filter_type=0, filter_strength=80)
    vp8('ly_strong', photo, 30, filter_type=1, filter_strength=100)
    vp8('ly_sharp', photo, 50, filter_type=1, filter_sharpness=7, filter_strength=60)
    vp8('ly_nofilter', photo, 70, filter_strength=0)
    vp8('ly_seg1', photo, 70, segments=1, sns_strength=0)
    vp8('ly_seg4', picture(97, 71, seed=7), 60, segments=4, sns_strength=100)
    vp8('ly_parts', picture(128, 96, seed=8), 75, partitions=3, segments=4)
    vp8('ly_parts2', picture(83, 50, seed=16), 40, partitions=1, filter_type=0, filter_strength=50)
    flat = Image.new('RGB', (80, 64), (200, 30, 90))
    ImageDraw.Draw(flat).rectangle((20, 10, 50, 40), fill=(10, 220, 40))
    vp8('ly_flat', flat, 75, segments=2)          # mostly skipped macroblocks
    vp8('ly_q5', photo, 5)
    vp8('ly_q99', photo, 99)
    vp8('ly_tiny', picture(3, 2, seed=9), 90)
    vp8('ly_17', picture(17, 17, seed=10), 85)
    # Lossy with alpha (VP8X + ALPH): raw and lossless alpha, alpha filters.
    a = picture(45, 33, seed=11, alpha=True)
    vp8('ly_alpha_raw', a, 80, alpha_compression=0)
    vp8('ly_alpha_ll', a, 80, alpha_compression=1, alpha_filtering=0)
    vp8('ly_alpha_filt', a, 80, alpha_compression=1, alpha_filtering=2, alpha_quality=100)
    vp8('ly_alpha_fast', a, 80, alpha_compression=1, alpha_filtering=1)
    # Gradient-filtered alpha (encoders rarely pick it): re-filter the raw
    # alpha of ly_alpha_raw by hand, uncompressed (C=0, F=3).
    raw = open(f'{OUT}/w_ly_alpha_raw.webp', 'rb').read()
    ap = raw.index(b'ALPH')
    n = int.from_bytes(raw[ap + 4:ap + 8], 'little')
    w, h = a.size
    al = raw[ap + 9:ap + 9 + w * h]
    def at(x, y): return al[y * w + x]
    filt = bytearray(w * h)
    for y in range(h):
        for x in range(w):
            if x == 0 and y == 0: pred = 0
            elif y == 0: pred = at(x - 1, 0)
            elif x == 0: pred = at(0, y - 1)
            else: pred = max(0, min(255, at(x - 1, y) + at(x, y - 1) - at(x - 1, y - 1)))
            filt[y * w + x] = (at(x, y) - pred) & 255
    body = bytes([3 << 2]) + bytes(filt)
    chunk = b'ALPH' + len(body).to_bytes(4, 'little') + body + (b'\0' if len(body) & 1 else b'')
    out = raw[:ap] + chunk + raw[ap + 8 + n + (n & 1):]
    out = out[:4] + (len(out) - 8).to_bytes(4, 'little') + out[8:]
    open(f'{OUT}/w_ly_alpha_grad.webp', 'wb').write(out)
    ref('ly_alpha_grad', Image.open(f'{OUT}/w_ly_alpha_raw.webp'))
    # Animated: the first frame only.
    f1, f2 = picture(40, 30, seed=12, alpha=True), picture(40, 30, seed=13, alpha=True)
    f1.save(f'{OUT}/w_anim.webp', 'WEBP', save_all=True, append_images=[f2], duration=100, loop=0, lossless=True)
    ref('anim')
    f3, f4 = picture(40, 30, seed=14), picture(40, 30, seed=15)
    f3.save(f'{OUT}/w_anim_lossy.webp', 'WEBP', save_all=True, append_images=[f4], duration=100, quality=70)
    ref('anim_lossy')
    open(f'{OUT}/webps.txt', 'w').write('\n'.join(MANIFEST) + '\n')

if __name__ == '__main__':
    main()
