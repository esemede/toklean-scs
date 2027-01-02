import { recoverMessageAddress, type Address, type Hex } from 'viem';

export type UploadKind = 'metadata' | 'media';

export class AuthError extends Error {
  constructor(
    readonly code: 'missing' | 'format' | 'expired' | 'signature' | 'replay',
    message: string,
  ) {
    super(message);
    this.name = 'AuthError';
  }
}

/** Mensaje que la wallet firma (EIP-191 `personal_sign`) para autorizar una subida concreta. */
export function uploadMessage(kind: UploadKind, sha256: string, timestamp: number): string {
  return `ToKlean marketplace upload\nkind: ${kind}\nsha256: ${sha256}\ntimestamp: ${timestamp}`;
}

export const authHeader = (address: Address, timestamp: number, signature: Hex) => `ToKlean ${address}.${timestamp}.${signature}`;

const HEADER = /^ToKlean (0x[0-9a-fA-F]{40})\.(\d{1,12})\.(0x[0-9a-fA-F]{130})$/;

/**
 * Verifica que la cuenta firmó esta subida (mismo contenido y hora reciente). Sólo prueba control de la
 * dirección: quién puede subir qué lo decide el llamador.
 */
export async function verifyUploadAuth(
  header: string | null,
  kind: UploadKind,
  sha256: string,
  nowSeconds: number,
  windowSeconds = 300,
): Promise<Address> {
  if (!header) throw new AuthError('missing', 'Falta el encabezado Authorization');
  const m = HEADER.exec(header);
  if (!m) throw new AuthError('format', 'Authorization debe ser "ToKlean <dirección>.<timestamp>.<firma>"');
  const [, claimed, ts, signature] = m as unknown as [string, Address, string, Hex];
  const timestamp = Number(ts);
  if (Math.abs(nowSeconds - timestamp) > windowSeconds) throw new AuthError('expired', 'La firma venció o el reloj está desfasado');

  let recovered: Address;
  try {
    recovered = await recoverMessageAddress({ message: uploadMessage(kind, sha256, timestamp), signature });
  } catch {
    throw new AuthError('signature', 'Firma inválida');
  }
  if (recovered.toLowerCase() !== claimed.toLowerCase()) throw new AuthError('signature', 'La firma no corresponde a la dirección');
  return recovered;
}

// ---- peticiones firmadas de un solo uso (bóveda del QR y revisiones; ver docs/API-VAULT-REVIEWS.md)

export const AUTH_DOMAIN = 'toklean.cl';
/** Vida máxima de una firma. */
export const MAX_SIGNED_TTL = 300;

const ACTION_TITLES = {
  'vault.deliver': 'Guardar QR digitales de mi edición',
  'vault.reveal': 'Ver el QR digital de mi compra',
  'review.submit': 'Registrar revisión de una declaración',
  'report.submit': 'Denunciar una publicación',
  'moderation.queue': 'Ver la cola de moderación',
  'moderation.decide': 'Moderar una publicación',
  'moderation.appeal': 'Apelar una moderación',
  'moderation.resolve': 'Resolver una apelación',
  'order.write': 'Guardar datos de mi pedido',
  'order.read': 'Ver datos privados de un pedido',
  'order.erase': 'Borrar mis datos de un pedido',
  'trade.write': 'Guardar datos de mi operación',
  'trade.read': 'Ver datos privados de una operación',
  'trade.erase': 'Borrar mis datos de una operación',
  'payout.create': 'Generar mis datos de cobro simulados',
  'bank.read': 'Ver mi cartola simulada',
} as const;
export type SignedAction = keyof typeof ACTION_TITLES;

export interface SignedFields {
  action: SignedAction;
  chainId: number;
  id: number;
  /** SHA-256 del cuerpo, en las acciones que lo llevan. */
  sha256?: string;
  nonce: string;
  expires: number;
}

export function signedMessage(f: SignedFields): string {
  return [
    `ToKlean: ${ACTION_TITLES[f.action]}`,
    `domain: ${AUTH_DOMAIN}`,
    `chainId: ${f.chainId}`,
    `action: ${f.action}`,
    `id: ${f.id}`,
    ...(f.sha256 ? [`sha256: ${f.sha256}`] : []),
    `nonce: ${f.nonce}`,
    `expires: ${f.expires}`,
  ].join('\n');
}

