import type { Address } from 'viem';
import type { LogsSource } from '../logs/types.ts';
import type { CommunityChain } from './chain.ts';
import { decodeAll, isAlert, newestFirst, ranking, summarizePassports, type CommunityAddresses, type CommunityEvent } from './events.ts';

export interface CommunityDeps {
  addresses: CommunityAddresses;
  /** Bloque de despliegue (informativo: se devuelve en `/v1/config`). */
  startBlock?: number;
  logs: LogsSource;
  chain: CommunityChain;
  /** Cuánto se reutilizan los eventos decodificados (protege las lecturas de D1 del plan gratuito). 0 = nunca. */
  cacheMs?: number;
  nowMs?: () => number;
}

/** Tope de logs leídos por contrato en cada refresco (una sola consulta indexada por dirección). */
export const COMMUNITY_LOG_LIMIT = 5000;

export interface CommunityData {
  events: CommunityEvent[];
  lastBlock: number;
  truncated: boolean;
}

export class CommunityService {
  private cached?: { at: number; data: CommunityData };

  constructor(readonly deps: CommunityDeps) {}

  /** Eventos de ambos contratos, más recientes primero. */
  async data(): Promise<CommunityData> {
    const now = (this.deps.nowMs ?? Date.now)();
    if (this.cached && now - this.cached.at < (this.deps.cacheMs ?? 15_000)) return this.cached.data;
    const { ruleBook, impactLedger } = this.deps.addresses;
    const [a, b] = await Promise.all([ruleBook, impactLedger].map((address) => this.deps.logs.page({ address, limit: COMMUNITY_LOG_LIMIT })));
    const events = decodeAll([...a!.logs, ...b!.logs], this.deps.addresses).sort(newestFirst);
    const data = { events, lastBlock: Math.min(a!.lastBlock, b!.lastBlock), truncated: a!.truncated || b!.truncated };
    this.cached = { at: now, data };
    return data;
  }

  readRules = (n: number) => this.deps.chain.readRules(n);
  readPoints = (a: Address) => this.deps.chain.readPoints(a);
  static ranking = ranking;
  static summarize = summarizePassports;
  static isAlert = isAlert;
}
