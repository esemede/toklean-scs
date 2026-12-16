/**
 * Comprueba que wrangler.toml coincide con deployments/<chainId>.json y que src/generated/abis.ts está completo y,
 * si existe `../out` (forge build), idéntico a los artefactos. Sin red ni credenciales: sirve en CI y en local.
 *
 *   pnpm check:alignment [chainId]     # por defecto 11155111
 */
import { existsSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { checkAlignment } from './alignment-lib.ts';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const chainId = process.argv[2] ?? '11155111';
const errors: string[] = [];

const toml = readFileSync(join(root, 'wrangler.toml'), 'utf8');
const dep = JSON.parse(readFileSync(join(root, '..', 'deployments', `${chainId}.json`), 'utf8'));
const report = checkAlignment(toml, dep);
errors.push(...report.errors);
for (const w of report.warnings) console.warn(`aviso: ${w}`);

// ABIs: la lista sale de gen-abis.mjs; cada una debe estar exportada y, con `out/`, ser igual al artefacto.
const gen = readFileSync(join(root, 'scripts', 'gen-abis.mjs'), 'utf8');
const names = [...(/CONTRACTS = \[([^\]]*)\]/.exec(gen)?.[1] ?? '').matchAll(/'([A-Za-z0-9]+)'/g)].map((m) => m[1] as string);
if (names.length === 0) errors.push('no pude leer la lista CONTRACTS de gen-abis.mjs');
const abis = (await import('../src/generated/abis.ts')) as Record<string, unknown>;
for (const name of names) {
  const constName = `${name.charAt(0).toLowerCase()}${name.slice(1)}Abi`;
  if (!abis[constName]) {
    errors.push(`src/generated/abis.ts no exporta ${constName}: ejecuta forge build y pnpm abis`);
    continue;
  }
  const artifact = join(root, '..', 'out', `${name}.sol`, `${name}.json`);
  if (existsSync(artifact)) {
    const fresh = JSON.parse(readFileSync(artifact, 'utf8')).abi;
    if (JSON.stringify(fresh) !== JSON.stringify(abis[constName])) errors.push(`${constName} está desactualizado respecto a out/: ejecuta pnpm abis`);
  }
}
if (!existsSync(join(root, '..', 'out'))) console.warn('aviso: no hay out/ (forge build); no se comparó el contenido de los ABIs, sólo que existan');

if (errors.length) {
  console.error(`[alignment] ${errors.length} problema(s):\n - ${errors.join('\n - ')}`);
  process.exit(1);
}
console.log(`[alignment] OK: wrangler.toml == deployments/${chainId}.json; ABIs (${names.length}) presentes`);
