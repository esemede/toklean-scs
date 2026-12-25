/**
 * Despliegue completo de ToKlean en una testnet (Sepolia) con cuentas por rol, midiendo el gas de cada contrato.
 * Reutiliza los 4 NFT de impacto ya desplegados (TreeNFT, RecyclingIdeaNFT, RecyclingBatchNFT, CleanupActionNFT:
 * pesan >10 KB y ya no caben en Sepolia) y despliega de cero el resto: economía, marketplace, pasaporte v2,
 * factores de energía y producto vivo.
 *
 *   tsx scripts/deploy-testnet.ts plan     # mide el gas de cada contrato en la red real (no gasta nada)
 *   tsx scripts/deploy-testnet.ts deploy   # despliega, cablea roles, financia cuentas y cede el admin
 *   tsx scripts/deploy-testnet.ts verify   # lee la cadena y comprueba direcciones, cableado y roles
 *
 * Fase comunitaria (RuleBook + ImpactLedger, sobre el despliegue anterior):
 *   tsx scripts/deploy-testnet.ts plan-community | deploy-community | verify-community
 *
 * NFT como producto (ProductImpact + ProductNFT, sobre el marketplace desplegado; ver docs/NFT-PRODUCTO.md):
 *   tsx scripts/deploy-testnet.ts plan-nft | deploy-nft | verify-nft
 *
 * Variables: ACCOUNTS_FILE (JSON { nombre: { address, privateKey } }, fuera del repositorio), RPC_URL,
 * ADMIN_ADDRESS (admin final; por defecto el de deployments), DEPLOYMENTS_FILE (lectura), OUT_FILE (escritura),
 * IMPERSONATE_ADMIN=1 (sólo fork local: ejecuta con anvil las acciones que debe firmar el admin).
 * Las claves nunca se imprimen ni se escriben en ningún archivo del repositorio.
 */
import { execSync } from 'node:child_process';
import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  createPublicClient,
  createWalletClient,
  encodeDeployData,
  getAddress,
  getContractAddress,
  http,
  keccak256,
  parseEther,
  toBytes,
  toFunctionSelector,
  type Abi,
  type Address,
  type Hex,
} from 'viem';
import { privateKeyToAccount } from 'viem/accounts';
import { sepolia } from 'viem/chains';

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const GAS_CAP = 16_777_216n; // EIP-7825: tope de gas por transacción
const DEFAULT_ADMIN = `0x${'00'.repeat(32)}` as Hex;
const role = (name: string): Hex => keccak256(toBytes(name));
const R = {
  PAUSER: role('PAUSER_ROLE'),
  PARAMETERS: role('PARAMETERS_ROLE'),
  MINTER: role('MINTER_ROLE'),
  COMPLIANCE: role('COMPLIANCE_ROLE'),
  GUARDIAN: role('GUARDIAN_ROLE'),
  MERCHANT_ADMIN: role('MERCHANT_ADMIN_ROLE'),
  MARKETPLACE: role('MARKETPLACE_ROLE'),
  ARBITER: role('ARBITER_ROLE'),
  MANUFACTURER: role('MANUFACTURER_ROLE'),
  VERIFIER: role('VERIFIER_ROLE'),
  COLLECTOR: role('COLLECTOR_ROLE'),
  COLLECTION_CENTER: role('COLLECTION_CENTER_ROLE'),
  RECYCLER: role('RECYCLER_ROLE'),
  CONSUMER: role('CONSUMER_ROLE'),
};

const mode = process.argv[2] ?? 'plan';
const rpcUrl = process.env.RPC_URL ?? 'https://ethereum-sepolia-rpc.publicnode.com';
const depPath = process.env.DEPLOYMENTS_FILE ?? join(root, 'deployments', '11155111.json');
const outPath = process.env.OUT_FILE ?? depPath;
const accountsPath = process.env.ACCOUNTS_FILE;
const log = (m: string) => console.log(`[deploy] ${m}`);
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

type Accounts = Record<string, { address: Address; privateKey: Hex }>;
const accounts: Accounts = accountsPath ? JSON.parse(readFileSync(accountsPath, 'utf8')) : {};
const dep = JSON.parse(readFileSync(depPath, 'utf8')) as Record<string, string | number>;
const admin = getAddress((process.env.ADMIN_ADDRESS ?? (dep.admin as string)) as string);

const pub = createPublicClient({ chain: sepolia, transport: http(rpcUrl, { retryCount: 4, retryDelay: 800 }) });

function artifact(name: string): { abi: Abi; bytecode: Hex } {
  const j = JSON.parse(readFileSync(join(root, 'out', `${name}.sol`, `${name}.json`), 'utf8'));
  return { abi: j.abi as Abi, bytecode: j.bytecode.object as Hex };
}

/** Reintenta una lectura/estimación: el RPC público reparte las peticiones y a veces un nodo va un bloque atrás. */
async function retry<T>(label: string, fn: () => Promise<T>, tries = 10): Promise<T> {
  let last: unknown;
  for (let i = 0; i < tries; i++) {
    try {
      return await fn();
    } catch (e) {
      last = e;
      await sleep(1500);
    }
  }
  throw new Error(`${label}: ${(last as Error).message?.split('\n')[0]}`);
}

// ---------------------------------------------------------------------- plan de contratos

