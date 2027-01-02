/** Moderación y reputación de la compraventa (rutas en openspec/changes/compraventa-p2p-tkln/interfaz.md). */
import { z } from 'zod';
import { ApiError, json } from '../api/http.ts';
import { parseJson, type Authorize } from '../api/signed.ts';
import type { Indexer } from '../indexer/indexer.ts';
import type { Scope } from '../vault/store.ts';
import { moderationOf } from './catalog.ts';
import type { TradeChain } from './chain.ts';
import { moderationState, REPORT_CATEGORIES, type Decision, type ModerationStore } from './moderation-store.ts';
import { PUBLIC_RULES } from './rules.ts';

const MAX_BYTES = 8 * 1024;
const category = z.enum(REPORT_CATEGORIES);
const reportBody = z.strictObject({ category, text: z.string().trim().max(500).default('') });
const decisionBody = z.strictObject({
  action: z.enum(['hide', 'show']),
  category,
  reason: z.string().trim().min(1).max(300),
  metadataHash: z.string().regex(/^0x[0-9a-fA-F]{64}$/),
});
/** Al resolver una apelación la categoría es opcional: se hereda de la decisión apelada. */
const resolveBody = decisionBody.extend({ category: category.optional() });
const appealBody = z.strictObject({ text: z.string().trim().min(1).max(500) });
const logQuery = z.object({ limit: z.coerce.number().int().min(1).max(200).default(50) });

const same = (a: string, b: string) => a.toLowerCase() === b.toLowerCase();

export interface ModerationDeps {
  indexer: Indexer;
  chain: TradeChain;
  store: ModerationStore;
  scope: Scope;
  authorize: Authorize;
  now: () => number;
  /** HMAC de una wallet; ausente sin `TRADE_DATA_KEY`. */
  fingerprint?: (account: string) => string;
}

