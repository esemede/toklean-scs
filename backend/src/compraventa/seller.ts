import type { Address } from 'viem';
import type { ChainReader } from '../indexer/chain.ts';

/** Estado 4 = `Suspended` en el registro. Se lee siempre de la cadena. */
export const activeSeller = async (chain: ChainReader, account: Address): Promise<boolean> => (await chain.readMerchants([account]))[0]?.status !== 4;
