import { parseVaultKey } from '../vault/crypto.ts';
import { TradeCipher } from './crypto.ts';

/** `null` sin una `TRADE_DATA_KEY` válida y distinta de `VAULT_KEY`. */
export function tradeCipher(key: string | undefined, previous: string | undefined, vaultKey: string | undefined): TradeCipher | null {
  const current = parseVaultKey(key);
  if (!current) {
    if (key) console.error('[channel] TRADE_DATA_KEY inválida (se esperan 32 bytes en base64)');
    return null;
  }
  if (key!.trim() === vaultKey?.trim()) {
    console.error('[channel] TRADE_DATA_KEY debe ser distinta de VAULT_KEY');
    return null;
  }
  return new TradeCipher(current, parseVaultKey(previous));
}
