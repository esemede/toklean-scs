import { sha256 } from '@noble/hashes/sha2.js';
import { bytesToHex } from '@noble/hashes/utils.js';
import { z } from 'zod';

export const CATEGORIES = [
  'home',
  'garden',
  'fashion',
  'electronics',
  'packaging',
  'food',
  'services',
  'education',
  'other',
] as const;
export type Category = (typeof CATEGORIES)[number];

/**
 * Forma de una URI de imagen: `ipfs://<cid>[/ruta]` o `http(s)://...`. Nada más (ni data:, javascript:, file:).
 * Qué hosts se aceptan lo decide `resolveUri` según la configuración (http sólo para este backend en desarrollo).
 */
export const MEDIA_URI = /^(ipfs:\/\/[A-Za-z0-9]{46,100}(\/[^\s]*)?|https?:\/\/[^\s]+)$/;

const mediaUri = z.string().max(256).regex(MEDIA_URI, 'URI no permitida (usa ipfs:// o https://)');
const text = (min: number, max: number) => z.string().trim().min(min).max(max);

export const ENERGY_SOURCES = ['solar', 'wind', 'hydro', 'grid', 'diesel', 'gasoline', 'wood', 'other'] as const;

const isoDate = z.iso.date();

/** Controles, caracteres de formato (bidi, ancho cero) y rellenos invisibles. */
const INVISIBLE = /[\p{Cc}\p{Cf}\p{Zl}\p{Zp}\u115F\u1160\u3164\uFFA0]/u;
const visible = (s: string) => !INVISIBLE.test(s);
const INVISIBLE_MESSAGE = 'sin caracteres invisibles';
const IPFS_EVIDENCE = /^ipfs:\/\/[A-Za-z0-9]{46,100}(\/[^\s]*)?$/;

