/**
 * Ruban Geek Monkeys SKU 9250707 (app ZENGGE, contrôleur LEDnetWF V5).
 * Écrit d'après le format des trames documenté et capturé dans reference/bouvens-lednetwf-46cc/.
 * ON/OFF, couleur, luminosité, blancs et fondu 7 couleurs confirmés sur deux rubans (produit 0x33) le 2026-12-07.
 *
 *   00 SEQ 80 00 | LEN (2 octets) | LEN+1 | 0B commande / 0A lecture | PAYLOAD | somme(PAYLOAD)
 *   LEN = taille du payload + 1 (checksum)
 */
import { byte, clamp, clockFields, kelvinToRgb, KELVIN_MAX, KELVIN_MIN, parseHex, percent, scale, sum8, toHex, write } from '../bytes.ts';
import type { Command, DeviceState, Driver, DriverInfo, Encoded, Look } from '../types.ts';

const EFFECT_NAMES = [
  'Fondu 7 couleurs', 'Rouge graduel', 'Vert graduel', 'Bleu graduel', 'Jaune graduel', 'Violet graduel',
  'Cyan graduel', 'Blanc graduel', 'Fondu rouge/vert', 'Fondu rouge/bleu', 'Fondu vert/bleu', 'Strobe 7 couleurs',
  'Strobe rouge', 'Strobe vert', 'Strobe bleu', 'Strobe jaune', 'Strobe cyan', 'Strobe violet', 'Strobe blanc',
  'Saut 7 couleurs',
];
const FIRST_EFFECT = 0x25;
const LAST_EFFECT = FIRST_EFFECT + EFFECT_NAMES.length - 1;

const info: DriverInfo = {
  id: 'zengge-lednetwf',
  name: 'Ruban Zengge LEDnetWF',
  gatt: { write: 'FF01', notify: 'FF02', writeType: 'withResponse', minIntervalMs: 40 },
  commands: ['connect', 'syncClock', 'query', 'power', 'color', 'brightness', 'white', 'effect', 'candle', 'raw'],
  unverifiedCommands: [],
  effects: EFFECT_NAMES.map((name, i) => ({ id: FIRST_EFFECT + i, name })),
  effectIdRange: [FIRST_EFFECT, LAST_EFFECT],
};

export function frame(seq: number, payload: number[], read = false): number[] {
  const length = payload.length + 1;
  return [
    0x00, seq & 0xff, 0x80, 0x00, length >> 8, length & 0xff, (length + 1) & 0xff, read ? 0x0a : 0x0b,
    ...payload, sum8(payload),
  ];
}

// Échelle inversée. Au-delà de 0x23, le fondu 7 couleurs devient un stroboscope.
const FASTEST = 0x01;
const SLOWEST = 0x23;
const speedToByte = (speed: number) => Math.round(SLOWEST - ((speed - 1) / 99) * (SLOWEST - FASTEST));
const byteToSpeed = (value: number) => percent(1 + ((SLOWEST - value) / (SLOWEST - FASTEST)) * 99);

/** Le protocole n'a pas de luminosité pour une couleur fixe : elle est appliquée au RGB. */
function lookPayload({ look, rgb, brightness }: DeviceState): number[] {
  switch (look.kind) {
    case 'color':
    case 'white': {
      const c = scale(look.kind === 'white' ? kelvinToRgb(look.kelvin) : rgb, brightness);
      return [0x31, c.r, c.g, c.b, 0x00, 0x00, 0x0f];
    }
    case 'effect':
      return [0x38, look.id, speedToByte(look.speed), brightness];
    case 'candle':
      return [0x39, 0xd1, rgb.r, rgb.g, rgb.b, 101 - look.speed, brightness, look.amplitude];
  }
}

/** Ce que l'écho d'une couleur ou d'un effet permet de reconnaître. La bougie n'a pas d'écho connu. */
function echoKey(payload: number[]): string | null {
  if (payload[0] === 0x31) return `rgb ${toHex(payload.slice(1, 4))}`;
  return payload[0] === 0x38 ? `effect ${payload[1]}` : null;
}
const MAX_PENDING_ECHOES = 8;