const E18 = 10n ** 18n;
interface Spec {
  key: string;
  name: string;
  args: (a: Record<string, Address>) => unknown[];
}
const IMAGE_BASE = process.env.IMAGE_BASE_URI ?? 'ipfs://';
const specs = (deployer: Address): Spec[] => [
  { key: 'ToKleanToken', name: 'ToKleanToken', args: () => [deployer, 1_000_000_000n * E18] },
  { key: 'ToKleanStaking', name: 'ToKleanStaking', args: (a) => [a.ToKleanToken, deployer, 1250] },
  {
    key: 'ToKleanGovernance',
    name: 'ToKleanGovernance',
    args: (a) => [
      a.ToKleanStaking,
      deployer,
      { votingDelay: 86_400, votingPeriod: 5 * 86_400, timelockDelay: 2 * 86_400, quorumBps: 400, proposalThreshold: 100n * E18 },
    ],
  },
  { key: 'TokenFaucet', name: 'TokenFaucet', args: (a) => [a.ToKleanToken, deployer] },
  { key: 'EnergyFactors', name: 'EnergyFactors', args: () => [deployer] },
  {
    key: 'CircularProductNFT',
    name: 'CircularProductNFT',
    args: (a) => [
      deployer,
      IMAGE_BASE,
      dep.RecyclingBatchNFT,
      dep.RecyclingIdeaNFT,
      a.EnergyFactors,
      { minRecycledContentBps: 3000, minRenewableEnergyBps: 5000, maxCo2eGramsPerKg: 2000n },
    ],
  },
  { key: 'LivingProduct', name: 'LivingProduct', args: (a) => [a.CircularProductNFT] },
  { key: 'ToKleanMerchantRegistry', name: 'ToKleanMerchantRegistry', args: () => [deployer] },
  { key: 'ToKleanCatalog', name: 'ToKleanCatalog', args: (a) => [a.CircularProductNFT, a.ToKleanMerchantRegistry, deployer] },
  {
    key: 'ToKleanMarketplace',
    name: 'ToKleanMarketplace',
    args: (a) => [a.ToKleanToken, a.ToKleanCatalog, a.ToKleanMerchantRegistry, deployer, admin, 200, 1000],
  },
];

/** Direcciones de relleno (válidas y distintas de cero) para medir el gas antes de desplegar nada. */
const placeholder = (): Record<string, Address> => {
  const p = dep.CircularProductNFT as Address;
  return Object.fromEntries(
    ['ToKleanToken', 'ToKleanStaking', 'ToKleanGovernance', 'TokenFaucet', 'EnergyFactors', 'CircularProductNFT', 'LivingProduct', 'ToKleanMerchantRegistry', 'ToKleanCatalog', 'ToKleanMarketplace'].map((k) => [k, p]),
  );
};

async function plan() {
  const from = (accounts.deployer?.address ?? admin) as Address;
  let ok = true;
  for (const s of specs(from)) {
    const { abi, bytecode } = artifact(s.name);
    const data = encodeDeployData({ abi, bytecode, args: s.args(placeholder()) as never });
    const est = await retry(`estimateGas ${s.name}`, () => pub.estimateGas({ account: from, data }));
    const fits = est < GAS_CAP;
    ok &&= fits;
    log(`${s.name.padEnd(24)} ${String(est).padStart(10)} gas  ${fits ? `cabe (margen ${GAS_CAP - est})` : 'NO CABE'}`);
  }
  if (!ok) process.exit(1);
}

// ---------------------------------------------------------------------- despliegue

const ops = ['comite', 'arbitro', 'fabricante', 'auditor', 'recolector', 'centro', 'reciclador', 'keeper'];

