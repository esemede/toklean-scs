import { BaseError, ContractFunctionRevertedError, keccak256, toBytes, zeroHash, type Abi, type Address, type Hex, type PublicClient } from 'viem';
import type { Deployment } from '../deployment-schema.ts';
import { circularProductNFTAbi, productNFTAbi, toKleanCatalogAbi, toKleanMarketplaceAbi, toKleanMerchantRegistryAbi } from '../generated/abis.ts';
import { ORDER_STATUS } from '../types.ts';

/** Lecturas on-chain que autorizan la bóveda y las revisiones (nunca se confía en el índice para esto). */
export interface VaultChain {
  /** `null` si no existe. */
  listing(id: number): Promise<{ seller: Address; metadataHash: Hex } | null>;
  /** `null` si la publicación no tiene edición NFT. */
  edition(id: number): Promise<{ supply: number } | null>;
  units(editionId: number, units: number[]): Promise<{ key: Address; claimed: boolean }[]>;
  order(id: number): Promise<{ listingId: number; buyer: Address; qty: number; status: (typeof ORDER_STATUS)[number] } | null>;
  claimedOfOrder(orderId: number): Promise<number>;
  /** Estado de varios pedidos a la vez; `null` si no se pudo leer. */
  orderStates(ids: number[]): Promise<({ status: (typeof ORDER_STATUS)[number]; qty: number; claimed: number } | null)[]>;
  isReviewer(account: Address): Promise<boolean>;
  /** Firma de wallet de contrato (ERC-1271 / ERC-6492). */
  verifySignature(address: Address, message: string, signature: Hex): Promise<boolean>;
}

/** Un `revert` significa "no existe"; un fallo del RPC se propaga. */
async function orNull<T>(read: Promise<T>): Promise<T | null> {
  try {
    return await read;
  } catch (e) {
    if (e instanceof BaseError && e.walk((x) => x instanceof ContractFunctionRevertedError)) return null;
    throw e;
  }
}

/** Dirección canónica de Multicall3 (Sepolia, Polygon...). En anvil no existe: se lee llamada a llamada. */
export const MULTICALL3: Address = '0xcA11bde05977b3631167028862bE2a173976CA11';

type Call = { address: Address; abi: Abi; functionName: string; args: readonly unknown[] };

/** Varias lecturas en un solo `eth_call` (menos CPU y subrequests en Workers). */
async function readMany(client: PublicClient, calls: Call[]): Promise<unknown[]> {
  if (calls.length === 0) return [];
  try {
    return await client.multicall({ contracts: calls, multicallAddress: MULTICALL3, allowFailure: false, batchSize: 0 });
  } catch {
    return Promise.all(calls.map((c) => client.readContract(c)));
  }
}

export function viemVaultChain(client: PublicClient, d: Deployment): VaultChain {
  const nft = () => {
    if (!d.ProductNFT) throw new Error('ProductNFT no configurado');
    return d.ProductNFT;
  };
  return {
    async listing(id) {
      const l = await orNull(client.readContract({ address: d.ToKleanCatalog, abi: toKleanCatalogAbi, functionName: 'getListing', args: [BigInt(id)] }));
      return l ? { seller: l.seller, metadataHash: l.metadataHash } : null;
    },
    async edition(id) {
      const e = await client.readContract({ address: nft(), abi: productNFTAbi, functionName: 'getEdition', args: [BigInt(id)] });
      return e.supply ? { supply: Number(e.supply) } : null;
    },
    async units(editionId, units) {
      const calls = units.map((u) => ({ address: nft(), abi: productNFTAbi, functionName: 'units', args: [BigInt(editionId), BigInt(u)] }));
      return (await readMany(client, calls)).map((r) => {
        const [key, claimed] = r as readonly [Address, boolean];
        return { key, claimed };
      });
    },
    async orderStates(ids) {
      const calls = ids.flatMap((id) => [
        { address: d.ToKleanMarketplace, abi: toKleanMarketplaceAbi, functionName: 'getOrder', args: [BigInt(id)] },
        { address: nft(), abi: productNFTAbi, functionName: 'claimedOfOrder', args: [BigInt(id)] },
      ]);
      const results = await readMany(client, calls);
      return ids.map((_, i) => {
        const o = results[2 * i] as { status: number; qty: number | bigint };
        return { status: ORDER_STATUS[Number(o.status)]!, qty: Number(o.qty), claimed: Number(results[2 * i + 1]) };
      });
    },
    async order(id) {
      const o = await orNull(client.readContract({ address: d.ToKleanMarketplace, abi: toKleanMarketplaceAbi, functionName: 'getOrder', args: [BigInt(id)] }));
      return o ? { listingId: Number(o.listingId), buyer: o.buyer, qty: Number(o.qty), status: ORDER_STATUS[Number(o.status)]! } : null;
    },
    async claimedOfOrder(orderId) {
      return Number(await client.readContract({ address: nft(), abi: productNFTAbi, functionName: 'claimedOfOrder', args: [BigInt(orderId)] }));
    },
    async isReviewer(account) {
      const [admin, verifier] = await Promise.all([
        client.readContract({ address: d.ToKleanMerchantRegistry, abi: toKleanMerchantRegistryAbi, functionName: 'hasRole', args: [zeroHash, account] }),
        client.readContract({ address: d.CircularProductNFT, abi: circularProductNFTAbi, functionName: 'hasRole', args: [keccak256(toBytes('VERIFIER_ROLE')), account] }),
      ]);
      return admin || verifier;
    },
    verifySignature: (address, message, signature) => client.verifyMessage({ address, message, signature }),
  };
}