export const signedHeader = (address: Address, expires: number, nonce: string, signature: Hex) =>
  `ToKlean-Signed ${address}.${expires}.${nonce}.${signature}`;

const SIGNED_HEADER = /^ToKlean-Signed (0x[0-9a-fA-F]{40})\.(\d{1,12})\.([0-9a-f]{32})\.(0x(?:[0-9a-fA-F]{2}){1,4096})$/;

/** Valida presencia, forma y vigencia de la cabecera (sin criptografía): se hace antes de gastar cupos. */
export function parseSignedHeader(header: string | null, nowSeconds: number): { address: Address; expires: number; nonce: string; signature: Hex } {
  if (!header) throw new AuthError('missing', 'Falta el encabezado Authorization');
  const m = SIGNED_HEADER.exec(header);
  if (!m) throw new AuthError('format', 'Authorization debe ser "ToKlean-Signed <dirección>.<expires>.<nonce>.<firma>"');
  const [, address, exp, nonce, signature] = m as unknown as [string, Address, string, string, Hex];
  const expires = Number(exp);
  if (expires < nowSeconds || expires > nowSeconds + MAX_SIGNED_TTL) throw new AuthError('expired', 'La firma venció o su vigencia supera 5 minutos');
  return { address, expires, nonce, signature };
}

/** Clave de límite por IP: una red IPv6 /64 cuenta como un solo cliente. */
export function ipKey(ip: string): string {
  if (!ip.includes(':')) return ip;
  if (ip.includes('.')) return ip.slice(ip.lastIndexOf(':') + 1); // IPv4 mapeada
  const [head = '', tail] = ip.split('::');
  const left = head ? head.split(':') : [];
  const right = tail ? tail.split(':') : [];
  const groups = tail === undefined ? left : [...left, ...Array<string>(Math.max(0, 8 - left.length - right.length)).fill('0'), ...right];
  return `${groups.slice(0, 4).map((g) => parseInt(g, 16).toString(16)).join(':')}::/64`;
}

/**
 * Comprueba la firma de una petición. Primero EOA (sin red; incluye cuentas EIP-7702) y, si no cuadra, la wallet de
 * contrato (`verifyContract`: ERC-1271/6492). El llamador debe consumir `nonce` para impedir la repetición.
 */
export async function verifySignedRequest(
  header: string | null,
  fields: Omit<SignedFields, 'nonce' | 'expires'>,
  nowSeconds: number,
  verifyContract: (address: Address, message: string, signature: Hex) => Promise<boolean>,
): Promise<{ address: Address; nonce: string; expires: number }> {
  const { address, expires, nonce, signature } = parseSignedHeader(header, nowSeconds);
  const message = signedMessage({ ...fields, nonce, expires });
  let valid = false;
  if (signature.length === 132) {
    try {
      valid = (await recoverMessageAddress({ message, signature })).toLowerCase() === address.toLowerCase();
    } catch {
      valid = false;
    }
  }
  valid ||= await verifyContract(address, message, signature).catch(() => false);
  if (!valid) throw new AuthError('signature', 'La firma no corresponde a la dirección');
  return { address, nonce, expires };
}

/**
 * Ventana deslizante en memoria: máximo `limit` eventos por clave en la última hora. Guarda como mucho `maxKeys`
 * claves; al llenarse descarta la que se insertó primero, con coste constante.
 */
export class RateLimiter {
  private readonly hits = new Map<string, number[]>();
  /** Claves en orden de inserción, como búfer circular: `next` apunta a la más antigua cuando está lleno. */
  private readonly order: string[] = [];
  private next = 0;
  constructor(
    private readonly limit: number,
    private readonly windowSeconds = 3600,
    private readonly maxKeys = 10_000,
  ) {}

  /** Registra un intento. Devuelve false si la clave ya agotó su cuota. */
  take(key: string, nowSeconds: number): boolean {
    const known = this.hits.get(key);
    const recent = (known ?? []).filter((t) => nowSeconds - t < this.windowSeconds);
    const allowed = recent.length < this.limit;
    if (allowed) recent.push(nowSeconds);
    if (known === undefined) this.track(key);
    this.hits.set(key, recent);
    return allowed;
  }

  private track(key: string) {
    const oldest = this.order[this.next];
    if (oldest !== undefined) this.hits.delete(oldest);
    this.order[this.next] = key;
    this.next = (this.next + 1) % this.maxKeys;
  }
}
