/** Resolución segura de URIs de metadata e imágenes: sólo ipfs://, este backend y hosts permitidos. */
export interface UriPolicy {
  /** Gateway HTTP de IPFS (con barra final). */
  gateway: string;
  /**
   * Gateways de respaldo SOLO para descargar metadata (se prueban en orden). Si falta, se usa `gateway`.
   * `gateway` sigue siendo el que se expone en las URLs de imágenes de la API.
   */
  fetchGateways?: string[];
  /** URL pública de este backend. */
  baseUrl: string;
  /** Hosts https adicionales permitidos. */
  allowedHosts: string[];
}

export type ResolvedUri = { kind: 'ipfs' | 'http'; url: string };

const IPFS = /^ipfs:\/\/([A-Za-z0-9]{46,100})(\/[^\s]*)?$/;

/** URL https/http descargable, o `null` si la URI no está permitida. */
/** URLs candidatas para descargar un `ipfs://` (varios gateways) o la única URL permitida; `[]` si la URI no es válida. */
export function resolveFetchUrls(uri: string, policy: UriPolicy): string[] {
  const resolved = resolveUri(uri, policy);
  if (!resolved) return [];
  const ipfs = IPFS.exec(uri);
  if (!ipfs || !policy.fetchGateways?.length) return [resolved.url];
  const path = ipfs[2] ?? '';
  const list = policy.fetchGateways.map((g) => `${g.replace(/\/?$/, '/')}${ipfs[1]}${path}`);
  return [...new Set(list)];
}

export function resolveUri(uri: string, policy: UriPolicy): ResolvedUri | null {
  const ipfs = IPFS.exec(uri);
  if (ipfs) {
    const path = ipfs[2] ?? '';
    return { kind: 'ipfs', url: `${policy.gateway.replace(/\/?$/, '/')}${ipfs[1]}${path}` };
  }
  let u: URL;
  try {
    u = new URL(uri);
  } catch {
    return null;
  }
  if (u.username || u.password) return null;
  const own = new URL(policy.baseUrl);
  const isOwn = u.origin === own.origin;
  if (isOwn) return { kind: 'http', url: u.toString() };
  if (u.protocol !== 'https:') return null;
  if (!policy.allowedHosts.includes(u.host)) return null;
  return { kind: 'http', url: u.toString() };
}
