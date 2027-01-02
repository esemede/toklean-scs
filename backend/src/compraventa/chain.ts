/** Lecturas on-chain que autorizan la moderación y el canal privado (nunca se confía en el índice para esto). */
import { BaseError, ContractFunctionRevertedError, keccak256, toBytes, zeroHash, type Address, type Hex, type PublicClient } from 'viem';
import type { Deployment } from '../deployment-schema.ts';
import { openSellerRegistryAbi, p2PEscrowAbi, toKleanCatalogV2Abi, toKleanMarketplaceAbi } from '../generated/abis.ts';
import { ORDER_STATUS } from '../types.ts';

export const TRADE_STATUS = ['awaiting_payment', 'paid', 'disputed', 'released', 'cancelled', 'resolved'] as const;
export type TradeStatus = (typeof TRADE_STATUS)[number];

export interface OnchainOrder {
  buyer: Address;
  seller: Address;
  status: (typeof ORDER_STATUS)[number];
}
export interface OnchainTrade {
  buyer: Address;
  seller: Address;
  clp: number;
  status: TradeStatus;
  deadline: number;
  payoutCommitment: Hex;
  receiptCommitment: Hex;
}
export type RoleName = 'moderator' | 'admin' | 'arbiter' | 'p2pArbiter' | 'p2pEscalation';

export interface TradeChain {
  listing(id: number): Promise<{ seller: Address; metadataHash: Hex } | null>;
  order(id: number): Promise<OnchainOrder | null>;
  trade(id: number): Promise<OnchainTrade | null>;
  hasRole(role: RoleName, account: Address): Promise<boolean>;
  /** `P2PEscrow.rulesFrom`: desde cuándo puede actuar una cuenta nombrada árbitro. */
  rulesFrom(account: Address): Promise<number>;
  verifySignature(address: Address, message: string, signature: Hex): Promise<boolean>;
}

async function orNull<T>(read: Promise<T>): Promise<T | null> {
  try {
    return await read;
  } catch (e) {
    if (e instanceof BaseError && e.walk((x) => x instanceof ContractFunctionRevertedError)) return null;
    throw e;
  }
}

const id32 = (s: string) => keccak256(toBytes(s));

/** `d`: deployment de la compraventa (ver `compraventaDeployment`) y/o con `P2PEscrow`. Sin uno, sus lecturas dan `null`. */
export function viemTradeChain(client: PublicClient, d: Deployment, compraventa: boolean): TradeChain {
  const p2p = d.P2PEscrow;
  return {
    async listing(id) {
      if (!compraventa) return null;
      const l = await orNull(client.readContract({ address: d.ToKleanCatalog, abi: toKleanCatalogV2Abi, functionName: 'getListing', args: [BigInt(id)] }));
      return l ? { seller: l.seller, metadataHash: l.metadataHash } : null;
    },
    async order(id) {
      if (!compraventa) return null;
      const o = await orNull(client.readContract({ address: d.ToKleanMarketplace, abi: toKleanMarketplaceAbi, functionName: 'getOrder', args: [BigInt(id)] }));
      return o ? { buyer: o.buyer, seller: o.seller, status: ORDER_STATUS[Number(o.status)]! } : null;
    },
    async trade(id) {
      if (!p2p) return null;
      const t = await orNull(client.readContract({ address: p2p, abi: p2PEscrowAbi, functionName: 'getTrade', args: [BigInt(id)] }));
      return t
        ? { buyer: t.buyer, seller: t.seller, clp: Number(t.clp), status: TRADE_STATUS[Number(t.status)]!, deadline: Number(t.deadline), payoutCommitment: t.payoutCommitment, receiptCommitment: t.receiptCommitment }
        : null;
    },
    async hasRole(role, account) {
      const registry = (r: Hex) => client.readContract({ address: d.ToKleanMerchantRegistry, abi: openSellerRegistryAbi, functionName: 'hasRole', args: [r, account] });
      if (role === 'moderator' || role === 'admin') {
        return compraventa ? registry(role === 'admin' ? zeroHash : id32('MERCHANT_ADMIN_ROLE')) : false;
      }
      if (role === 'arbiter') {
        return compraventa ? client.readContract({ address: d.ToKleanMarketplace, abi: toKleanMarketplaceAbi, functionName: 'hasRole', args: [id32('ARBITER_ROLE'), account] }) : false;
      }
      return p2p ? client.readContract({ address: p2p, abi: p2PEscrowAbi, functionName: 'hasRole', args: [id32(role === 'p2pArbiter' ? 'ARBITER_ROLE' : 'ESCALATION_ROLE'), account] }) : false;
    },
    async rulesFrom(account) {
      return p2p ? Number(await client.readContract({ address: p2p, abi: p2PEscrowAbi, functionName: 'rulesFrom', args: [account] })) : 0;
    },
    verifySignature: (address, message, signature) => client.verifyMessage({ address, message, signature }),
  };
}
