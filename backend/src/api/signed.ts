/** Peticiones firmadas de un solo uso para la moderación y el canal privado (mismo esquema que la bóveda). */
import type { Address, Hex } from 'viem';
import { z } from 'zod';
import { AuthError, ipKey, parseSignedHeader, RateLimiter, verifySignedRequest, type SignedAction } from '../auth.ts';
import { sha256Hex } from '../metadata/schema.ts';
import { ApiError, readBody } from './http.ts';

export interface SignedDeps {
  chainId: number;
  now: () => number;
  useNonce(id: string, expires: number, now: number): Promise<boolean>;
  verifySignature(address: Address, message: string, signature: Hex): Promise<boolean>;
}

export interface Signed {
  /** En minúsculas. */
  address: Address;
  body: Uint8Array;
  /** Cupo global y nonce de un solo uso: llamar tras comprobar el permiso y antes de actuar. */
  commit(): Promise<void>;
}

export function signedRequests(deps: SignedDeps) {
  const perIp = new RateLimiter(240);
  const perAddress = new RateLimiter(120);
  const global = new RateLimiter(3000);
  /** Verificar una wallet de contrato cuesta una llamada al RPC: cupo propio. */
  const contractPerIp = new RateLimiter(30);
  const contractGlobal = new RateLimiter(500);
  const limited = () => new ApiError(429, 'rate_limited', 'Demasiadas solicitudes, intenta más tarde');

  return async function authorize(req: Request, action: SignedAction, id: number, maxBytes = 0): Promise<Signed> {
    const t = deps.now();
    const header = req.headers.get('authorization');
    const asApiError = (e: unknown) => (e instanceof AuthError ? new ApiError(401, `auth_${e.code}`, e.message) : e);
    try {
      parseSignedHeader(header, t);
    } catch (e) {
      throw asApiError(e);
    }
    const raw = req.headers.get('cf-connecting-ip');
    const ip = raw ? ipKey(raw) : null;
    if (ip && !perIp.take(ip, t)) throw limited();
    const body = maxBytes ? await readBody(req, maxBytes) : new Uint8Array();
    let throttled = false;
    let signed;
    try {
      signed = await verifySignedRequest(header, { action, chainId: deps.chainId, id, ...(maxBytes ? { sha256: sha256Hex(body) } : {}) }, t, async (a, message, signature) => {
        if ((ip && !contractPerIp.take(ip, t)) || !contractGlobal.take('*', t)) {
          throttled = true;
          return false;
        }
        return deps.verifySignature(a, message, signature);
      });
    } catch (e) {
      throw throttled ? limited() : asApiError(e);
    }
    const address = signed.address.toLowerCase() as Address;
    if (!perAddress.take(address, t)) throw limited();
    const commit = async () => {
      if (!global.take('*', t)) throw limited();
      if (!(await deps.useNonce(`${address}:${signed.nonce}`, signed.expires, t))) throw new ApiError(401, 'auth_replay', 'Esta firma ya se usó');
    };
    return { address, body, commit };
  };
}

export type Authorize = ReturnType<typeof signedRequests>;

export function parseJson<T>(schema: z.ZodType<T>, body: Uint8Array): T {
  let data: unknown;
  try {
    data = JSON.parse(new TextDecoder().decode(body));
  } catch {
    throw new ApiError(400, 'invalid_json', 'El cuerpo no es JSON válido');
  }
  const parsed = schema.safeParse(data);
  if (!parsed.success) {
    throw new ApiError(422, 'invalid_body', 'El cuerpo no cumple el formato', parsed.error.issues.map((i) => ({ path: i.path.join('.'), message: i.message })));
  }
  return parsed.data;
}
