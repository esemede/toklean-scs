import type { Address, PublicClient } from 'viem';
import { p2PEscrowAbi } from '../generated/abis.ts';
import { TRADE_STATUS, type TradeStatus } from '../compraventa/chain.ts';

export const SIDES = ['sell', 'buy'] as const;
export const OFFER_STATUS = ['active', 'paused', 'closed'] as const;

export interface RawOffer {
  maker: Address;
  side: (typeof SIDES)[number];
  status: (typeof OFFER_STATUS)[number];
  paymentWindow: number;
  remaining: string;
  priceMilli: string;
  minClp: number;
  maxClp: number;
  payoutCommitment: string;
}
export interface RawTrade {
  buyer: Address;
  seller: Address;
  clp: number;
  status: TradeStatus;
  deadline: number;
  tkln: string;
  offerId: number;
  payoutCommitment: string;
  receiptCommitment: string;
}
export interface P2PLog {
  name: string;
  args: Record<string, unknown>;
  blockNumber: bigint;
  logIndex: number;
}
export interface P2PReader {
  getBlockNumber(): Promise<bigint>;
  getBlockTimestamp(block: bigint): Promise<number>;
  getLogs(from: bigint, to: bigint): Promise<P2PLog[]>;
  readOffer(id: number): Promise<RawOffer>;
  readTrade(id: number): Promise<RawTrade>;
}

export function viemP2PReader(client: PublicClient, address: Address): P2PReader {
  return {
    getBlockNumber: () => client.getBlockNumber({ cacheTime: 0 }),
    getBlockTimestamp: async (blockNumber) => Number((await client.getBlock({ blockNumber })).timestamp),
    async getLogs(from, to) {
      const logs = await client.getContractEvents({ address, abi: p2PEscrowAbi, fromBlock: from, toBlock: to, strict: true });
      return (logs as unknown as (Omit<P2PLog, 'name'> & { eventName: string })[])
        .map((l) => ({ name: l.eventName, args: l.args, blockNumber: l.blockNumber, logIndex: l.logIndex }))
        .sort((a, b) => (a.blockNumber === b.blockNumber ? a.logIndex - b.logIndex : a.blockNumber < b.blockNumber ? -1 : 1));
    },
    async readOffer(id) {
      const o = await client.readContract({ address, abi: p2PEscrowAbi, functionName: 'getOffer', args: [BigInt(id)] });
      return {
        maker: o.maker,
        side: SIDES[Number(o.side)]!,
        status: OFFER_STATUS[Number(o.status)]!,
        paymentWindow: Number(o.paymentWindow),
        remaining: o.remaining.toString(),
        priceMilli: o.priceMilli.toString(),
        minClp: Number(o.minClp),
        maxClp: Number(o.maxClp),
        payoutCommitment: o.payoutCommitment,
      };
    },
    async readTrade(id) {
      const t = await client.readContract({ address, abi: p2PEscrowAbi, functionName: 'getTrade', args: [BigInt(id)] });
      return {
        buyer: t.buyer,
        seller: t.seller,
        clp: Number(t.clp),
        status: TRADE_STATUS[Number(t.status)]!,
        deadline: Number(t.deadline),
        tkln: t.tkln.toString(),
        offerId: Number(t.offerId),
        payoutCommitment: t.payoutCommitment,
        receiptCommitment: t.receiptCommitment,
      };
    },
  };
}