export function moderationRoutes(deps: ModerationDeps) {
  const { store, scope, chain, authorize, indexer, now } = deps;

  async function listingOrThrow(id: number) {
    const l = await chain.listing(id);
    if (!l) throw new ApiError(404, 'not_found', 'Publicación inexistente');
    return l;
  }
  const notModerator = () => new ApiError(403, 'not_moderator', 'Sólo un moderador puede hacer esto');

  async function report(req: Request, id: number) {
    // La huella del denunciante es un HMAC: sin clave no se puede guardar de forma que luego quede sin identidad.
    const { fingerprint } = deps;
    if (!fingerprint) throw new ApiError(503, 'private_channel_unavailable', 'Las denuncias no están configuradas');
    const { address, body, commit } = await authorize(req, 'report.submit', id, MAX_BYTES);
    const input = parseJson(reportBody, body);
    const listing = await listingOrThrow(id);
    if (same(listing.seller, address)) throw new ApiError(403, 'self_review', 'No puedes denunciar tu propia publicación');
    await commit();
    if (!(await store.addReport(scope, { listingId: id, reporter: address, ...input, createdAt: now() }, fingerprint(address)))) {
      throw new ApiError(409, 'already_reported', 'Ya denunciaste esta publicación');
    }
    return json({ ok: true }, { status: 201 });
  }

  async function queue(req: Request) {
    const { address, commit } = await authorize(req, 'moderation.queue', 0);
    if (!(await chain.hasRole('moderator', address)) && !(await chain.hasRole('admin', address))) throw notModerator();
    await commit();
    const [reports, appeals, state] = await Promise.all([store.reports(scope), store.appeals(scope), moderationState(store, scope)]);
    const items = Object.values(indexer.state.listings)
      .map((l) => {
        const m = moderationOf(l, state);
        const mine = reports.filter((r) => r.listingId === l.id);
        // Sólo denuncias posteriores a la última decisión: las anteriores ya se atendieron.
        const pending = mine.filter((r) => r.createdAt > (state.decisions.get(l.id)?.createdAt ?? -1));
        const appeal = appeals.find((a) => a.listingId === l.id && !a.resolved);
        return {
          listingId: l.id,
          status: m.status,
          reports: pending.length,
          categories: [...new Set(pending.map((r) => r.category))],
          details: pending.map((r) => ({ category: r.category, text: r.text, createdAt: r.createdAt })),
          terms: m.terms,
          appeal: appeal ? { text: appeal.text, decisionId: appeal.decisionId } : null,
        };
      })
      .filter((i) => i.appeal || i.status === 'in_review' || i.reports > 0)
      .sort((a, b) => Number(!!b.appeal) - Number(!!a.appeal) || b.reports - a.reports || a.listingId - b.listingId);
    return json({ items });
  }

  async function decide(req: Request, id: number) {
    const { address, body, commit } = await authorize(req, 'moderation.decide', id, MAX_BYTES);
    const input = parseJson(decisionBody, body);
    if (!(await chain.hasRole('moderator', address))) throw notModerator();
    const listing = await listingOrThrow(id);
    if (same(listing.seller, address)) throw new ApiError(403, 'self_review', 'No puedes moderar tu propia publicación');
    await commit();
    if (!same(listing.metadataHash, input.metadataHash)) throw new ApiError(409, 'metadata_changed', 'La publicación cambió: vuelve a revisarla');
    const decisionId = await store.addDecision(scope, { listingId: id, kind: 'decision', appealOf: null, moderator: address, createdAt: now(), ...input });
    return json({ ok: true, decisionId }, { status: 201 });
  }

  /** Decisión vigente que oculta la publicación, o `undefined`. */
  const hiding = async (id: number): Promise<Decision | undefined> => {
    const d = (await moderationState(store, scope)).decisions.get(id);
    return d?.action === 'hide' ? d : undefined;
  };

  async function appeal(req: Request, id: number) {
    const { address, body, commit } = await authorize(req, 'moderation.appeal', id, MAX_BYTES);
    const input = parseJson(appealBody, body);
    const listing = await listingOrThrow(id);
    if (!same(listing.seller, address)) throw new ApiError(403, 'not_seller', 'Sólo el vendedor puede apelar');
    await commit();
    const d = await hiding(id);
    if (!d) throw new ApiError(409, 'not_hidden', 'La publicación no está oculta');
    if (d.kind === 'appeal' || !(await store.addAppeal(scope, { decisionId: d.id, listingId: id, author: address, text: input.text, resolved: false, createdAt: now() }))) {
      throw new ApiError(409, 'already_appealed', 'Esta decisión ya se apeló');
    }
    return json({ ok: true }, { status: 201 });
  }

  async function resolve(req: Request, id: number) {
    const { address, body, commit } = await authorize(req, 'moderation.resolve', id, MAX_BYTES);
    const input = parseJson(resolveBody, body);
    if (!(await chain.hasRole('moderator', address)) && !(await chain.hasRole('admin', address))) throw notModerator();
    const listing = await listingOrThrow(id);
    if (same(listing.seller, address)) throw new ApiError(403, 'self_review', 'No puedes resolver sobre tu publicación');
    const open = (await store.appeals(scope)).find((a) => a.listingId === id && !a.resolved);
    if (!open) throw new ApiError(409, 'no_open_appeal', 'No hay una apelación abierta');
    const original = (await store.decisions(scope)).find((d) => d.id === open.decisionId);
    if (original && same(original.moderator, address)) throw new ApiError(403, 'same_reviewer', 'La apelación la resuelve otra cuenta');
    await commit();
    if (!same(listing.metadataHash, input.metadataHash)) throw new ApiError(409, 'metadata_changed', 'La publicación cambió: vuelve a revisarla');
    await store.addDecision(scope, { listingId: id, kind: 'appeal', appealOf: open.decisionId, moderator: address, createdAt: now(), ...input, category: input.category ?? original?.category ?? 'other' });
    await store.resolveAppeal(scope, open.decisionId);
    return json({ ok: true }, { status: 201 });
  }

  async function log(params: Record<string, string>) {
    const { limit } = logQuery.parse(params);
    const items = (await store.decisions(scope))
      .slice(0, limit)
      .map(({ listingId, kind, action, category, reason, moderator, createdAt }) => ({ listingId, kind, action, category, reason, moderator, createdAt }));
    const suspended = Object.values(indexer.state.merchants)
      .filter((m) => m.status === 'suspended')
      .map((m) => ({ address: m.address, reasonURI: m.suspensionReasonURI ?? null }));
    return json({ items, suspended }, {}, 'public, max-age=5');
  }

  return async function handle(req: Request, path: string, params: Record<string, string>): Promise<Response | null> {
    const post = req.method === 'POST';
    if (path === '/v1/compraventa/rules' && req.method === 'GET') return json(PUBLIC_RULES, {}, 'public, max-age=300');
    if (path === '/v1/moderation/log' && req.method === 'GET') return log(params);
    if (path === '/v1/moderation/queue' && post) return queue(req);
    const m = /^\/v1\/moderation\/listings\/(\d{1,9})(\/reports|\/appeal|\/appeal\/resolve)?$/.exec(path);
    if (!m || !post) return null;
    const id = Number(m[1]);
    if (m[2] === '/reports') return report(req, id);
    if (m[2] === '/appeal') return appeal(req, id);
    if (m[2] === '/appeal/resolve') return resolve(req, id);
    return decide(req, id);
  };
}