async function deploy() {
  const dpl = accounts.deployer;
  if (!dpl) throw new Error('Falta la cuenta "deployer" en ACCOUNTS_FILE');
  const account = privateKeyToAccount(dpl.privateKey);
  const wallet = createWalletClient({ account, chain: sepolia, transport: http(rpcUrl, { retryCount: 4, retryDelay: 800 }) });
  const bal = await retry('balance', () => pub.getBalance({ address: account.address }));
  log(`deployer ${account.address} saldo ${Number(bal) / 1e18} ETH · admin final ${admin}`);
  let nonce = await retry('nonce', () => pub.getTransactionCount({ address: account.address, blockTag: 'pending' }));

  const send = async (label: string, run: (n: number) => Promise<Hex>) => {
    const hash = await run(nonce++);
    const rcpt = await pub.waitForTransactionReceipt({ hash, timeout: 180_000 });
    if (rcpt.status !== 'success') throw new Error(`${label}: la transacción revirtió (${hash})`);
    log(`${label} ✓ ${hash.slice(0, 12)}… gas ${rcpt.gasUsed}`);
    return rcpt;
  };

  const startBlock = Number(await retry('block', () => pub.getBlockNumber()));
  const addr: Record<string, Address> = {};
  const abis: Record<string, Abi> = {};
  for (const s of specs(account.address)) {
    const { abi, bytecode } = artifact(s.name);
    abis[s.key] = abi;
    const args = s.args(addr);
      const data = encodeDeployData({ abi, bytecode, args: args as never });
    const est = await retry(`estimateGas ${s.name}`, () => pub.estimateGas({ account: account.address, data }));
    if (est >= GAS_CAP) throw new Error(`${s.name} necesita ${est} de gas y el tope es ${GAS_CAP}: no se despliega`);
    const gas = est + est / 100n > GAS_CAP ? GAS_CAP : est + est / 100n;
    const rcpt = await send(`deploy ${s.key}`, (n) => wallet.deployContract({ abi, bytecode, args: args as never, gas, nonce: n }));
    addr[s.key] = getAddress(rcpt.contractAddress!);
    log(`  ${s.key} = ${addr[s.key]}`);
  }

  const call = async (label: string, key: string | Address, fn: string, args: unknown[], abiOverride?: Abi) => {
    const address = (addr[key] ?? key) as Address;
    const abi = abiOverride ?? abis[key];
    if (!abi) throw new Error(`sin ABI para ${key}`);
    const gas = await retry(`estimate ${label}`, () => pub.estimateContractGas({ address, abi, functionName: fn, args, account: account.address } as never));
    return send(label, (n) => wallet.writeContract({ address, abi, functionName: fn, args, gas: gas + gas / 5n, nonce: n } as never));
  };
  const grant = (key: string, r: Hex, who: Address, label: string) => call(`grant ${label}`, key, 'grantRole', [r, who]);

  // --- cableado entre contratos
  await grant('ToKleanToken', R.MINTER, addr.ToKleanStaking!, 'MINTER→staking');
  await grant('ToKleanToken', R.MINTER, addr.TokenFaucet!, 'MINTER→faucet');
  await grant('ToKleanToken', R.MINTER, addr.ToKleanMarketplace!, 'MINTER→marketplace');
  await grant('ToKleanStaking', R.PARAMETERS, addr.ToKleanGovernance!, 'PARAMETERS→gobernanza');
  await grant('ToKleanMerchantRegistry', R.MARKETPLACE, addr.ToKleanMarketplace!, 'MARKETPLACE→marketplace');
  await call('catalog.setMarketplace', 'ToKleanCatalog', 'setMarketplace', [addr.ToKleanMarketplace]);
  await call('catalog.setLiving', 'ToKleanCatalog', 'setLiving', [addr.LivingProduct]);

  // --- cuentas operativas (cada agente solo recibe su rol operativo)
  const need = (n: string) => {
    if (!accounts[n]) throw new Error(`Falta la cuenta "${n}"`);
    return accounts[n]!.address;
  };
  await grant('ToKleanMerchantRegistry', R.MERCHANT_ADMIN, need('comite'), 'MERCHANT_ADMIN→comite');
  await grant('ToKleanMarketplace', R.ARBITER, need('arbitro'), 'ARBITER→arbitro');
  await grant('ToKleanGovernance', R.COMPLIANCE, need('comite'), 'COMPLIANCE→comite');
  await grant('ToKleanGovernance', R.GUARDIAN, admin, 'GUARDIAN→admin');
  await grant('CircularProductNFT', R.MANUFACTURER, need('fabricante'), 'MANUFACTURER→fabricante');
  await grant('CircularProductNFT', R.VERIFIER, need('auditor'), 'VERIFIER→auditor');

  // --- gas para las cuentas operativas
  const fund = parseEther(process.env.OPS_FUND_ETH ?? '0.004');
  for (const n of ops) {
    await send(`fund ${n}`, (nn) => wallet.sendTransaction({ to: need(n), value: fund, nonce: nn }));
  }

  // --- el admin final recibe todo y el deployer renuncia
  const owned: [string, Hex[]][] = [
    ['ToKleanToken', [DEFAULT_ADMIN, R.PAUSER]],
    ['ToKleanStaking', [DEFAULT_ADMIN, R.PAUSER, R.PARAMETERS]],
    ['ToKleanGovernance', [DEFAULT_ADMIN]],
    ['TokenFaucet', [DEFAULT_ADMIN]],
    ['EnergyFactors', [DEFAULT_ADMIN]],
    ['CircularProductNFT', [DEFAULT_ADMIN, R.PAUSER]],
    ['ToKleanMerchantRegistry', [DEFAULT_ADMIN, R.MERCHANT_ADMIN]],
    ['ToKleanCatalog', [DEFAULT_ADMIN, R.PAUSER, R.PARAMETERS]],
    ['ToKleanMarketplace', [DEFAULT_ADMIN, R.PARAMETERS, R.ARBITER]],
  ];
  for (const [key, roles] of owned) {
    // Primero se concede todo al admin y sólo después se renuncia (si no, se pierde el poder de conceder).
    for (const r of roles) {
      if (r === R.MERCHANT_ADMIN || r === R.ARBITER) continue; // esos roles operativos los tienen las cuentas de los agentes
      await call(`handover ${key} +admin`, key, 'grantRole', [r, admin]);
    }
  }
  for (const [key, roles] of owned) {
    for (const r of [...roles].reverse()) {
      await call(`handover ${key} −deployer`, key, 'renounceRole', [r, account.address]);
    }
  }

  // --- archivos de salida (sin secretos)
  const next = {
    ...dep,
    ...addr,
    economyStartBlock: startBlock,
    marketplaceStartBlock: startBlock,
    productV2StartBlock: startBlock,
  };
  writeFileSync(outPath, JSON.stringify(next, null, 2) + '\n');
  const publicAccounts = Object.fromEntries([...ops, 'deployer'].map((n) => [n, accounts[n]?.address]));
  writeFileSync(outPath.replace(/\.json$/, '.accounts.json'), JSON.stringify({ admin, ...publicAccounts }, null, 2) + '\n');
  await adminActions(addr);
  log(`listo. Direcciones en ${outPath}`);
}

