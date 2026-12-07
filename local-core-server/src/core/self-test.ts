/** Trames témoins, exécutées par le serveur avant publication et par l'app avant activation d'un bundle. */
import { initialState, toHex } from './bytes.ts';
import { magicLightBar } from './drivers/magic-light-bar.ts';
import { planFuzz } from './drivers/generic-fuzzer.ts';
import { zenggeLednetwf } from './drivers/zengge-lednetwf.ts';
import type { Command, Driver } from './types.ts';

export function selfTest(): { ok: boolean; failures: string[] } {
  const failures: string[] = [];
  const check = (name: string, expected: string, actual: () => string) => {
    try {
      const got = actual();
      if (got !== expected) failures.push(`${name} : attendu ${expected}, obtenu ${got}`);
    } catch (error) {
      failures.push(`${name} : ${String(error)}`);
    }
  };
  const sent = (driver: Driver, command: Command, seq = 0) => () =>
    driver.encode({ ...initialState(), seq }, command).writes.map((w) => toHex(w.bytes)).join(' | ');

  check('barre ON', '7e 04 04 f0 00 01 ff 00 ef', sent(magicLightBar, { type: 'power', on: true }));
  check('barre effet', '7e 05 03 01 06 ff ff 00 ef', sent(magicLightBar, { type: 'effect', id: 1 }));
  check('ruban ON', '00 38 80 00 00 0d 0e 0b 3b 23 00 00 00 00 00 00 00 00 00 00 5e',
    sent(zenggeLednetwf, { type: 'power', on: true }, 0x38));
  check('ruban rouge', '00 23 80 00 00 08 09 0b 31 ff 00 00 00 00 0f 3f',
    sent(zenggeLednetwf, { type: 'color', r: 255, g: 0, b: 0 }, 0x23));
  check('fuzzer', '01 02 | 01 00', () =>
    planFuzz({ base: '01 00', indices: [1], mode: { kind: 'list', values: [2] }, delayMs: 100 })
      .map((step) => toHex(step.bytes)).join(' | '));
  return { ok: failures.length === 0, failures };
}
