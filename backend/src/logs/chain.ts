import type { Address, PublicClient } from 'viem';
import type { RawLog, RawLogReader } from './types.ts';

/** Máximo de direcciones por `eth_getLogs` que acepta el RPC público (publicnode). */
export const MAX_ADDRESSES_PER_QUERY = 10;

/** Lector de logs crudos de varios contratos con un cliente viem. */
export function viemRawLogReader(client: PublicClient, addresses: Address[]): RawLogReader {
  return {
    getBlockNumber: () => client.getBlockNumber({ cacheTime: 0 }),
    async getLogs(from, to) {
      // Con más de 10 direcciones el RPC rechaza la consulta: se divide en grupos. Si un grupo falla, falla todo el
      // tramo y el cursor no avanza, así que no se pierden eventos.
      const groups: Address[][] = [];
      for (let i = 0; i < addresses.length; i += MAX_ADDRESSES_PER_QUERY) groups.push(addresses.slice(i, i + MAX_ADDRESSES_PER_QUERY));
      const logs = (await Promise.all(groups.map((address) => client.getLogs({ address, fromBlock: from, toBlock: to }))))
        .flat()
        .sort((a, b) => Number((a.blockNumber ?? 0n) - (b.blockNumber ?? 0n)) || (a.logIndex ?? 0) - (b.logIndex ?? 0));
      return logs.flatMap((l): RawLog[] =>
        l.blockNumber == null || l.logIndex == null
          ? []
          : [{ block: Number(l.blockNumber), index: l.logIndex, address: l.address.toLowerCase(), topics: [...l.topics], data: l.data, tx: l.transactionHash ?? '' }],
      );
    },
  };
}
