import { tmpdir } from 'node:os';
import { encodeAbiParameters, encodeEventTopics, getAbiItem, getAddress, type Abi } from 'viem';
import { describe, expect, it } from 'vitest';
import { createApi } from '../src/api/router.ts';
import type { CommunityChain } from '../src/community/chain.ts';
import { alertLine, decodeAll, isAlert, ranking, summarizePassports } from '../src/community/events.ts';
import { CommunityService } from '../src/community/service.ts';
import { impactLedgerAbi, ruleBookAbi } from '../src/indexer/abis.ts';
import { Indexer } from '../src/indexer/indexer.ts';
import { emptyState } from '../src/types.ts';
import { LogIndex, MemoryLogStore } from '../src/logs/log-index.ts';
import type { RawLog } from '../src/logs/types.ts';
import { parseDeployment } from '../src/deployment-schema.ts';
import { POLICY, FakeChain } from './helpers.ts';
import { MemorySnapshotStore } from '../src/indexer/snapshot.ts';
import { FileStore } from '../src/metadata/store.ts';

const RB = '0xf5ac0c0bbc6dfbd5f64df3a601a7982c7a72792c';
const IL = '0xed921d5fa5b7e20ead50eb3e172a277adc32f1ab';
const ADDRS = { ruleBook: RB, impactLedger: IL };
const P1 = '0x00000000000000000000000000000000000000a1';
const P2 = '0x00000000000000000000000000000000000000a2';
const ATT = '0x00000000000000000000000000000000000000c1';
const ADMIN = '0x00000000000000000000000000000000000000d1';
const H = `0x${'ab'.repeat(32)}` as const;

/** Construye un log crudo real (topics + data) a partir del ABI. */
function mk(abi: Abi, address: string, name: string, args: Record<string, unknown>, block: number, index = 0): RawLog {
  const item = getAbiItem({ abi, name }) as unknown as { inputs: { name: string; type: string; indexed?: boolean }[] };
  const topics = encodeEventTopics({ abi, eventName: name, args } as never);
  const data = encodeAbiParameters(
    item.inputs.filter((i) => !i.indexed),
    item.inputs.filter((i) => !i.indexed).map((i) => args[i.name]),
  );
  return { block, index, address, topics: [...topics] as string[], data, tx: `0x${block.toString(16).padStart(64, '0')}` };
}
const il = (name: string, args: Record<string, unknown>, block: number, index = 0) => mk(impactLedgerAbi as Abi, IL, name, args, block, index);
const rb = (name: string, args: Record<string, unknown>, block: number, index = 0) => mk(ruleBookAbi as Abi, RB, name, args, block, index);

const LOGS: RawLog[] = [
  rb('RulesPublished', { version: 1n, docHash: H, uri: 'ipfs://rules1' }, 100),
  il('Attested', { passportId: 1n, producer: P1, attester: ATT, points: 5000n, ruleVersion: 1n, attempt: 1n, evidenceHash: H, uri: 'ipfs://e' }, 110),
  il('Attested', { passportId: 2n, producer: P2, attester: ATT, points: 9000n, ruleVersion: 1n, attempt: 1n, evidenceHash: H, uri: 'ipfs://e' }, 111),
  il('Challenged', { passportId: 2n, challenger: ADMIN, attester: ATT, attempt: 1n, evidenceHash: H, uri: 'ipfs://c' }, 120),
  il('Finalized', { passportId: 1n, producer: P1, points: 5000n, ruleVersion: 1n, timestamp: 1700n }, 130),
  il('Attested', { passportId: 3n, producer: P1, attester: ATT, points: 2500n, ruleVersion: 1n, attempt: 1n, evidenceHash: H, uri: 'ipfs://e' }, 131),
  il('Finalized', { passportId: 3n, producer: P1, points: 2500n, ruleVersion: 1n, timestamp: 1800n }, 140),
  il('RecClaimed', { passportId: 1n, producer: P1, to: P1, pointsConverted: 1000n, recMinted: 10n, pointsRemaining: 4000n }, 150),
  il('ChallengesReset', { passportId: 2n, admin: ADMIN }, 160),
  il('Pardoned', { passportId: 2n, attester: ATT, admin: ADMIN }, 161),
  il('RoleGranted', { role: H, account: ATT, sender: ADMIN }, 162),
  il('RoleRevoked', { role: H, account: ATT, sender: ADMIN }, 163),
  { block: 170, index: 0, address: '0x00000000000000000000000000000000000000ff', topics: [H], data: '0x', tx: '0x1' }, // ajeno
];

