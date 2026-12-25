/** Cifrado de las llaves de los QR en reposo: AES-256-GCM (WebCrypto, igual en Node y en Workers). */
import { sha256Hex } from '../metadata/schema.ts';

const b64 = (b: Uint8Array) => btoa(String.fromCharCode(...b));
const unb64 = (s: string) => Uint8Array.from(atob(s), (c) => c.charCodeAt(0));
const utf8 = (s: string) => new TextEncoder().encode(s);

/** 32 bytes en base64, o `null` si el secreto no tiene esa forma. */
export function parseVaultKey(value: string | undefined): Uint8Array<ArrayBuffer> | null {
  if (!value) return null;
  try {
    const bytes = unb64(value.trim());
    return bytes.length === 32 ? bytes : null;
  } catch {
    return null;
  }
}

/** Lo que identifica una unidad cifrada. */
export interface SealContext {
  chainId: number;
  /** ProductNFT, en minúsculas. */
  contract: string;
}

/** El AAD ata cada cifrado a su red, contrato, edición y unidad: copiar la fila a otra no descifra. */
const aad = (c: SealContext, editionId: number, unit: number) => utf8(`toklean.vault|${c.chainId}|${c.contract}|${editionId}|${unit}`);

/** Huella pública de una VAULT_KEY (la clave son 32 bytes aleatorios: no se puede invertir). */
export const vaultKeyId = (raw: Uint8Array) => sha256Hex(raw).slice(0, 16);

/**
 * Cifra con la clave actual y descifra con la que indique `keyId`. Para rotar: la nueva en VAULT_KEY y la anterior en
 * VAULT_KEY_PREVIOUS hasta que las tiendas vuelvan a subir sus llaves.
 */
export class VaultCipher {
  private readonly keys = new Map<string, Promise<CryptoKey>>();
  readonly keyId: string;

  constructor(current: Uint8Array<ArrayBuffer>, previous?: Uint8Array<ArrayBuffer> | null) {
    this.keyId = vaultKeyId(current);
    for (const raw of [current, previous]) {
      if (raw) this.keys.set(vaultKeyId(raw), crypto.subtle.importKey('raw', raw, 'AES-GCM', false, ['encrypt', 'decrypt']));
    }
  }

  async seal(plain: string, ctx: SealContext, editionId: number, unit: number): Promise<{ iv: string; ct: string; keyId: string }> {
    const iv = crypto.getRandomValues(new Uint8Array(12));
    const key = await this.keys.get(this.keyId)!;
    const ct = await crypto.subtle.encrypt({ name: 'AES-GCM', iv, additionalData: aad(ctx, editionId, unit) }, key, utf8(plain));
    return { iv: b64(iv), ct: b64(new Uint8Array(ct)), keyId: this.keyId };
  }

  async open(sealed: { iv: string; ct: string; keyId: string }, ctx: SealContext, editionId: number, unit: number): Promise<string> {
    const key = this.keys.get(sealed.keyId);
    if (!key) throw new Error('clave de cifrado desconocida');
    const plain = await crypto.subtle.decrypt({ name: 'AES-GCM', iv: unb64(sealed.iv), additionalData: aad(ctx, editionId, unit) }, await key, unb64(sealed.ct));
    return new TextDecoder().decode(plain);
  }
}
