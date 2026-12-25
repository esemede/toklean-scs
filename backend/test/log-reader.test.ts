import { describe, expect, it, vi } from 'vitest';
import type { Address, PublicClient } from 'viem';
import { MAX_ADDRESSES_PER_QUERY, viemRawLogReader } from '../src/logs/chain.ts';

const addr = (i: number) => `0x${i.toString(16).padStart(40, '0')}` as Address;
const log = (address: Address, blockNumber: bigint, logIndex: number) => ({ address, blockNumber, logIndex, topics: [], data: '0x', transactionHash: '0x1' });

describe('viemRawLogReader', () => {
  it('divide las direcciones en grupos de 10 y devuelve los logs ordenados', async () => {
    const getLogs = vi.fn(async ({ address }: { address: Address[] }) => [log(address[0]!, address.length === 1 ? 5n : 9n, 0)]);
    const reader = viemRawLogReader({ getLogs } as unknown as PublicClient, Array.from({ length: 11 }, (_, i) => addr(i + 1)));
    const logs = await reader.getLogs(1n, 10n);
    expect(getLogs.mock.calls.map((c) => c[0].address.length)).toEqual([MAX_ADDRESSES_PER_QUERY, 1]);
    expect(logs.map((l) => l.block)).toEqual([5, 9]);
  });

  it('si un grupo falla, falla el tramo entero', async () => {
    const getLogs = vi.fn().mockResolvedValueOnce([]).mockRejectedValueOnce(new Error('rpc'));
    const reader = viemRawLogReader({ getLogs } as unknown as PublicClient, Array.from({ length: 11 }, (_, i) => addr(i + 1)));
    await expect(reader.getLogs(1n, 10n)).rejects.toThrow('rpc');
  });
});
