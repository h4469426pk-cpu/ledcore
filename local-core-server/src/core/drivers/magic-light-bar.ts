/**
 * Barre Geek Monkeys SKU 9279696 (app Magic Light). Trames fixes `7e … ef` de 9 octets, sans checksum.
 * Init, ON et effet viennent de reference/magiclight/test-barre.js. Les autres trames sont celles des
 * modèles MELK d'elkbledom (MIT), dont ON et effet sont identiques : elles restent `verified: false`.
 */
import { byte, clamp, clockFields, KELVIN_MAX, KELVIN_MIN, parseHex, percent, write } from '../bytes.ts';
import type { Command, DeviceState, Driver, DriverInfo, Encoded, Write } from '../types.ts';

const info: DriverInfo = {
  id: 'magic-light-bar',
  name: 'Barre Magic Light',
  gatt: { write: 'FFF3', notify: 'FFF4', writeType: 'withResponse', minIntervalMs: 40 },
  commands: ['connect', 'syncClock', 'power', 'color', 'brightness', 'white', 'effect', 'raw'],
  unverifiedCommands: ['color', 'brightness', 'white'],
  // Les noms d'effets diffèrent d'un modèle MELK à l'autre : à établir avec le Labo.
  effects: [{ id: 1, name: 'Effet 1' }],
  effectIdRange: [0, 255],
};

/** `16 05 1e 02` dans le cmdInit d'origine = 22:05:30, mardi : c'est une mise à l'heure. */
function clock(now: number): number[] {
  const { hour, minute, second, weekday } = clockFields(now);
  return [0x7e, 0x07, 0x83, hour, minute, second, weekday, 0xff, 0xef];
}

const power = (on: boolean): Write =>
  on
    ? write([0x7e, 0x04, 0x04, 0xf0, 0x00, 0x01, 0xff, 0x00, 0xef])
    : write([0x7e, 0x04, 0x04, 0x00, 0x00, 0x00, 0xff, 0x00, 0xef], { verified: false });

const brightness = (value: number): Write =>
  write([0x7e, 0x04, 0x01, value, 0x01, 0xff, 0xff, 0x00, 0xef], { coalesce: 'brightness', verified: false });

/** Rien n'indique que la barre se rallume seule sur une couleur : on envoie ON si on la sait éteinte. */
const wake = (state: DeviceState): Write[] => (state.power === false ? [power(true)] : []);

function encode(state: DeviceState, command: Command): Encoded {
  switch (command.type) {
    case 'connect':
      return { state: { ...state, power: null }, writes: [write(clock(command.now), { delayAfterMs: 500 })] };
    case 'syncClock':
      return { state, writes: [write(clock(command.now))] };
    case 'power':
      return { state: { ...state, power: command.on }, writes: [power(command.on)] };
    case 'color': {
      const rgb = { r: byte(command.r), g: byte(command.g), b: byte(command.b) };
      return {
        state: { ...state, power: true, rgb, look: { kind: 'color' } },
        writes: [
          ...wake(state),
          write([0x7e, 0x00, 0x05, 0x03, rgb.r, rgb.g, rgb.b, 0x00, 0xef], { coalesce: 'color', verified: false }),
        ],
      };
    }
    case 'brightness': {
      const value = percent(command.value);
      return { state: { ...state, power: true, brightness: value }, writes: [...wake(state), brightness(value)] };
    }
    case 'white': {
      const kelvin = clamp(command.kelvin, KELVIN_MIN, KELVIN_MAX);
      const cold = Math.round(((kelvin - KELVIN_MIN) / (KELVIN_MAX - KELVIN_MIN)) * 100);
      return {
        state: { ...state, power: true, look: { kind: 'white', kelvin } },
        writes: [
          ...wake(state),
          write([0x7e, 0x06, 0x05, 0x02, 100 - cold, cold, 0xff, 0x08, 0xef], { coalesce: 'color', verified: false }),
        ],
      };
    }
    case 'effect': {
      const id = byte(command.id);
      const previous = state.look.kind === 'effect' ? state.look.speed : 50;
      const speed = percent(command.speed ?? previous);
      const writes = [...wake(state), write([0x7e, 0x05, 0x03, id, 0x06, 0xff, 0xff, 0x00, 0xef])];
      if (command.speed !== undefined) {
        writes.push(
          write([0x7e, 0x04, 0x02, speed, 0xff, 0xff, 0xff, 0x00, 0xef], { coalesce: 'speed', verified: false }),
        );
      }
      const level = command.brightness === undefined ? state.brightness : percent(command.brightness);
      if (command.brightness !== undefined) writes.push(brightness(level));
      return { state: { ...state, power: true, brightness: level, look: { kind: 'effect', id, speed } }, writes };
    }
    case 'raw':
      return { state, writes: [write(parseHex(command.hex), { verified: false })] };
    default:
      throw new Error(`${info.name} : commande « ${command.type} » non prise en charge`);
  }
}

export const magicLightBar: Driver = {
  info,
  match(ad) {
    const found = (confidence: 'certain' | 'possible') =>
      ({ driverId: info.id, confidence, mac: null, productId: null }) as const;
    if (/^(MELK|ELK-|MODELX)/i.test(ad.name ?? '')) return found('certain');
    // FFF0 est partagé par beaucoup d'appareils sans rapport : l'utilisateur doit confirmer.
    return ad.serviceUUIDs?.some((uuid) => /^(0000)?fff0(-|$)/i.test(uuid)) ? found('possible') : null;
  },
  encode,
  // Format des réponses FFF4 inconnu : elles restent visibles telles quelles dans le sniffer.
  decode: () => null,
};