/** Acciones que sólo puede firmar el admin de los lotes (los NFT reutilizados): se listan o, en un fork, se ejecutan. */
async function adminActions(addr: Record<string, Address>) {
  const batches = dep.RecyclingBatchNFT as Address;
  const { abi } = artifact('RecyclingBatchNFT');
  const todo: { label: string; role: Hex; to: Address }[] = [
    { label: 'CONSUMER_ROLE → pasaporte v2', role: R.CONSUMER, to: addr.CircularProductNFT! },
    { label: 'COLLECTOR_ROLE → recolector', role: R.COLLECTOR, to: accounts.recolector!.address },
    { label: 'COLLECTION_CENTER_ROLE → centro', role: R.COLLECTION_CENTER, to: accounts.centro!.address },
    { label: 'RECYCLER_ROLE → reciclador', role: R.RECYCLER, to: accounts.reciclador!.address },
    { label: 'MANUFACTURER_ROLE → fabricante', role: R.MANUFACTURER, to: accounts.fabricante!.address },
    { label: 'VERIFIER_ROLE → auditor', role: R.VERIFIER, to: accounts.auditor!.address },
  ];
  if (process.env.IMPERSONATE_ADMIN === '1') {
    const w = createWalletClient({ account: admin, chain: sepolia, transport: http(rpcUrl) });
    for (const t of todo) {
      const hash = await w.writeContract({ address: batches, abi, functionName: 'grantRole', args: [t.role, t.to] });
      await pub.waitForTransactionReceipt({ hash });
      log(`(fork) admin: ${t.label} ✓`);
    }
    return;
  }
  const lines = [
    '# Acciones pendientes para el admin de los lotes',
    '',
    `Contrato \`RecyclingBatchNFT\` ${batches} (Sepolia). Desde la cuenta admin ${admin}, en Etherscan → Contract → Write as Proxy/Contract → \`grantRole(role, account)\`:`,
    '',
    ...todo.map((t, i) => `${i + 1}. ${t.label}\n   - role: \`${t.role}\`\n   - account: \`${t.to}\``),
    '',
  ];
  writeFileSync(outPath.replace(/\.json$/, '.admin-actions.md'), lines.join('\n'));
  log(`acciones del admin (6 transacciones) en ${outPath.replace(/\.json$/, '.admin-actions.md')}`);
}

// ---------------------------------------------------------------------- verificación

async function verify() {
  const d = JSON.parse(readFileSync(outPath, 'utf8')) as Record<string, string>;
  const acc = JSON.parse(readFileSync(outPath.replace(/\.json$/, '.accounts.json'), 'utf8')) as Record<string, Address>;
  let bad = 0;
  const check = (label: string, ok: boolean) => {
    if (!ok) bad++;
    log(`${ok ? '✓' : '✗'} ${label}`);
  };
  const read = <T>(key: string, fn: string, args: unknown[] = []) =>
    retry(`${key}.${fn}`, () => pub.readContract({ address: d[key] as Address, abi: artifact(key).abi, functionName: fn, args } as never)) as Promise<T>;
  const has = (key: string, r: Hex, who: Address) => read<boolean>(key, 'hasRole', [r, who]);
  const same = (a: string, b: string) => a.toLowerCase() === b.toLowerCase();

  for (const k of ['ToKleanToken', 'ToKleanStaking', 'ToKleanGovernance', 'TokenFaucet', 'EnergyFactors', 'CircularProductNFT', 'LivingProduct', 'ToKleanMerchantRegistry', 'ToKleanCatalog', 'ToKleanMarketplace']) {
    const code = await retry(`code ${k}`, () => pub.getCode({ address: d[k] as Address }));
    check(`${k} tiene código (${((code?.length ?? 2) - 2) / 2} bytes)`, !!code && code !== '0x');
  }
  check('catalog.marketplace = marketplace', same(await read<string>('ToKleanCatalog', 'marketplace'), d.ToKleanMarketplace!));
  check('catalog.living = LivingProduct', same(await read<string>('ToKleanCatalog', 'living'), d.LivingProduct!));
  check('catalog.products = pasaporte v2', same(await read<string>('ToKleanCatalog', 'products'), d.CircularProductNFT!));
  check('pasaporte.energyFactors = EnergyFactors', same(await read<string>('CircularProductNFT', 'energyFactors'), d.EnergyFactors!));
  check('LivingProduct.passports = pasaporte v2', same(await read<string>('LivingProduct', 'passports'), d.CircularProductNFT!));
  check('marketplace.treasury = admin', same(await read<string>('ToKleanMarketplace', 'treasury'), acc.admin!));
  check('registry: marketplace tiene MARKETPLACE_ROLE', await has('ToKleanMerchantRegistry', R.MARKETPLACE, d.ToKleanMarketplace as Address));
  check('token: staking, faucet y marketplace pueden emitir', (await Promise.all([d.ToKleanStaking, d.TokenFaucet, d.ToKleanMarketplace].map((w) => has('ToKleanToken', R.MINTER, w as Address)))).every(Boolean));
  check('lotes: el pasaporte v2 tiene CONSUMER_ROLE', await retry('batch consumer', () => pub.readContract({ address: dep.RecyclingBatchNFT as Address, abi: artifact('RecyclingBatchNFT').abi, functionName: 'hasRole', args: [R.CONSUMER, d.CircularProductNFT], } as never)) as boolean);
  // admin final y deployer sin poder
  for (const k of ['ToKleanToken', 'ToKleanStaking', 'ToKleanGovernance', 'TokenFaucet', 'EnergyFactors', 'CircularProductNFT', 'ToKleanMerchantRegistry', 'ToKleanCatalog', 'ToKleanMarketplace']) {
    check(`${k}: admin ${acc.admin!.slice(0, 8)}… tiene DEFAULT_ADMIN`, await has(k, DEFAULT_ADMIN, acc.admin!));
    check(`${k}: el deployer ya no es admin`, !(await has(k, DEFAULT_ADMIN, acc.deployer!)));
  }
  // roles operativos
  check('comité = MERCHANT_ADMIN y COMPLIANCE', (await has('ToKleanMerchantRegistry', R.MERCHANT_ADMIN, acc.comite!)) && (await has('ToKleanGovernance', R.COMPLIANCE, acc.comite!)));
  check('árbitro = ARBITER', await has('ToKleanMarketplace', R.ARBITER, acc.arbitro!));
  check('fabricante = MANUFACTURER y auditor = VERIFIER (distintos)', (await has('CircularProductNFT', R.MANUFACTURER, acc.fabricante!)) && (await has('CircularProductNFT', R.VERIFIER, acc.auditor!)) && !same(acc.fabricante!, acc.auditor!));
  check('el admin NO es MERCHANT_ADMIN ni ARBITER (separación de funciones)', !(await has('ToKleanMerchantRegistry', R.MERCHANT_ADMIN, acc.admin!)) && !(await has('ToKleanMarketplace', R.ARBITER, acc.admin!)));
  if (bad) {
    log(`${bad} comprobación(es) fallida(s)`);
    process.exit(1);
  }
  log('todo coincide');
}

