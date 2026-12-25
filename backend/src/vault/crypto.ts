/** Cifrado de las llaves de los QR en reposo: AES-256-GCM (WebCrypto, igual en Node y en Workers). */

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

/** El AAD ata cada cifrado a su red, edición y unidad: copiar la fila a otra no descifra. */
const aad = (chainId: number, editionId: number, unit: number) => utf8(`toklean.vault|${chainId}|${editionId}|${unit}`);

export class VaultCipher {
  private readonly key: Promise<CryptoKey>;
  constructor(raw: Uint8Array<ArrayBuffer>) {
    this.key = crypto.subtle.importKey('raw', raw, 'AES-GCM', false, ['encrypt', 'decrypt']);
  }

  async seal(plain: string, chainId: number, editionId: number, unit: number): Promise<{ iv: string; ct: string }> {
    const iv = crypto.getRandomValues(new Uint8Array(12));
    const ct = await crypto.subtle.encrypt({ name: 'AES-GCM', iv, additionalData: aad(chainId, editionId, unit) }, await this.key, utf8(plain));
    return { iv: b64(iv), ct: b64(new Uint8Array(ct)) };
  }

  async open(sealed: { iv: string; ct: string }, chainId: number, editionId: number, unit: number): Promise<string> {
    const plain = await crypto.subtle.decrypt(
      { name: 'AES-GCM', iv: unb64(sealed.iv), additionalData: aad(chainId, editionId, unit) },
      await this.key,
      unb64(sealed.ct),
    );
    return new TextDecoder().decode(plain);
  }
}
