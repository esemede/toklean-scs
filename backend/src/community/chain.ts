import type { Address, PublicClient } from 'viem';
import { impactLedgerAbi, ruleBookAbi } from '../indexer/abis.ts';

export interface RuleVersion {
  version: number;
  docHash: string;
  publishedAt: number;
  /** Parámetros con todo número como string (los hay de hasta 128 bits). */
  params: Record<string, string | string[]>;
}

/** Lecturas autoritativas de la fase comunidad (permite probar la API sin nodo). */
export interface CommunityChain {
  readRules(maxVersions: number): Promise<{ active: number; count: number; versions: RuleVersion[] }>;
  readPoints(account: Address): Promise<bigint>;
}

const str = (v: unknown): string | string[] => (Array.isArray(v) ? v.map(String) : String(v));

export function viemCommunityChain(client: PublicClient, ruleBook: Address, ledger: Address): CommunityChain {
  return {
    async readRules(maxVersions) {
      const [active, count] = await Promise.all([
        client.readContract({ address: ruleBook, abi: ruleBookAbi, functionName: 'activeVersion' }),
        client.readContract({ address: ruleBook, abi: ruleBookAbi, functionName: 'versionCount' }),
      ]);
      const last = Number(count);
      const first = Math.max(1, last - maxVersions + 1);
      const ids = Array.from({ length: Math.max(0, last - first + 1) }, (_, i) => first + i);
      const rows = await Promise.all(ids.map((v) => client.readContract({ address: ruleBook, abi: ruleBookAbi, functionName: 'getVersion', args: [BigInt(v)] })));
      const versions = rows.map(([docHash, publishedAt, params], i): RuleVersion => ({
        version: ids[i]!,
        docHash,
        publishedAt: Number(publishedAt),
        params: Object.fromEntries(Object.entries(params).map(([k, v]) => [k, str(v)])),
      }));
      return { active: Number(active), count: last, versions: versions.reverse() };
    },
    readPoints: (account) => client.readContract({ address: ledger, abi: impactLedgerAbi, functionName: 'pointsOf', args: [account] }),
  };
}