// ---------------------------------------------------------------------- fase comunitaria

const communityRoles = { ATTESTER: role('ATTESTER_ROLE'), CHALLENGER: role('CHALLENGER_ROLE'), GOVERNOR: role('GOVERNOR_ROLE') };

/** Hash y URI del documento de reglas de la versión 1: el texto de COMUNIDAD.md en el commit actual (provisional hasta tenerlo en IPFS). */
function rulesDoc(): { docHash: Hex; uri: string } {
  const bytes = readFileSync(join(root, 'docs', 'COMUNIDAD.md'));
  const sha = execSync('git rev-parse HEAD', { cwd: root }).toString().trim();
  return { docHash: keccak256(bytes), uri: `https://github.com/esemede/toklean-scs/blob/${sha}/docs/COMUNIDAD.md` };
}

const communitySpecs = (deployer: Address): Spec[] => {
  const { docHash, uri } = rulesDoc();
  return [
    { key: 'RuleBook', name: 'RuleBook', args: () => [deployer, docHash, uri] },
    { key: 'ImpactLedger', name: 'ImpactLedger', args: (a) => [dep.ToKleanToken, dep.CircularProductNFT, a.RuleBook, deployer] },
  ];
};

async function planCommunity() {
  const from = (accounts.deployer?.address ?? admin) as Address;
  const ph = { RuleBook: dep.CircularProductNFT as Address };
  let ok = true;
  for (const s of communitySpecs(from)) {
    const { abi, bytecode } = artifact(s.name);
    const data = encodeDeployData({ abi, bytecode, args: s.args(ph) as never });
    const est = await retry(`estimateGas ${s.name}`, () => pub.estimateGas({ account: from, data }));
    const fits = est < GAS_CAP;
    ok &&= fits;
    log(`${s.name.padEnd(14)} ${String(est).padStart(10)} gas  ${fits ? `cabe (margen ${GAS_CAP - est})` : 'NO CABE'}`);
  }
  if (!ok) process.exit(1);
}

