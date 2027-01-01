/**
 * Eventos de la fase comunidad (RuleBook e ImpactLedger), decodificados desde el índice de logs crudos (`/v1/logs`).
 * Los logs son la historia; los valores vigentes (reglas activas, puntos por cuenta) se leen del contrato (ver chain.ts).
 */
import { decodeEventLog, type Abi } from 'viem';
import { impactLedgerAbi, ruleBookAbi } from '../indexer/abis.ts';
import type { RawLog } from '../logs/types.ts';

/** Eventos que el backend avisa como "sensibles" (cambian reglas, roles o reabren apelaciones). */
export const ALERT_EVENTS = ['ChallengesReset', 'Pardoned', 'RulesPublished', 'RoleGranted', 'RoleRevoked'] as const;
export type AlertEvent = (typeof ALERT_EVENTS)[number];

export interface CommunityEvent {
  contract: 'ruleBook' | 'impactLedger';
  name: string;
  /** Argumentos con los bigint como string decimal (JSON seguro). */
  args: Record<string, string>;
  block: number;
  index: number;
  tx: string;
}

export interface CommunityAddresses {
  ruleBook: string;
  impactLedger: string;
}

const ABIS: Record<CommunityEvent['contract'], Abi> = { ruleBook: ruleBookAbi as Abi, impactLedger: impactLedgerAbi as Abi };

/** Decodifica un log; `null` si no es de estos contratos o no es un evento conocido (se ignora, no falla). */
export function decodeCommunityLog(log: RawLog, addrs: CommunityAddresses): CommunityEvent | null {
  const a = log.address.toLowerCase();
  const contract = a === addrs.ruleBook.toLowerCase() ? 'ruleBook' : a === addrs.impactLedger.toLowerCase() ? 'impactLedger' : null;
  if (!contract) return null;
  try {
    const d = decodeEventLog({ abi: ABIS[contract], topics: log.topics as [`0x${string}`, ...`0x${string}`[]], data: log.data as `0x${string}` });
    const args: Record<string, string> = {};
    for (const [k, v] of Object.entries((d.args ?? {}) as unknown as Record<string, unknown>)) args[k] = typeof v === 'bigint' ? v.toString() : String(v);
    return { contract, name: String(d.eventName), args, block: log.block, index: log.index, tx: log.tx };
  } catch {
    return null;
  }
}

export const decodeAll = (logs: RawLog[], addrs: CommunityAddresses): CommunityEvent[] =>
  logs.flatMap((l) => {
    const e = decodeCommunityLog(l, addrs);
    return e ? [e] : [];
  });

export const isAlert = (e: CommunityEvent): boolean => (ALERT_EVENTS as readonly string[]).includes(e.name);

/** Línea de log para las alertas del cron (sin secretos: sólo datos públicos de la cadena). */
export const alertLine = (e: CommunityEvent): string =>
  `ALERT ${e.contract}.${e.name} bloque=${e.block} tx=${e.tx} ${Object.entries(e.args)
    .filter(([k]) => k !== 'uri')
    .map(([k, v]) => `${k}=${v}`)
    .join(' ')}`;

const newestFirst = (a: CommunityEvent, b: CommunityEvent) => b.block - a.block || b.index - a.index;
const oldestFirst = (a: CommunityEvent, b: CommunityEvent) => a.block - b.block || a.index - b.index;

export type PassportStatus = 'pending' | 'revoked' | 'voided' | 'final';

export interface PassportSummary {
  passportId: string;
  producer: string | null;
  attester: string | null;
  points: string | null;
  attempt: string | null;
  ruleVersion: string | null;
  status: PassportStatus | null;
  challenges: number;
  events: CommunityEvent[];
}

/** Reconstruye el estado de cada pasaporte a partir de sus eventos (orden cronológico). Orientativo: el contrato manda. */
export function summarizePassports(events: CommunityEvent[]): Map<string, PassportSummary> {
  const out = new Map<string, PassportSummary>();
  for (const e of [...events].sort(oldestFirst)) {
    const id = e.args.passportId;
    if (id === undefined) continue;
    let p = out.get(id);
    if (!p) out.set(id, (p = { passportId: id, producer: null, attester: null, points: null, attempt: null, ruleVersion: null, status: null, challenges: 0, events: [] }));
    p.events.push(e);
    switch (e.name) {
      case 'Attested':
        Object.assign(p, { producer: e.args.producer, attester: e.args.attester, points: e.args.points, attempt: e.args.attempt, ruleVersion: e.args.ruleVersion, status: 'pending' as const });
        break;
      case 'Challenged':
        p.status = 'revoked';
        p.challenges++;
        break;
      case 'Voided':
        p.status = 'voided';
        break;
      case 'Finalized':
        p.status = 'final';
        break;
      case 'ChallengesReset':
        p.challenges = 0;
        break;
    }
  }
  return out;
}

export interface RankingRow {
  rank: number;
  account: string;
  points: string;
  passports: number;
}

/** Ranking por puntos finalizados (suma de `Finalized` por productor). Desempate por dirección para que sea estable. */
export function ranking(events: CommunityEvent[], limit: number): RankingRow[] {
  const acc = new Map<string, { points: bigint; passports: number }>();
  for (const e of events) {
    if (e.name !== 'Finalized') continue;
    const k = e.args.producer!.toLowerCase();
    const cur = acc.get(k) ?? { points: 0n, passports: 0 };
    cur.points += BigInt(e.args.points!);
    cur.passports++;
    acc.set(k, cur);
  }
  return [...acc.entries()]
    .sort(([ka, a], [kb, b]) => (a.points === b.points ? (ka < kb ? -1 : 1) : a.points > b.points ? -1 : 1))
    .slice(0, limit)
    .map(([account, v], i) => ({ rank: i + 1, account, points: v.points.toString(), passports: v.passports }));
}

export { newestFirst };
