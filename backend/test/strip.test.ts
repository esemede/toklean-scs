import { describe, expect, it } from 'vitest';
import { stripImageMetadata } from '../src/media/strip.ts';
import { tinyPng } from './helpers.ts';

const bytes = (s: string) => [...s].map((c) => c.charCodeAt(0));
const has = (b: Uint8Array, s: string) => Buffer.from(b).includes(s);

const segment = (marker: number, data: number[]) => [0xff, marker, (data.length + 2) >> 8, (data.length + 2) & 0xff, ...data];
/** TIFF con orientación 6 y un texto que representa el GPS. */
const exif = [...bytes('Exif\0\0'), 0x4d, 0x4d, 0, 0x2a, 0, 0, 0, 8, 0, 1, 0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, 6, 0, 0, 0, 0, 0, 0, ...bytes('GPS-33.45')];
const jpeg = Uint8Array.from([
  0xff, 0xd8,
  ...segment(0xe0, [...bytes('JFIF\0'), 1, 1, 0, 0, 1, 0, 1, 0, 0]),
  ...segment(0xe1, exif),
  ...segment(0xe1, bytes('http://ns.adobe.com/xap/1.0/\0<gps/>')),
  ...segment(0xfe, bytes('comentario privado')),
  ...segment(0xf7, bytes('segmento-raro')),
  ...segment(0xdb, [0, 1, 2]),
  ...segment(0xda, [1, 2, 3]),
  9, 0xff, 0x00, 7, 0xff, 0xd0, 5,
  0xff, 0xd9,
  ...bytes('basura-con-GPS-detras'),
]);

const webpChunk = (type: string, data: number[]) => [...bytes(type), data.length, 0, 0, 0, ...data, ...(data.length % 2 ? [0] : [])];
const webp = (chunks: number[]) => Uint8Array.from([...bytes('RIFF'), chunks.length + 4, 0, 0, 0, ...bytes('WEBP'), ...chunks]);

describe('stripImageMetadata', () => {
  it('JPEG: quita EXIF, XMP, comentarios y lo que sigue al final; conserva la orientación', () => {
    const r = stripImageMetadata(jpeg, 'image/jpeg')!;
    expect(r.hadExif).toBe(true);
    for (const s of ['GPS', '<gps/>', 'comentario', 'basura', 'raro']) expect(has(r.bytes, s)).toBe(false);
    expect(has(r.bytes, 'JFIF')).toBe(true);
    expect(has(r.bytes, 'Exif')).toBe(true);
    expect([...r.bytes.slice(-9)]).toEqual([9, 0xff, 0x00, 7, 0xff, 0xd0, 5, 0xff, 0xd9]);
    // Idempotente: lo ya limpio no cuenta como EXIF.
    const again = stripImageMetadata(r.bytes, 'image/jpeg')!;
    expect(again.hadExif).toBe(false);
    expect(again.bytes).toEqual(r.bytes);
  });

  it('PNG: quita eXIf y texto', () => {
    const r = stripImageMetadata(tinyPng([1], [['eXIf', bytes('GPS')], ['tEXt', bytes('Author\0yo')]]), 'image/png')!;
    expect(r.hadExif).toBe(true);
    expect(r.bytes).toEqual(tinyPng([1]));
  });

  it('WebP: quita EXIF y XMP, apaga sus banderas y corrige el tamaño', () => {
    const r = stripImageMetadata(webp([...webpChunk('VP8X', [0x0c, 0, 0, 0, 0, 0, 0, 0, 0, 0]), ...webpChunk('VP8 ', [1, 2, 3]), ...webpChunk('EXIF', bytes('GPS')), ...webpChunk('XMP ', bytes('<x/>'))]), 'image/webp')!;
    expect(r.hadExif).toBe(true);
    expect(r.bytes).toEqual(webp([...webpChunk('VP8X', [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]), ...webpChunk('VP8 ', [1, 2, 3])]));
  });

  it('WebP animado: filtra también dentro de cada cuadro', () => {
    const header = Array<number>(16).fill(0);
    const frame = (inner: number[]) => webpChunk('ANMF', [...header, ...inner]);
    const r = stripImageMetadata(webp(frame([...webpChunk('VP8 ', [1, 2]), ...webpChunk('XXXX', bytes('GPS'))])), 'image/webp')!;
    expect(r.bytes).toEqual(webp(frame(webpChunk('VP8 ', [1, 2]))));
  });

  it('rechaza archivos truncados o ilegibles', () => {
    expect(stripImageMetadata(jpeg.slice(0, 30), 'image/jpeg')).toBeNull();
    expect(stripImageMetadata(tinyPng().slice(0, 30), 'image/png')).toBeNull();
    expect(stripImageMetadata(webp(webpChunk('EXIF', [1])), 'image/webp')).toBeNull();
  });
});