async function deployCommunity() {
  const dpl = accounts.deployer;
  if (!dpl) throw new Error('Falta la cuenta "deployer" en ACCOUNTS_FILE');
  for (const n of ['atestador1', 'atestador2', 'impugnador']) if (!accounts[n]) throw new Error(`Falta la cuenta "${n}"`);
  if (dep.RuleBook) throw new Error('RuleBook ya figura en el archivo de despliegue: no se vuelve a desplegar');
  const account = privateKeyToAccount(dpl.privateKey);
  const wallet = createWalletClient({ account, chain: sepolia, transport: http(rpcUrl, { retryCount: 4, retryDelay: 800 }) });
  log(`deployer ${account.address} saldo ${Number(await retry('balance', () => pub.getBalance({ address: account.address }))) / 1e18} ETH · admin final ${admin}`);
  let nonce = await retry('nonce', () => pub.getTransactionCount({ address: account.address, blockTag: 'pending' }));
  const send = async (label: string, run: (n: number) => Promise<Hex>) => {
    const hash = await run(nonce++);
    const rcpt = await pub.waitForTransactionReceipt({ hash, timeout: 180_000 });
    if (rcpt.status !== 'success') throw new Error(`${label}: la transacción revirtió (${hash})`);
    log(`${label} ✓ ${hash.slice(0, 12)}… gas ${rcpt.gasUsed}`);
    return rcpt;
  };
  const startBlock = Number(await retry('block', () => pub.getBlockNumber()));
  const addr: Record<string, Address> = {};
  const abis: Record<string, Abi> = {};
  for (const sp of communitySpecs(account.address)) {
    const { abi, bytecode } = artifact(sp.name);
    abis[sp.key] = abi;
    const data = encodeDeployData({ abi, bytecode, args: sp.args(addr) as never });
    const est = await retry(`estimateGas ${sp.name}`, () => pub.estimateGas({ account: account.address, data }));
    if (est >= GAS_CAP) throw new Error(`${sp.name} necesita ${est} de gas y el tope es ${GAS_CAP}: no se despliega`);
    const gas = est + est / 100n > GAS_CAP ? GAS_CAP : est + est / 100n;
    const rcpt = await send(`deploy ${sp.key}`, (n) => wallet.deployContract({ abi, bytecode, args: sp.args(addr) as never, gas, nonce: n }));
    addr[sp.key] = getAddress(rcpt.contractAddress!);
    log(`  ${sp.key} = ${addr[sp.key]}`);
  }
  const call = async (label: string, key: string, fn: string, args: unknown[]) => {
    const address = addr[key]!;
    const abi = abis[key]!;
    const gas = await retry(`estimate ${label}`, () => pub.estimateContractGas({ address, abi, functionName: fn, args, account: account.address } as never));
    return send(label, (n) => wallet.writeContract({ address, abi, functionName: fn, args, gas: gas + gas / 5n, nonce: n } as never));
  };
  // roles operativos: atestadores e impugnador en cuentas distintas entre sí y del auditor/fabricante del pasaporte
  await call('grant ATTESTER→atestador1', 'ImpactLedger', 'grantRole', [communityRoles.ATTESTER, accounts.atestador1!.address]);
  await call('grant ATTESTER→atestador2', 'ImpactLedger', 'grantRole', [communityRoles.ATTESTER, accounts.atestador2!.address]);
  await call('grant CHALLENGER→impugnador', 'ImpactLedger', 'grantRole', [communityRoles.CHALLENGER, accounts.impugnador!.address]);
  const fund = parseEther(process.env.OPS_FUND_ETH ?? '0.004');
  for (const n of ['atestador1', 'atestador2', 'impugnador']) await send(`fund ${n}`, (nn) => wallet.sendTransaction({ to: accounts[n]!.address, value: fund, nonce: nn }));
  // el admin final recibe el control y el deployer renuncia (primero se concede todo, luego se renuncia)
  const owned: [string, Hex[]][] = [
    ['RuleBook', [DEFAULT_ADMIN, communityRoles.GOVERNOR]],
    ['ImpactLedger', [DEFAULT_ADMIN]],
  ];
  for (const [key, roles] of owned) for (const r of roles) await call(`handover ${key} +admin`, key, 'grantRole', [r, admin]);
  for (const [key, roles] of owned) for (const r of [...roles].reverse()) await call(`handover ${key} −deployer`, key, 'renounceRole', [r, account.address]);

  writeFileSync(outPath, JSON.stringify({ ...dep, ...addr, communityStartBlock: startBlock }, null, 2) + '\n');
  const accPath = outPath.replace(/\.json$/, '.accounts.json');
  const pub0 = JSON.parse(readFileSync(accPath, 'utf8'));
  writeFileSync(accPath, JSON.stringify({ ...pub0, atestador1: accounts.atestador1!.address, atestador2: accounts.atestador2!.address, impugnador: accounts.impugnador!.address }, null, 2) + '\n');
  log(`listo. Direcciones en ${outPath}. Pendiente del admin (solo si se enciende la emisión de REC): grantRole(MINTER_ROLE, ImpactLedger) en ToKleanToken.`);
}

async function verifyCommunity() {
  const d = JSON.parse(readFileSync(outPath, 'utf8')) as Record<string, string>;
  const acc = JSON.parse(readFileSync(outPath.replace(/\.json$/, '.accounts.json'), 'utf8')) as Record<string, Address>;
  let bad = 0;
  const check = (label: string, ok: boolean) => {
    if (!ok) bad++;
    log(`${ok ? '✓' : '✗'} ${label}`);
  };
  const same = (a: string, b: string) => a.toLowerCase() === b.toLowerCase();
  const read = <T>(key: string, fn: string, args: unknown[] = [], abiName = key) =>
    retry(`${key}.${fn}`, () => pub.readContract({ address: d[key] as Address, abi: artifact(abiName).abi, functionName: fn, args } as never)) as Promise<T>;
  const has = (key: string, r: Hex, who: Address) => read<boolean>(key, 'hasRole', [r, who]);
  for (const k of ['RuleBook', 'ImpactLedger']) {
    const code = await retry(`code ${k}`, () => pub.getCode({ address: d[k] as Address }));
    check(`${k} tiene código (${((code?.length ?? 2) - 2) / 2} bytes)`, !!code && code !== '0x');
  }
  check('ImpactLedger.rules = RuleBook', same(await read<string>('ImpactLedger', 'rules'), d.RuleBook!));
  check('ImpactLedger.passports = pasaporte v2', same(await read<string>('ImpactLedger', 'passports'), d.CircularProductNFT!));
  check('ImpactLedger.token = ToKleanToken', same(await read<string>('ImpactLedger', 'token'), d.ToKleanToken!));
  check('RuleBook: versión activa = 1', (await read<bigint>('RuleBook', 'activeVersion')) === 1n);
  const params = await read<{ epochRecBudget: bigint }>('RuleBook', 'paramsOf', [1n]);
  check('RuleBook v1: presupuesto de REC = 0 (emisión apagada)', BigInt(params.epochRecBudget) === 0n);
  for (const k of ['RuleBook', 'ImpactLedger']) {
    check(`${k}: admin tiene DEFAULT_ADMIN`, await has(k, DEFAULT_ADMIN, acc.admin!));
    check(`${k}: el deployer ya no es admin`, !(await has(k, DEFAULT_ADMIN, acc.deployer!)));
  }
  check('RuleBook: admin = GOVERNOR y el deployer no', (await has('RuleBook', communityRoles.GOVERNOR, acc.admin!)) && !(await has('RuleBook', communityRoles.GOVERNOR, acc.deployer!)));
  for (const n of ['atestador1', 'atestador2']) {
    check(`${n}: ATTESTER y no CHALLENGER`, (await has('ImpactLedger', communityRoles.ATTESTER, acc[n]!)) && !(await has('ImpactLedger', communityRoles.CHALLENGER, acc[n]!)));
  }
  check('impugnador: CHALLENGER y no ATTESTER', (await has('ImpactLedger', communityRoles.CHALLENGER, acc.impugnador!)) && !(await has('ImpactLedger', communityRoles.ATTESTER, acc.impugnador!)));
  const verifierRole = role('VERIFIER_ROLE');
  const passportHas = (r: Hex, who: Address) => retry('passport hasRole', () => pub.readContract({ address: d.CircularProductNFT as Address, abi: artifact('CircularProductNFT').abi, functionName: 'hasRole', args: [r, who] } as never)) as Promise<boolean>;
  check('los atestadores NO son VERIFIER del pasaporte (roles disjuntos)', !(await passportHas(verifierRole, acc.atestador1!)) && !(await passportHas(verifierRole, acc.atestador2!)));
  check('el admin NO es atestador ni impugnador', !(await has('ImpactLedger', communityRoles.ATTESTER, acc.admin!)) && !(await has('ImpactLedger', communityRoles.CHALLENGER, acc.admin!)));
  if (bad) {
    log(`${bad} comprobación(es) fallida(s)`);
    process.exit(1);
  }
  log('todo coincide');
}