describe('decodificación', () => {
  const events = decodeAll(LOGS, ADDRS);

  it('decodifica ambos contratos e ignora logs ajenos o desconocidos', () => {
    expect(events).toHaveLength(LOGS.length - 1);
    expect(events[1]).toMatchObject({ contract: 'impactLedger', name: 'Attested', args: { passportId: '1', points: '5000', producer: getAddress(P1) } });
    expect(decodeAll([{ ...LOGS[0]!, topics: [H] }], ADDRS)).toEqual([]);
  });

  it('marca como alerta sólo los eventos sensibles', () => {
    const names = events.filter(isAlert).map((e) => e.name);
    expect(names).toEqual(['RulesPublished', 'ChallengesReset', 'Pardoned', 'RoleGranted', 'RoleRevoked']);
  });

  it('la línea de alerta no incluye la URI', () => {
    const line = alertLine(events[0]!);
    expect(line).toContain('ALERT ruleBook.RulesPublished');
    expect(line).not.toContain('ipfs://');
  });

  it('calcula el ranking por puntos finalizados', () => {
    expect(ranking(events, 10)).toEqual([{ rank: 1, account: P1, points: '7500', passports: 2 }]);
  });

  it('resume el estado de cada pasaporte', () => {
    const s = summarizePassports(events);
    expect(s.get('1')).toMatchObject({ status: 'final', points: '5000' });
    expect(s.get('2')).toMatchObject({ status: 'revoked', challenges: 0 }); // el reset de apelación pone el contador en 0
  });
});

describe('LogIndex.onNewLogs', () => {
  it('entrega los logs de cada tramo y un fallo del callback no detiene el índice', async () => {
    const seen: number[] = [];
    const reader = { getBlockNumber: async () => 300n, getLogs: async (f: bigint, t: bigint) => LOGS.filter((l) => l.block >= Number(f) && l.block <= Number(t)) };
    const store = new MemoryLogStore();
    const msgs: string[] = [];
    const idx = new LogIndex({ reader, store, startBlock: 100, addresses: [RB, IL], chunkBlocks: 100, log: (m) => msgs.push(m), onNewLogs: (l) => { seen.push(l.length); throw new Error('boom'); } });
    const r = await idx.sync();
    expect(seen.reduce((a, b) => a + b, 0)).toBe(LOGS.length);
    expect(r.to).toBe(298);
    expect(await store.cursor()).toBe(298);
    expect(msgs.some((m) => m.includes('onNewLogs falló'))).toBe(true);
  });
});

