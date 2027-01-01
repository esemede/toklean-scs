/** Datos FICTICIOS que genera el sistema: el usuario nunca escribe una dirección ni una cuenta bancaria. */
import { keccak256, toBytes } from 'viem';
import { canonicalize } from '../metadata/schema.ts';

const FIRST = ['Alerce', 'Boldo', 'Copihue', 'Quillay', 'Maitén', 'Peumo', 'Lenga', 'Coihue', 'Arrayán', 'Canelo'];
const LAST = ['Ficticio', 'Prueba', 'Ejemplo', 'Simulado', 'Demo'];
const BANKS = ['Banco Simulado del Sur', 'Banco de Prueba', 'Cooperativa Ficticia'];
const STREETS = ['Pasaje Inventado', 'Avenida Ficticia', 'Calle de Prueba', 'Camino Simulado'];
const CITIES = [
  ['Villa Ejemplo', 'Región Ficticia'],
  ['Puerto Demo', 'Región de Prueba'],
  ['Ciudad Simulada', 'Región Inventada'],
];

/** Bytes pseudoaleatorios a partir de una semilla. */
const pick = (seed: string) => {
  const h = toBytes(keccak256(toBytes(seed)));
  let i = 0;
  const byte = () => h[i++ % h.length]!;
  return {
    from: <T>(list: T[]) => list[byte() % list.length]!,
    digits: (n: number) => Array.from({ length: n }, () => byte() % 10).join(''),
  };
};

export function fakeAccount(address: string) {
  const r = pick(`toklean.sim.account:${address.toLowerCase()}`);
  return { holder: `${r.from(FIRST)} ${r.from(LAST)} (SIMULADO)`, bank: r.from(BANKS), account: `SIM-${r.digits(10)}` };
}

/**
 * Cadena JSON exacta que se cifra y sobre la que se calcula el compromiso. Lleva red, contrato y vendedor: un
 * compromiso copiado de otra oferta, red o contrato se nota al comparar esos campos con la cadena.
 */
export const payoutData = (chainId: number, contract: string, seller: string) =>
  canonicalize({ simulated: true, chainId, contract: contract.toLowerCase(), seller: seller.toLowerCase(), ...fakeAccount(seller) });

export function fakeDelivery(seed: string) {
  const r = pick(`toklean.sim.delivery:${seed}`);
  const [city, region] = r.from(CITIES);
  return {
    simulated: true,
    name: `${r.from(FIRST)} ${r.from(LAST)} (SIMULADO)`,
    street: `${r.from(STREETS)} ${r.digits(3)}`,
    city: city!,
    region: region!,
    note: 'Dirección ficticia de prototipo: no enviar nada real.',
  };
}

export function fakeTracking(seed: string) {
  const r = pick(`toklean.sim.tracking:${seed}`);
  return { simulated: true, carrier: 'Courier Simulado', code: `SIM-${r.digits(12)}` };
}

const randomHex = (n: number) => `0x${Array.from(crypto.getRandomValues(new Uint8Array(n)), (b) => b.toString(16).padStart(2, '0')).join('')}` as const;
export const newSalt = () => randomHex(32);
export const newOperationNumber = () => `OP-${randomHex(8).slice(2).toUpperCase()}`;
/** compromiso = keccak256(sal ‖ utf8(datos)) (interfaz.md). */
export const commitmentOf = (salt: `0x${string}`, data: string) => keccak256(new Uint8Array([...toBytes(salt), ...new TextEncoder().encode(data)]));
