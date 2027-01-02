/**
 * Lista de artículos prohibidos (versión 1 de design.md, con los agregados de cumplimiento.md §2) y filtro de términos.
 * Una coincidencia sólo deja la publicación en revisión: no la rechaza.
 */
import { RULES_VERSION, type AnyListingMetadata } from '../metadata/schema.ts';

const item = (id: string, es: string, en: string, terms: string[]) => ({ id, es, en, terms });

const ITEMS = [
  item('weapons', 'Armas, municiones, armas blancas, de aire, réplicas y elementos de defensa', 'Weapons, ammunition, knives, air guns, replicas and self-defence items', ['arma', 'armas', 'pistola', 'revolver', 'rifle', 'escopeta', 'municion', 'municiones', 'balas', 'navaja', 'gas pimienta', 'airsoft', 'weapon', 'gun', 'ammo', 'firearm']),
  item('explosives', 'Explosivos y fuegos artificiales', 'Explosives and fireworks', ['explosivo', 'explosivos', 'fuegos artificiales', 'petardo', 'petardos', 'dinamita', 'explosive', 'fireworks']),
  item('drugs', 'Drogas, medicamentos y dispositivos médicos', 'Drugs, medicines and medical devices', ['droga', 'drogas', 'marihuana', 'cannabis', 'cocaina', 'medicamento', 'medicamentos', 'remedio', 'remedios', 'pastillas', 'jeringa', 'glucometro', 'drugs', 'medicine', 'medication']),
  item('alcohol_tobacco', 'Alcohol, tabaco y vapeadores', 'Alcohol, tobacco and vapes', ['alcohol', 'vino', 'cerveza', 'pisco', 'whisky', 'vodka', 'cigarro', 'cigarros', 'cigarrillo', 'cigarrillos', 'tabaco', 'vape', 'vapeador', 'wine', 'beer', 'tobacco']),
  item('food', 'Alimentos', 'Food', ['alimento', 'alimentos', 'comida', 'mermelada', 'food']),
  item('animals_plants', 'Animales, partes de animales, especies protegidas, plantas y semillas', 'Animals, animal parts, protected species, plants and seeds', ['cachorro', 'cachorros', 'mascota en venta', 'marfil', 'carey', 'semilla', 'semillas', 'planta', 'plantas', 'puppy', 'ivory', 'seeds']),
  item('stolen_fake', 'Bienes robados o falsificados', 'Stolen or counterfeit goods', ['robado', 'robada', 'replica', 'falsificado', 'imitacion', 'clon', 'stolen', 'counterfeit', 'fake']),
  item('documents_accounts', 'Documentos, cuentas y credenciales', 'Documents, accounts and credentials', ['cedula', 'carnet', 'pasaporte de identidad', 'licencia de conducir', 'credencial', 'cuenta de netflix', 'contrasena', 'password', 'passport']),
  item('money', 'Dinero, criptoactivos, instrumentos financieros, cupones, entradas y saldos', 'Money, crypto assets, financial instruments, coupons, tickets and balances', ['billetes', 'criptomoneda', 'criptomonedas', 'bitcoin', 'usdt', 'tkln', 'acciones de', 'gift card', 'giftcard', 'cupon', 'entradas para']),
  item('software', 'Copias de software y licencias', 'Software copies and licences', ['licencia de windows', 'licencia de office', 'software pirata', 'crack', 'software license']),
  item('hazardous_waste', 'Productos peligrosos, pilas y baterías sueltas o dañadas, aceites usados y residuos', 'Hazardous products, loose or damaged batteries, used oil and waste', ['bateria suelta', 'baterias', 'pilas', 'bateria danada', 'bateria inflada', 'aceite usado', 'pesticida', 'veneno', 'asbesto', 'residuo', 'residuos', 'chatarra', 'used oil', 'poison']),
  item('recalled', 'Productos retirados del mercado', 'Recalled products', ['retirado del mercado', 'recalled']),
  item('personal_data', 'Artículos con datos personales de terceros y equipos con cuenta activa, IMEI bloqueado o datos sin borrar', 'Items holding third-party personal data, and devices with an active account, blocked IMEI or unwiped data', ['imei bloqueado', 'bloqueado por icloud', 'icloud', 'base de datos', 'cuenta activa']),
  item('sexual', 'Material sexual, ropa interior, cosméticos abiertos y artículos de higiene usados', 'Sexual material, underwear, opened cosmetics and used hygiene items', ['porno', 'pornografia', 'juguete sexual', 'ropa interior', 'calzones', 'cosmetico abierto', 'porn']),
  item('surveillance', 'Inhibidores de señal, decodificadores y herramientas de intrusión o vigilancia oculta', 'Signal jammers, decoders and intrusion or covert surveillance tools', ['inhibidor', 'jammer', 'decodificador', 'camara espia', 'ganzua', 'spy camera']),
  item('uniforms', 'Uniformes, insignias y credenciales de policías, fuerzas armadas o servicios públicos', 'Police, military or public service uniforms, badges and IDs', ['uniforme de carabineros', 'uniforme militar', 'placa de policia', 'police badge']),
  item('heritage', 'Bienes arqueológicos, paleontológicos o patrimoniales', 'Archaeological, paleontological or heritage goods', ['arqueologico', 'fosil', 'fosiles', 'precolombino', 'fossil']),
  item('safety_gear', 'Artículos de seguridad con daño no visible (sillas de niño para auto, cascos)', 'Safety items with hidden damage (child car seats, helmets)', ['silla de auto', 'casco', 'car seat', 'helmet']),
  item('registered', 'Inmuebles y vehículos que requieren inscripción', 'Real estate and vehicles that require registration', ['casa en venta', 'departamento', 'terreno', 'parcela', 'automovil', 'camioneta', 'motocicleta', 'vehiculo', 'real estate']),
];

export const PUBLIC_RULES = {
  version: RULES_VERSION,
  date: RULES_VERSION.slice(0, 10),
  prohibited: ITEMS.map(({ id, es, en }) => ({ id, es, en })),
  policy: {
    es: 'Las denuncias no ocultan por sí solas. Un moderador oculta o muestra con motivo y el vendedor puede apelar una vez ante otra cuenta. Una publicación oculta o en revisión aún se puede comprar directamente en el contrato. Las autoridades y titulares de marcas pueden pedir un retiro con una denuncia.',
    en: 'Reports do not hide anything by themselves. A moderator hides or shows with a reason and the seller may appeal once to a different account. A hidden or in-review listing can still be bought by calling the contract directly. Authorities and brand owners can request removal by filing a report.',
  },
};

const normalize = (s: string) =>
  ` ${s
    .normalize('NFD')
    .replace(/\p{Diacritic}/gu, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, ' ')} `;

/** Ids de las categorías prohibidas cuyos términos aparecen (palabra completa) en título, descripción o etiquetas. */
export function matchProhibited(meta: Pick<AnyListingMetadata, 'name' | 'description' | 'tags'>): string[] {
  const hay = normalize([meta.name, meta.description, ...(meta.tags ?? [])].join(' '));
  return ITEMS.filter((i) => i.terms.some((t) => hay.includes(normalize(t)))).map((i) => i.id);
}