// ---------------------------------------------------------------------- NFT como producto

/**
 * ProductNFT exige en su constructor que ProductImpact ya lo nombre como `nft`. ProductImpact se despliega primero con la
 * dirección calculada (nonce + 1) y ambos reciben al admin final directamente: el deployer nunca tiene un rol.
 */
const nftArgs = { impact: (nft: Address) => [dep.ToKleanMarketplace, nft, admin], nft: (impact: Address) => [dep.ToKleanMarketplace, impact, admin] };

/** Código mínimo que responde `nft()` y, a cualquier otra llamada, el marketplace: sustituye a ProductImpact al estimar. */
const impactStub = (nft: Address): Hex => {
  const ret = (a: string) => `73${a.slice(2)}5f5260205ff3`;
  const sel = toFunctionSelector('nft()').slice(2);
  return `0x5f3560e01c63${sel}14602957${ret(dep.ToKleanMarketplace as string)}5b${ret(nft)}` as Hex;
};

async function planNft() {
  const from = (accounts.deployer?.address ?? admin) as Address;
  const nonce = await retry('nonce', () => pub.getTransactionCount({ address: from }));
  const impactAt = getContractAddress({ from, nonce: BigInt(nonce) + 1_000_000n });
  const created = getContractAddress({ from, nonce: BigInt(nonce) });
  const impact = artifact('ProductImpact');
  const nft = artifact('ProductNFT');
  const est = {
    ProductImpact: await retry('estimateGas ProductImpact', () =>
      pub.estimateGas({ account: from, data: encodeDeployData({ ...impact, args: nftArgs.impact(created) as never }) })),
    ProductNFT: await retry('estimateGas ProductNFT', () =>
      pub.estimateGas({
        account: from,
        data: encodeDeployData({ ...nft, args: nftArgs.nft(impactAt) as never }),
        stateOverride: [{ address: impactAt, code: impactStub(created) }],
      })),
  };
  let ok = true;
  for (const [name, gas] of Object.entries(est)) {
    const fits = gas < GAS_CAP;
    ok &&= fits;
    log(`${name.padEnd(14)} ${String(gas).padStart(10)} gas  ${fits ? `cabe (margen ${GAS_CAP - gas})` : 'NO CABE'}`);
  }
  if (!ok) process.exit(1);
}

