import { createPublicClient, custom, decodeFunctionData, encodeFunctionResult, multicall3Abi, type Abi, type Address, type Hex } from 'viem';
import { describe, expect, it } from 'vitest';
import type { Deployment } from '../src/deployment-schema.ts';
import { productNFTAbi, toKleanMarketplaceAbi } from '../src/generated/abis.ts';
import { MULTICALL3, viemVaultChain } from '../src/vault/chain.ts';

const NFT = '0x00000000000000000000000000000000000000ff' as Address;
const KEY = '0x00000000000000000000000000000000000000aa' as Address;
const deployment = { ProductNFT: NFT, ToKleanMarketplace: '0x00000000000000000000000000000000000000bb' } as unknown as Deployment;

function reply(data: Hex): Hex {
  const d = decodeFunctionData({ abi: [...productNFTAbi, ...toKleanMarketplaceAbi] as Abi, data });
  if (d.functionName === 'units') return encodeFunctionResult({ abi: productNFTAbi, functionName: 'units', result: [KEY, true] });
  if (d.functionName === 'claimedOfOrder') return encodeFunctionResult({ abi: productNFTAbi, functionName: 'claimedOfOrder', result: 2n });
  const order = toKleanMarketplaceAbi.find((x) => x.type === 'function' && x.name === 'getOrder')!;
  const zero = (p: any): any => (p.components ? Object.fromEntries(p.components.map((c: any) => [c.name, zero(c)])) : p.type === 'address' ? KEY : p.type === 'bytes32' ? `0x${'0'.repeat(64)}` : p.type === 'string' ? '' : p.type === 'bool' ? false : 3);
  return encodeFunctionResult({ abi: toKleanMarketplaceAbi, functionName: 'getOrder', result: zero((order as any).outputs[0]) });
}

describe.each([true, false])('lecturas agrupadas (Multicall3 presente: %s)', (present) => {
  it('lee unidades y estado de pedidos', async () => {
    let calls = 0;
    const client = createPublicClient({
      transport: custom(
        {
          request: async ({ params }: any) => {
            calls++;
            if (params[0].to.toLowerCase() !== MULTICALL3.toLowerCase()) return reply(params[0].data);
            if (!present) return '0x';
            const d = decodeFunctionData({ abi: multicall3Abi, data: params[0].data });
            return encodeFunctionResult({
              abi: multicall3Abi,
              functionName: 'aggregate3',
              result: (d.args![0] as readonly { callData: Hex }[]).map((c) => ({ success: true, returnData: reply(c.callData) })),
            });
          },
        },
        { retryCount: 0 },
      ),
    });
    const chain = viemVaultChain(client, deployment);
    expect(await chain.units(1, [0, 1, 2])).toEqual(Array(3).fill({ key: expect.stringMatching(/aa$/i), claimed: true }));
    if (present) expect(calls).toBe(1);
    expect(await chain.orderStates([5, 6])).toEqual(Array(2).fill({ status: expect.any(String), qty: 3, claimed: 2 }));
  });
});
