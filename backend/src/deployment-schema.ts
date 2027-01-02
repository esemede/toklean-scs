import { z } from 'zod';
import type { Address } from 'viem';

const address = z.string().regex(/^0x[0-9a-fA-F]{40}$/).transform((v) => v as Address);

const schema = z.object({
  chainId: z.number().int().positive(),
  ToKleanToken: address,
  CircularProductNFT: address,
  ToKleanMerchantRegistry: address,
  ToKleanCatalog: address,
  ToKleanMarketplace: address,
  marketplaceStartBlock: z.number().int().min(0),
  // Fase comunidad (opcionales: los despliegues anteriores no las tienen).
  RuleBook: address.optional(),
  ImpactLedger: address.optional(),
  communityStartBlock: z.number().int().min(0).optional(),
  // NFT como producto (opcional): activa la bóveda del QR.
  ProductNFT: address.optional(),
  ProductImpact: address.optional(),
  // Compraventa (scripts/DeployCompraventa.s.sol) e intercambio P2P: sin ellas el backend se comporta como antes.
  OpenSellerRegistry: address.optional(),
  ToKleanCatalogV2: address.optional(),
  ToKleanMarketplaceV2: address.optional(),
  ProductImpactV2: address.optional(),
  ProductNFTV2: address.optional(),
  compraventaStartBlock: z.number().int().min(0).optional(),
  P2PEscrow: address.optional(),
  p2pStartBlock: z.number().int().min(0).optional(),
});

export type Deployment = z.infer<typeof schema>;

export const COMPRAVENTA_KEYS = ['OpenSellerRegistry', 'ToKleanCatalogV2', 'ToKleanMarketplaceV2', 'ProductImpactV2', 'ProductNFTV2', 'compraventaStartBlock'] as const;

/** Con la compraventa desplegada, el mismo deployment con los contratos nuevos en los lugares de la V1; si no, `undefined`. */
export function compraventaDeployment(d: Deployment): Deployment | undefined {
  const present = COMPRAVENTA_KEYS.filter((k) => d[k] !== undefined);
  if (present.length === 0) return undefined;
  if (present.length !== COMPRAVENTA_KEYS.length) throw new Error(`compraventa incompleta: faltan ${COMPRAVENTA_KEYS.filter((k) => d[k] === undefined).join(', ')}`);
  return {
    ...d,
    ToKleanMerchantRegistry: d.OpenSellerRegistry!,
    ToKleanCatalog: d.ToKleanCatalogV2!,
    ToKleanMarketplace: d.ToKleanMarketplaceV2!,
    ProductImpact: d.ProductImpactV2!,
    ProductNFT: d.ProductNFTV2!,
    marketplaceStartBlock: d.compraventaStartBlock!,
  };
}

export function parseDeployment(raw: unknown): Deployment {
  const parsed = schema.safeParse(raw);
  if (!parsed.success) {
    const missing = parsed.error.issues.map((i) => i.path.join('.')).join(', ');
    throw new Error(`deployments inválido (¿falta desplegar el marketplace? campos: ${missing})`);
  }
  return parsed.data;
}