async function deployNft() {
  const dpl = accounts.deployer;
  if (!dpl) throw new Error('Falta la cuenta "deployer" en ACCOUNTS_FILE');
  if (dep.ProductNFT) throw new Error('ProductNFT ya figura en el archivo de despliegue: no se vuelve a desplegar');
  await planNft(); // aborta antes de gastar si alguno no cabe
  const account = privateKeyToAccount(dpl.privateKey);
  const wallet = createWalletClient({ account, chain: sepolia, transport: http(rpcUrl, { retryCount: 4, retryDelay: 800 }) });
  log(`deployer ${account.address} saldo ${Number(await retry('balance', () => pub.getBalance({ address: account.address }))) / 1e18} ETH · admin ${admin}`);
  const nonce = await retry('nonce', () => pub.getTransactionCount({ address: account.address, blockTag: 'pending' }));
  const startBlock = Number(await retry('block', () => pub.getBlockNumber()));
  const at = (n: number) => getContractAddress({ from: account.address, nonce: BigInt(n) });

  const create = async (name: string, args: unknown[], n: number) => {
    const { abi, bytecode } = artifact(name);
    const data = encodeDeployData({ abi, bytecode, args: args as never });
    const est = await retry(`estimateGas ${name}`, () => pub.estimateGas({ account: account.address, data }));
    if (est >= GAS_CAP) throw new Error(`${name} necesita ${est} de gas y el tope es ${GAS_CAP}: no se despliega`);
    const gas = est + est / 100n > GAS_CAP ? GAS_CAP : est + est / 100n;
    const hash = await wallet.deployContract({ abi, bytecode, args: args as never, gas, nonce: n });
    const rcpt = await pub.waitForTransactionReceipt({ hash, timeout: 180_000 });
    if (rcpt.status !== 'success') throw new Error(`deploy ${name}: la transacción revirtió (${hash})`);
    const address = getAddress(rcpt.contractAddress!);
    if (address !== at(n)) throw new Error(`${name} quedó en ${address} y se esperaba ${at(n)}`);
    log(`deploy ${name} ✓ ${address} gas ${rcpt.gasUsed} (${hash})`);
    return address;
  };
  const ProductImpact = await create('ProductImpact', nftArgs.impact(at(nonce + 1)), nonce);
  const ProductNFT = await create('ProductNFT', nftArgs.nft(ProductImpact), nonce + 1);
  writeFileSync(outPath, JSON.stringify({ ...dep, ProductImpact, ProductNFT, productNftStartBlock: startBlock }, null, 2) + '\n');
  log(`listo. Direcciones en ${outPath}. No requiere permisos en otros contratos; para pagar recompensas, transfiere REC o TKLN a ProductNFT.`);
}

async function verifyNft() {
  const d = JSON.parse(readFileSync(outPath, 'utf8')) as Record<string, string>;
  if (!d.ProductNFT || !d.ProductImpact) throw new Error('ProductNFT/ProductImpact no figuran en el archivo de despliegue');
  const deployer = (JSON.parse(readFileSync(depPath.replace(/\.json$/, '.accounts.json'), 'utf8')) as Record<string, Address>).deployer!;
  let bad = 0;
  const check = (label: string, ok: boolean) => {
    if (!ok) bad++;
    log(`${ok ? '✓' : '✗'} ${label}`);
  };
  const read = <T>(key: string, fn: string, args: unknown[] = []) =>
    retry(`${key}.${fn}`, () => pub.readContract({ address: d[key] as Address, abi: artifact(key).abi, functionName: fn, args } as never)) as Promise<T>;
  const points = async (key: string, fn: string, target: string) =>
    check(`${key}.${fn} = ${target}`, (await read<string>(key, fn)).toLowerCase() === d[target]!.toLowerCase());

  for (const k of ['ProductImpact', 'ProductNFT']) {
    const code = await retry(`code ${k}`, () => pub.getCode({ address: d[k] as Address }));
    check(`${k} tiene código (${((code?.length ?? 2) - 2) / 2} bytes)`, !!code && code !== '0x');
    check(`${k}: admin tiene DEFAULT_ADMIN`, await read<boolean>(k, 'hasRole', [DEFAULT_ADMIN, admin]));
    check(`${k}: el deployer no es admin`, !(await read<boolean>(k, 'hasRole', [DEFAULT_ADMIN, deployer])));
  }
  await points('ProductNFT', 'marketplace', 'ToKleanMarketplace');
  await points('ProductNFT', 'token', 'ToKleanToken');
  await points('ProductNFT', 'impact', 'ProductImpact');
  await points('ProductImpact', 'nft', 'ProductNFT');
  await points('ProductImpact', 'marketplace', 'ToKleanMarketplace');
  await points('ProductImpact', 'catalog', 'ToKleanCatalog');
  await points('ProductImpact', 'registry', 'ToKleanMerchantRegistry');
  await points('ProductImpact', 'passports', 'CircularProductNFT');
  await points('ProductImpact', 'batches', 'RecyclingBatchNFT');
  await points('ProductImpact', 'ideas', 'RecyclingIdeaNFT');
  check('ProductNFT: admin tiene PAUSER', await read<boolean>('ProductNFT', 'hasRole', [R.PAUSER, admin]));
  check('ProductNFT: el deployer no es PAUSER', !(await read<boolean>('ProductNFT', 'hasRole', [R.PAUSER, deployer])));
  check('ProductNFT no está en pausa', !(await read<boolean>('ProductNFT', 'paused')));
  const share = Number(await read<number>('ProductNFT', 'rewardShareBps'));
  check(`recompensa = ${share} bps de la comisión (≤ 5000)`, share <= 5000);
  for (const [id, name] of [[1n, 'TKLN'], [2n, 'REC']] as const) {
    const bal = await read<bigint>('ToKleanToken', 'balanceOf', [d.ProductNFT, id]);
    log(`  fondo de recompensas ${name}: ${Number(bal) / 1e18}`);
  }
  if (bad) {
    log(`${bad} comprobación(es) fallida(s)`);
    process.exit(1);
  }
  log('todo coincide');
}

const run = { 'plan-nft': planNft, 'deploy-nft': deployNft, 'verify-nft': verifyNft, plan, deploy, verify, 'plan-community': planCommunity, 'deploy-community': deployCommunity, 'verify-community': verifyCommunity }[mode as 'plan'];
if (!run) throw new Error('uso: tsx scripts/deploy-testnet.ts plan|deploy|verify|plan-community|deploy-community|verify-community|plan-nft|deploy-nft|verify-nft');
run().catch((e) => {
  console.error(`[deploy] ERROR: ${e instanceof Error ? e.message : String(e)}`);
  process.exit(1);
});