describe('API /v1/community', () => {
  const chain: CommunityChain = {
    async readRules() {
      return { active: 1, count: 1, versions: [{ version: 1, docHash: H, publishedAt: 1700, params: { epochLength: '86400', materialWeightBps: ['10000'] } }] };
    },
    async readPoints(a) {
      return a.toLowerCase() === P1 ? 7500n : 0n;
    },
  };

  async function setup(withCommunity = true, logsIn: RawLog[] = LOGS, hiddenAccounts: string[] = []) {
    const store = new MemoryLogStore();
    await store.append(logsIn, 200);
    const logs = new LogIndex({ reader: { getBlockNumber: async () => 300n, getLogs: async () => [] }, store, startBlock: 1, addresses: [RB, IL] });
    const indexer = new Indexer({ chain: new FakeChain(), chainId: 31337, startBlock: 1, snapshots: new MemorySnapshotStore(), fetchJson: async () => ({}), policy: POLICY });
    indexer.state = emptyState(31337, 1);
    const community = withCommunity ? new CommunityService({ addresses: ADDRS, startBlock: 12344703, logs, chain, cacheMs: 0 }) : undefined;
    const deployment = parseDeployment({ chainId: 31337, ToKleanToken: P1, CircularProductNFT: P1, ToKleanMerchantRegistry: P1, ToKleanCatalog: P1, ToKleanMarketplace: P1, marketplaceStartBlock: 1 });
    const api = createApi({ indexer, chain: new FakeChain(), store: new FileStore(tmpdir(), POLICY.baseUrl), deployment, policy: POLICY, corsOrigins: [], uploadsPerHour: 10, logs, community, hiddenAccounts });
    return async (path: string) => {
      const res = await api(new Request(`http://x${path}`));
      return { status: res.status, json: async () => (await res.json()) as any };
    };
  }

  it('devuelve las reglas vigentes con la URI del documento', async () => {
    const get = await setup();
    const body = await (await get('/v1/community/rules')).json();
    expect(body).toMatchObject({ activeVersion: 1, versionCount: 1, versions: [{ version: 1, uri: 'ipfs://rules1', active: true, params: { epochLength: '86400' } }] });
  });

  it('devuelve puntos por cuenta leyendo el contrato', async () => {
    const get = await setup();
    const body = await (await get(`/v1/community/points/${P1}`)).json();
    expect(body).toMatchObject({ points: '7500', finalizedPassports: 2, recClaims: 1, pointsConverted: '1000', recMinted: '10', truncated: false });
    expect((await (await get(`/v1/community/points/${P2}`)).json()).points).toBe('0');
  });

  it('devuelve el ranking', async () => {
    const get = await setup();
    expect((await (await get('/v1/community/ranking?limit=5')).json()).items).toEqual([{ rank: 1, account: P1, points: '7500', passports: 2 }]);
  });

  it('excluye las cuentas ocultas del ranking antes de numerar, sin tocar sus puntos', async () => {
    const get = await setup(true, [...LOGS, il('Finalized', { passportId: 4n, producer: P2, points: 100n, ruleVersion: 1n, timestamp: 1900n }, 180)], [getAddress(P1)]);
    expect((await (await get('/v1/community/ranking?limit=1')).json()).items).toEqual([{ rank: 1, account: P2, points: '100', passports: 1 }]);
    expect((await (await get(`/v1/community/points/${P1}`)).json()).points).toBe('7500');
  });

  it('informa voided sin contarlo como impugnación y vuelve a pending al atestar de nuevo', async () => {
    const attested = (attempt: bigint, block: number) => il('Attested', { passportId: 9n, producer: P1, attester: ATT, points: 10n, ruleVersion: 1n, attempt, evidenceHash: H, uri: 'ipfs://e' }, block);
    const voided = [attested(1n, 180), il('Voided', { passportId: 9n, caller: ADMIN, attester: ATT, attempt: 1n }, 181)];
    const read = async (logs: RawLog[]) => (await (await (await setup(true, logs))('/v1/community/attestations?passportId=9')).json()).items[0];
    expect(await read(voided)).toMatchObject({ status: 'voided', challenges: 0 });
    expect(await read([...voided, attested(2n, 182)])).toMatchObject({ status: 'pending' });
  });

  it('lista atestaciones y desafíos, con filtros', async () => {
    const get = await setup();
    const all = await (await get('/v1/community/attestations')).json();
    expect(all.items.map((p: { passportId: string }) => p.passportId)).toEqual(['2', '1', '3']);
    const one = await (await get('/v1/community/attestations?passportId=2')).json();
    expect(one.items).toHaveLength(1);
    expect(one.items[0].events.map((e: { name: string }) => e.name)).toEqual(['Pardoned', 'ChallengesReset', 'Challenged', 'Attested']);
    const byProducer = await (await get(`/v1/community/attestations?producer=${P2}`)).json();
    expect(byProducer.items).toHaveLength(1);
  });

  it('lista las alertas, más recientes primero', async () => {
    const get = await setup();
    const body = await (await get('/v1/community/alerts')).json();
    expect(body.items.map((e: { name: string }) => e.name)).toEqual(['RoleRevoked', 'RoleGranted', 'Pardoned', 'ChallengesReset', 'RulesPublished']);
  });

  it('valida parámetros y responde 404 sin fase comunidad', async () => {
    const get = await setup();
    expect((await get('/v1/community/points/0x123')).status).toBe(404);
    expect((await get('/v1/community/ranking?limit=0')).status).toBe(400);
    const off = await setup(false);
    expect((await off('/v1/community/ranking')).status).toBe(404);
  });

  it('expone las direcciones en /v1/config sin cambiar los campos existentes', async () => {
    const get = await setup();
    const cfg = await (await get('/v1/config')).json();
    expect(cfg.contracts).toMatchObject({ token: P1, ruleBook: RB, impactLedger: IL });
    expect(cfg.communityStartBlock).toBe(12344703);
  });
});

describe('deployment y configuración', () => {
  it('acepta despliegues con y sin la fase comunidad', () => {
    const base = { chainId: 1, ToKleanToken: P1, CircularProductNFT: P1, ToKleanMerchantRegistry: P1, ToKleanCatalog: P1, ToKleanMarketplace: P1, marketplaceStartBlock: 1 };
    expect(parseDeployment(base).RuleBook).toBeUndefined();
    expect(parseDeployment({ ...base, RuleBook: RB, ImpactLedger: IL, communityStartBlock: 5 })).toMatchObject({ RuleBook: RB, communityStartBlock: 5 });
    expect(() => parseDeployment({ ...base, RuleBook: 'nope' })).toThrow();
  });
});
