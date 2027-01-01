/** AES-256-GCM del canal privado (WebCrypto), con clave propia `TRADE_DATA_KEY` y cada cifrado atado a su contexto. */
import { vaultKeyId as keyIdOf } from '../vault/crypto.ts';

export interface Sealed {
  iv: string;
  ct: string;
  keyId: string;
}

const CHUNK = 0x8000;
/** Codificador nativo si existe (workerd lo tiene y es mucho más rápido con imágenes); Node 22 no. */
const native = Uint8Array as unknown as { fromBase64?(s: string): Uint8Array<ArrayBuffer>; prototype: { toBase64?(this: Uint8Array): string } };
export const toBase64 = (b: Uint8Array) => {
  if (native.prototype.toBase64) return native.prototype.toBase64.call(b);
  let s = '';
  for (let i = 0; i < b.length; i += CHUNK) s += String.fromCharCode(...b.subarray(i, i + CHUNK));
  return btoa(s);
};
export const fromBase64 = (s: string): Uint8Array<ArrayBuffer> => {
  if (native.fromBase64) return native.fromBase64(s);
  const bin = atob(s);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
};

export class TradeCipher {
  private readonly keys = new Map<string, Promise<CryptoKey>>();
  private readonly keyId: string;

  constructor(current: Uint8Array<ArrayBuffer>, previous?: Uint8Array<ArrayBuffer> | null) {
    this.keyId = keyIdOf(current);
    for (const raw of [current, previous]) {
      if (raw) this.keys.set(keyIdOf(raw), crypto.subtle.importKey('raw', raw, 'AES-GCM', false, ['encrypt', 'decrypt']));
    }
  }

  async seal(plain: Uint8Array, context: string): Promise<Sealed> {
    const iv = crypto.getRandomValues(new Uint8Array(12));
    const ct = await crypto.subtle.encrypt({ name: 'AES-GCM', iv, additionalData: new TextEncoder().encode(context) }, await this.keys.get(this.keyId)!, plain as Uint8Array<ArrayBuffer>);
    return { iv: toBase64(iv), ct: toBase64(new Uint8Array(ct)), keyId: this.keyId };
  }

  async open(s: Sealed, context: string): Promise<Uint8Array> {
    const key = this.keys.get(s.keyId);
    if (!key) throw new Error('clave de cifrado desconocida');
    return new Uint8Array(await crypto.subtle.decrypt({ name: 'AES-GCM', iv: fromBase64(s.iv), additionalData: new TextEncoder().encode(context) }, await key, fromBase64(s.ct)));
  }
}