/** Enlace de evidencia: `ipfs://<cid>` o `https://` a un dominio público, sin credenciales ni hosts IP o locales. */
function isEvidenceUri(uri: string): boolean {
  if (/[\s"<>\\`]/.test(uri) || INVISIBLE.test(uri)) return false;
  if (uri.startsWith('ipfs://')) return IPFS_EVIDENCE.test(uri);
  if (!uri.startsWith('https://')) return false;
  let u: URL;
  try {
    u = new URL(uri);
  } catch {
    return false;
  }
  // `new URL` normaliza las IPv4 escritas en otras bases; las IPv6 quedan entre corchetes.
  const host = u.hostname.replace(/\.$/, '');
  if (u.username || u.password || host.startsWith('[') || /^[\d.]+$/.test(host)) return false;
  return host.includes('.') && !/\.(localhost|local|internal)$/.test(host);
}

/** Declaración de producción del lote. Es lo que afirma la tienda: el backend no la comprueba ni descarga la evidencia. */
export const productionSchema = z.strictObject({
  lotUnits: z.number().int().min(1).max(1_000_000_000),
  period: z
    .strictObject({ from: isoDate, to: isoDate })
    .refine((p) => p.from <= p.to, 'from debe ser anterior o igual a to')
    .optional(),
  energy: z.array(z.strictObject({ source: z.enum(ENERGY_SOURCES), kWh: z.number().min(0).max(1_000_000_000) })).min(1).max(16),
  materials: z
    .array(
      z.strictObject({
        name: text(1, 80).refine(visible, INVISIBLE_MESSAGE),
        grams: z.number().min(0).max(1_000_000_000_000),
        recycledPct: z.number().min(0).max(100),
        origin: text(1, 120).refine(visible, INVISIBLE_MESSAGE).optional(),
      }),
    )
    .max(30),
  processDescription: text(1, 2000)
    .refine((s) => visible(s.replace(/\r?\n/g, '')), INVISIBLE_MESSAGE)
    .optional(),
  evidence: z
    .array(
      z.strictObject({
        label: text(1, 80).refine(visible, INVISIBLE_MESSAGE),
        uri: z.string().max(256).refine(isEvidenceUri, 'usa ipfs://<cid> o https:// a un dominio público'),
      }),
    )
    .max(10),
});

export const listingMetadataSchema = z.strictObject({
  schema: z.literal('toklean.listing/1'),
  name: text(1, 120),
  description: text(1, 2000),
  image: mediaUri,
  images: z.array(mediaUri).max(6).optional(),
  category: z.enum(CATEGORIES),
  tags: z.array(text(1, 30)).max(8).optional(),
  condition: z.enum(['new', 'refurbished']).optional(),
  production: productionSchema.optional(),
  sustainability: z
    .strictObject({
      recycledContentPct: z.number().min(0).max(100).optional(),
      co2eKg: z.number().min(0).max(1_000_000).optional(),
      certifications: z.array(text(1, 60)).max(10).optional(),
    })
    .optional(),
  shipping: z
    .strictObject({
      regions: z.array(text(1, 40)).max(20),
      days: z.number().int().min(0).max(120).optional(),
      carbonOffset: z.boolean().optional(),
    })
    .optional(),
});
export type ListingMetadata = z.infer<typeof listingMetadataSchema>;

export const CONDITIONS_V2 = ['like_new', 'good', 'fair', 'for_parts'] as const;
/** Versión de las reglas y de la lista de artículos prohibidos que acepta el vendedor. */
export const RULES_VERSION = '2027-01-01.1';
/** "alimentos" está prohibido y los servicios salen de la compraventa. */
const CATEGORIES_V2 = CATEGORIES.filter((c) => c !== 'services' && c !== 'food') as [Category, ...Category[]];

const listingV2Shape = z.strictObject({
  schema: z.literal('toklean.listing/2'),
  offer: z.enum(['used', 'circular']),
  name: text(1, 120),
  description: text(1, 2000),
  image: mediaUri,
  images: z.array(mediaUri).max(6).optional(),
  category: z.enum(CATEGORIES_V2),
  tags: z.array(text(1, 30)).max(8).optional(),
  condition: z.enum(CONDITIONS_V2).optional(),
  /** `[]` declara que no hay defectos. */
  defects: z.array(text(1, 200)).max(10).optional(),
  declaration: z.strictObject({
    ownItem: z.literal(true),
    notProhibited: z.literal(true),
    rulesVersion: z.string().min(1).max(32),
    sellerType: z.enum(['occasional', 'business']),
  }),
  production: productionSchema.optional(),
  shipping: z.strictObject({ regions: z.array(text(1, 40)).max(20), days: z.number().int().min(0).max(120).optional() }).optional(),
});

const usedRules = (v: z.infer<typeof listingV2Shape>, ctx: z.RefinementCtx) => {
  const issue = (path: string, message: string) => ctx.addIssue({ code: 'custom', path: path.split('.'), message });
  if (v.offer !== 'used') return;
  if (!v.condition) issue('condition', 'un usado declara su condición');
  if (!v.defects) issue('defects', 'describe los defectos, o [] si no tiene');
  // Un aparato eléctrico "para repuestos" puede ser un residuo (RAEE): no se admite (cumplimiento.md §2).
  if (v.condition === 'for_parts' && v.category === 'electronics') issue('condition', 'no se admite "para repuestos" en electrónica');
  if (v.production) issue('production', 'sólo en productos circulares');
};

/** Lectura: acepta cualquier versión de reglas ya publicada. */
export const listingMetadataV2Schema = listingV2Shape.superRefine(usedRules);
/** Subida: además exige la versión vigente de las reglas. */
export const listingUploadSchemaV2 = listingV2Shape.superRefine((v, ctx) => {
  usedRules(v, ctx);
  if (v.declaration.rulesVersion !== RULES_VERSION) ctx.addIssue({ code: 'custom', path: ['declaration', 'rulesVersion'], message: `las reglas vigentes son ${RULES_VERSION}` });
});
export type ListingMetadataV2 = z.infer<typeof listingV2Shape>;
/** Lo que puede tener guardado el índice: `listing/1` (V1) o `listing/2`. */
export type AnyListingMetadata = Omit<Partial<ListingMetadataV2>, 'schema' | 'name' | 'description' | 'image' | 'category' | 'condition' | 'shipping'> &
  Omit<ListingMetadata, 'schema' | 'condition' | 'category'> & {
    schema: ListingMetadata['schema'] | ListingMetadataV2['schema'];
    category: Category;
    condition?: ListingMetadata['condition'] | ListingMetadataV2['condition'];
  };

export const merchantProfileSchema = z.strictObject({
  schema: z.literal('toklean.merchant/1'),
  name: text(1, 80),
  description: text(1, 1000).optional(),
  country: z.string().regex(/^[A-Z]{2}$/, 'código ISO-3166 alfa-2 en mayúsculas').optional(),
  logo: mediaUri.optional(),
  website: z.string().max(200).regex(/^https:\/\/[^\s]+$/).optional(),
  contact: text(1, 120).optional(),
  /** Personalización de la tienda. */
  tagline: text(1, 120).optional(),
  banner: mediaUri.optional(),
  links: z.array(z.string().max(200).regex(/^https:\/\/[^\s]+$/)).max(5).optional(),
  shippingPolicy: text(1, 600).optional(),
  returnPolicy: text(1, 600).optional(),
});
export type MerchantProfile = z.infer<typeof merchantProfileSchema>;

export type MetadataKind = 'listing' | 'merchant';
export const schemaFor = { listing: listingMetadataSchema, merchant: merchantProfileSchema } as const;

/** JSON con claves ordenadas: el mismo contenido siempre produce los mismos bytes (y el mismo hash). */
export function canonicalize(value: unknown): string {
  if (Array.isArray(value)) return `[${value.map(canonicalize).join(',')}]`;
  if (value && typeof value === 'object') {
    const entries = Object.entries(value as Record<string, unknown>)
      .filter(([, v]) => v !== undefined)
      .sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0));
    return `{${entries.map(([k, v]) => `${JSON.stringify(k)}:${canonicalize(v)}`).join(',')}}`;
  }
  return JSON.stringify(value);
}

/** SHA-256 en hex. Sincrónico y sin APIs de Node: corre igual en Node y en Workers. */
export const sha256Hex = (data: Uint8Array | string) =>
  bytesToHex(sha256(typeof data === 'string' ? new TextEncoder().encode(data) : data));
