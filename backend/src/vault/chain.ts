import { BaseError, ContractFunctionRevertedError, keccak256, toBytes, zeroHash, type Address, type Hex, type PublicClient } from 'viem';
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
      return Promise.all(
        units.map(async (u) => {
          const [key, claimed] = await client.readContract({ address: nft(), abi: productNFTAbi, functionName: 'units', args: [BigInt(editionId), BigInt(u)] });
          return { key, claimed };
        }),
      );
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
