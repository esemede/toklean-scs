/**
 * Quita los metadatos de las imágenes (EXIF con GPS, XMP, IPTC, comentarios) sin recodificarlas y sin dependencias:
 * se conservan sólo los segmentos o chunks necesarios para mostrar la imagen. En JPEG se conserva la orientación en un
 * EXIF mínimo (si no, las fotos del teléfono quedarían giradas). `null` = archivo ilegible o truncado.
 */
import { concatBytes } from '../bytes.ts';

export type ImageType = 'image/png' | 'image/jpeg' | 'image/webp';

const ascii = (b: Uint8Array, at: number, n: number) => String.fromCharCode(...b.subarray(at, at + n));
const text = (s: string) => Uint8Array.from(s, (c) => c.charCodeAt(0));

export interface Stripped {
  bytes: Uint8Array;
  /** Había EXIF (o GPS en XMP) en el original, más allá de la orientación. */
  hadExif: boolean;
}

// ---------------------------------------------------------------- JPEG

/** Orientación (2-8) de un bloque TIFF; 0 si no hay o es la normal. */
function orientationOf(tiff: Uint8Array): number {
  if (tiff.length < 14) return 0;
  const le = tiff[0] === 0x49;
  const view = new DataView(tiff.buffer, tiff.byteOffset, tiff.byteLength);
  const ifd = view.getUint32(4, le);
  if (ifd + 2 > tiff.length) return 0;
  const n = view.getUint16(ifd, le);
  for (let i = 0; i < n; i++) {
    const e = ifd + 2 + i * 12;
    if (e + 12 > tiff.length) return 0;
    if (view.getUint16(e, le) === 0x0112) {
      const v = view.getUint16(e + 8, le);
      return v >= 2 && v <= 8 ? v : 0;
    }
  }
  return 0;
}

function orientationSegment(o: number): Uint8Array {
  // APP1 "Exif" con un IFD de una sola entrada (Orientation).
  return Uint8Array.from([0xff, 0xe1, 0x00, 0x22, ...text('Exif\0\0'), 0x4d, 0x4d, 0x00, 0x2a, 0, 0, 0, 8, 0, 1, 0x01, 0x12, 0x00, 0x03, 0, 0, 0, 1, 0x00, o, 0, 0, 0, 0, 0, 0]);
}

function stripJpeg(b: Uint8Array): Stripped | null {
  if (b[0] !== 0xff || b[1] !== 0xd8) return null;
  const parts: Uint8Array[] = [b.subarray(0, 2)];
  let i = 2;
  let hadExif = false;
  let orientation = 0;
  let sawScan = false;
  let insertAt = 1;
  while (i < b.length) {
    if (b[i] !== 0xff) return null;
    while (b[i + 1] === 0xff) i++;
    const marker = b[i + 1];
    if (marker === undefined) return null;
    if (marker === 0xd9) break; // EOI: lo que venga detrás (p. ej. imágenes MPF con su propio EXIF) se descarta.
    if (marker === 0x01 || (marker >= 0xd0 && marker <= 0xd7)) {
      parts.push(b.subarray(i, i + 2));
      i += 2;
      continue;
    }
    const length = ((b[i + 2] ?? 0) << 8) | (b[i + 3] ?? 0);
    const end = i + 2 + length;
    if (length < 2 || end > b.length) return null;
    const segment = b.subarray(i, end);
    const head = ascii(b, i + 4, 12);
    if (marker === 0xe1) {
      if (head.startsWith('Exif\0')) {
        const o = orientationOf(b.subarray(i + 10, end));
        orientation ||= o;
        // Un EXIF que sólo tiene la orientación (el que generamos nosotros) no cuenta.
        if (!(o && segment.length === 36)) hadExif = true;
      } else hadExif = true; // XMP u otro: puede traer ubicación.
    } else if ((marker >= 0xe0 && marker <= 0xef) || marker === 0xfe) {
      const keep = (marker === 0xe0 && head.startsWith('JFIF\0')) || (marker === 0xe2 && head.startsWith('ICC_PROFILE\0')) || (marker === 0xee && head.startsWith('Adobe'));
      if (keep) {
        // JFIF puede traer una miniatura (a veces de la foto sin recortar): se deja sólo la cabecera.
        parts.push(marker === 0xe0 && segment.length > 18 ? Uint8Array.from([0xff, 0xe0, 0, 16, ...segment.subarray(4, 16), 0, 0]) : segment);
        if (marker === 0xe0) insertAt = parts.length;
      }
    } else if (marker >= 0xc0 && marker <= 0xdf && marker !== 0xd8) {
      // Sólo lo necesario para decodificar: tablas, cabeceras de cuadro y barridos (C0-CF, DA-DF).
      parts.push(segment);
    }
    i = end;
    if (marker === 0xda) {
      sawScan = true;
      // Datos comprimidos: hasta el siguiente marcador que no sea relleno (FF00) ni reinicio (FFD0-D7).
      let j = i;
      for (;;) {
        j = b.indexOf(0xff, j);
        if (j < 0 || j + 1 >= b.length) {
          j = b.length;
          break;
        }
        const n = b[j + 1]!;
        if (n === 0x00 || (n >= 0xd0 && n <= 0xd7)) j += 2;
        else if (n === 0xff) j += 1;
        else break;
      }
      parts.push(b.subarray(i, j));
      i = j;
    }
  }
  if (!sawScan) return null;
  if (orientation) parts.splice(insertAt, 0, orientationSegment(orientation));
  parts.push(Uint8Array.from([0xff, 0xd9]));
  return { bytes: concatBytes(parts), hadExif };
}