function encode(state: DeviceState, command: Command): Encoded {
  const send = (next: DeviceState, payload: number[], { read = false, coalesce = null as string | null } = {}) => ({
    state: { ...next, seq: (state.seq + 1) & 0xff },
    writes: [write(frame(state.seq, payload, read), { coalesce })],
  });
  // Couleur, effet et bougie rallument le ruban d'eux-mêmes.
  const show = (change: Partial<DeviceState>) => {
    const next = { ...state, ...change, power: true };
    const payload = lookPayload(next);
    const key = echoKey(payload);
    if (key) next.pendingEchoes = [...(state.pendingEchoes ?? []), key].slice(-MAX_PENDING_ECHOES);
    return send(next, payload, { coalesce: 'look' });
  };

  switch (command.type) {
    case 'connect': // Aucun handshake requis : on lit seulement l'état réel.
      return send({ ...state, power: null, pendingEchoes: [] }, [0x81, 0x8a, 0x8b], { read: true });
    case 'query':
      return send(state, [0x81, 0x8a, 0x8b], { read: true });
    case 'syncClock': {
      const t = clockFields(command.now);
      return send(state, [0x10, 0x14, t.year, t.month, t.day, t.hour, t.minute, t.second, t.weekday, 0x00, 0x0f]);
    }
    case 'power':
      return send({ ...state, power: command.on }, [0x3b, command.on ? 0x23 : 0x24, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]);
    case 'color':
      return show({ rgb: { r: byte(command.r), g: byte(command.g), b: byte(command.b) }, look: { kind: 'color' } });
    case 'brightness':
      return show({ brightness: percent(command.value) });
    case 'white':
      return show({ look: { kind: 'white', kelvin: clamp(command.kelvin, KELVIN_MIN, KELVIN_MAX) } });
    case 'effect': {
      const previous = state.look.kind === 'effect' ? state.look.speed : 50;
      const look: Look = {
        kind: 'effect',
        id: clamp(command.id, FIRST_EFFECT, LAST_EFFECT),
        speed: percent(command.speed ?? previous),
      };
      return show({ look, brightness: percent(command.brightness ?? state.brightness) });
    }
    case 'candle': {
      const previous = state.look.kind === 'candle' ? state.look : { speed: 50, amplitude: 2 };
      const look: Look = {
        kind: 'candle',
        speed: percent(command.speed ?? previous.speed),
        amplitude: clamp(command.amplitude ?? previous.amplitude, 1, 3),
      };
      return show({ look, brightness: percent(command.brightness ?? state.brightness) });
    }
    case 'raw':
      return { state, writes: [write(parseHex(command.hex), { verified: false })] };
  }
}

/** Réponse FF02 : en-tête de 8 octets, puis `{"code":0,"payload":"81…"}` en texte. */
function decode(state: DeviceState, bytes: number[]): DeviceState | null {
  const hex = /"payload":"((?:[0-9a-f]{2})+)"/i.exec(String.fromCharCode(...bytes))?.[1];
  if (!hex) return null;
  const p = parseHex(hex);
  if (p.length !== 14 || p[0] !== 0x81 || sum8(p.slice(0, 13)) !== p[13]) return null;

  const next: DeviceState = { ...state, power: p[2] === 0x23 ? true : p[2] === 0x24 ? false : state.power };
  const mode = p[3]!;
  const value = p[5]!;

  // Écho d'un de nos envois : il peut arriver après une commande plus récente, qu'il ne doit pas écraser.
  // Les échos suivent l'ordre d'envoi ; ceux qui précèdent ont été sautés.
  const pending = state.pendingEchoes ?? [];
  const echo = pending.indexOf(mode === 0x61 ? `rgb ${toHex(p.slice(6, 9))}` : `effect ${mode}`);
  if (echo >= 0) return { ...next, pendingEchoes: pending.slice(echo + 1) };

  if (mode >= FIRST_EFFECT && mode <= LAST_EFFECT) {
    // Même effet : garder la vitesse choisie, l'aller-retour octet/pourcentage perd en précision.
    if (state.look.kind === 'effect' && state.look.id === mode) return next;
    const speed = value >= FASTEST && value <= SLOWEST ? byteToSpeed(value) : 50;
    return { ...next, look: { kind: 'effect', id: mode, speed } };
  }
  if (mode === 0x61) {
    const [r, g, b] = [p[6]!, p[7]!, p[8]!];
    const peak = Math.max(r, g, b);
    const sent = lookPayload(state);
    // Le ruban renvoie le RGB déjà atténué : s'il correspond à notre envoi, ne pas l'atténuer deux fois.
    const unchanged = sent[0] === 0x31 && sent[1] === r && sent[2] === g && sent[3] === b;
    if (unchanged || peak === 0) return next;
    const full = (v: number) => byte((v * 255) / peak);
    return {
      ...next,
      brightness: percent((peak / 255) * 100),
      rgb: { r: full(r), g: full(g), b: full(b) },
      look: { kind: 'color' },
    };
  }
  return next;
}

export const zenggeLednetwf: Driver = {
  info,
  match(ad) {
    const name = ad.name ?? '';
    const data = ad.manufacturerData ?? [];
    const zenggeId = data[1] === 0x5a; // identifiants constructeur 0x5A00 à 0x5AFF, petit-boutistes
    if (/^IOTBT/i.test(name)) return null; // même fabricant, autre protocole
    if (!zenggeId && !/^LEDnetWF/i.test(name)) return null;
    // Seul le format complet (2 + 27 octets) contient la MAC et l'identifiant produit.
    const full = zenggeId && data.length >= 29;
    return {
      driverId: info.id,
      confidence: 'certain',
      mac: full ? toHex(data.slice(4, 10)).replaceAll(' ', ':') : null,
      productId: full ? (data[10]! << 8) | data[11]! : null,
    };
  },
  encode,
  decode,
};