// ---------------------------------------------------------------- PNG

const PNG_KEEP = new Set(['IHDR', 'PLTE', 'IDAT', 'IEND', 'tRNS', 'cHRM', 'gAMA', 'iCCP', 'sBIT', 'sRGB', 'cICP', 'bKGD', 'pHYs', 'acTL', 'fcTL', 'fdAT']);

function stripPng(b: Uint8Array): Stripped | null {
  const view = new DataView(b.buffer, b.byteOffset, b.byteLength);
  const parts: Uint8Array[] = [b.subarray(0, 8)];
  let i = 8;
  let hadExif = false;
  let hasData = false;
  let first = true;
  while (i + 12 <= b.length) {
    const end = i + 12 + view.getUint32(i);
    if (end > b.length) return null;
    const type = ascii(b, i + 4, 4);
    if (first && type !== 'IHDR') return null;
    first = false;
    if (PNG_KEEP.has(type)) parts.push(b.subarray(i, end));
    else if (type === 'eXIf' || (['tEXt', 'zTXt', 'iTXt'].includes(type) && /^(Raw profile|XML:com\.adobe)/.test(ascii(b, i + 8, 24)))) hadExif = true;
    if (type === 'IDAT') hasData = true;
    if (type === 'IEND') return hasData ? { bytes: concatBytes(parts), hadExif } : null;
    i = end;
  }
  return null;
}

// ---------------------------------------------------------------- WebP

const WEBP_KEEP = new Set(['VP8 ', 'VP8L', 'VP8X', 'ALPH', 'ANIM', 'ANMF', 'ICCP']);

const FRAME_KEEP = new Set(['ALPH', 'VP8 ', 'VP8L']);

/** Cuadro de animación: 16 bytes de cabecera y sus subchunks, filtrados igual. */
function stripFrame(data: Uint8Array): Uint8Array | null {
  if (data.length < 16) return null;
  const view = new DataView(data.buffer, data.byteOffset, data.byteLength);
  const parts = [data.subarray(0, 16)];
  for (let i = 16; i + 8 <= data.length; ) {
    const size = view.getUint32(i + 4, true);
    if (i + 8 + size > data.length) return null;
    const end = i + 8 + size + (size & 1);
    if (FRAME_KEEP.has(ascii(data, i, 4))) {
      const chunk = new Uint8Array(end - i);
      chunk.set(data.subarray(i, i + 8 + size));
      parts.push(chunk);
    }
    i = end;
  }
  const body = concatBytes(parts);
  const out = new Uint8Array(8 + body.length + (body.length & 1));
  out.set(text('ANMF'), 0);
  new DataView(out.buffer).setUint32(4, body.length, true);
  out.set(body, 8);
  return out;
}

function stripWebp(b: Uint8Array): Stripped | null {
  const view = new DataView(b.buffer, b.byteOffset, b.byteLength);
  if (b.length < 20) return null;
  const total = 8 + view.getUint32(4, true);
  if (total > b.length) return null;
  const parts: Uint8Array[] = [];
  let i = 12;
  let hadExif = false;
  let hasImage = false;
  while (i + 8 <= total) {
    const size = view.getUint32(i + 4, true);
    const end = i + 8 + size + (size & 1);
    if (i + 8 + size > total) return null;
    const type = ascii(b, i, 4);
    if (WEBP_KEEP.has(type)) {
      const chunk = new Uint8Array(8 + size + (size & 1));
      chunk.set(b.subarray(i, i + 8 + size));
      if (type === 'VP8X' && size >= 1) chunk[8] = chunk[8]! & ~0x0c; // banderas EXIF y XMP
      if (type === 'ANMF') {
        const frame = stripFrame(b.subarray(i + 8, i + 8 + size));
        if (!frame) return null;
        parts.push(frame);
      } else parts.push(chunk);
      if (type === 'VP8 ' || type === 'VP8L' || type === 'ANMF') hasImage = true;
    } else if (type === 'EXIF' || type === 'XMP ') hadExif = true;
    i = end;
  }
  if (!hasImage) return null;
  const body = concatBytes(parts);
  const head = new Uint8Array(12);
  head.set(text('RIFF'), 0);
  new DataView(head.buffer).setUint32(4, body.length + 4, true);
  head.set(text('WEBP'), 8);
  return { bytes: concatBytes([head, body]), hadExif };
}

export function stripImageMetadata(bytes: Uint8Array, type: ImageType): Stripped | null {
  return type === 'image/jpeg' ? stripJpeg(bytes) : type === 'image/png' ? stripPng(bytes) : stripWebp(bytes);
}
