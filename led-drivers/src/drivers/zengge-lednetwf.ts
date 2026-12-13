/**
 * Ruban Geek Monkeys SKU 9250707 (app ZENGGE, contrôleur LEDnetWF V5).
 * Écrit d'après le format des trames documenté et capturé par le projet bouvens-lednetwf.
 * ON/OFF, couleur, luminosité, blancs et fondu 7 couleurs confirmés sur deux rubans (produit 0x33) le 2026-12-07.
 *
 *   00 SEQ 80 00 | LEN (2 octets) | LEN+1 | 0B commande / 0A lecture | PAYLOAD | somme(PAYLOAD)
 *   LEN = taille du payload + 1 (checksum)

 *
 * Horaires : table de 6 emplacements de 14 octets, relue puis réécrite en entier (investigation.md, « Alarm table »).
 */
import { byte, calibrate, clamp, clockFields, kelvinToRgb, KELVIN_MAX, KELVIN_MIN, parseHex, percent, scale, sum8, toHex, write } from '../bytes.ts';
import type { Advertisement, Command, DeviceState, Driver, Encoded, Look, Manifest, Match, RGB, Schedule, ScheduleAction, ScheduleInput } from '../types.ts';

const EFFECT_NAMES = [
  'Fondu 7 couleurs', 'Rouge graduel', 'Vert graduel', 'Bleu graduel', 'Jaune graduel', 'Violet graduel',
  'Cyan graduel', 'Blanc graduel', 'Fondu rouge/vert', 'Fondu rouge/bleu', 'Fondu vert/bleu', 'Strobe 7 couleurs',
  'Strobe rouge', 'Strobe vert', 'Strobe bleu', 'Strobe jaune', 'Strobe cyan', 'Strobe violet', 'Strobe blanc',
  'Saut 7 couleurs',
];
const FIRST_EFFECT = 0x25;
const LAST_EFFECT = FIRST_EFFECT + EFFECT_NAMES.length - 1;

export const manifest: Manifest = {
  id: 'zengge-lednetwf',
  name: 'Zengge / LEDnetWF (Rubans LED)',
  brand: 'ZENGGE',
  author: 'LEDCore',
  version: '1.0',
  icon: 'light.strip.2.fill',
  keywords: ['LEDnet', 'LEDnetWF'],
  serviceUUIDs: [],
  ble: { service: 'FFFF', write: 'FF01', notify: 'FF02', writeMode: 'withResponse', intervalMs: 40 },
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
function lookPayload(state: DeviceState): number[] {
  const { look, rgb, brightness } = state;
  switch (look.kind) {
    case 'color':
    case 'white': {
      const c = scale(calibrate(look.kind === 'white' ? kelvinToRgb(look.kelvin) : rgb, state), brightness);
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

/** RGB déjà atténué → couleur pleine et luminosité. */
function normalize(r: number, g: number, b: number): { rgb: RGB; brightness: number } {
  const peak = Math.max(r, g, b, 1);
  const full = (v: number) => byte((v * 255) / peak);
  return { rgb: { r: full(r), g: full(g), b: full(b) }, brightness: percent((peak / 255) * 100) };
}

// Horloge et horaires

const READ_STATE = [0x81, 0x8a, 0x8b];
const READ_CLOCK = [0x11, 0x1a, 0x1b, 0x0f];
const READ_TABLE = [0x22, 0x2a, 0x2b, 0x0f];
const SLOTS = 6;
const SLOT_SIZE = 14;
const YES = 0xf0;
const NO = 0x0f;
const STATIC_COLOR = 0x61;
const EMPTY_SLOT = [NO, ...Array<number>(SLOT_SIZE - 1).fill(0)];

const clockPayload = (now: number) => {
  const t = clockFields(now);
  return [0x10, 0x14, t.year, t.month, t.day, t.hour, t.minute, t.second, t.weekday, 0x00, 0x0f];
};
const tablePayload = (slots: number[][]) => [0x21, ...slots.flat(), 0x00, 0xf0];
const replace = (slots: number[][], slot: number, bytes: number[]) => slots.map((old, i) => (i === slot ? bytes : old));
const isEmpty = (slot: number[]) => slot[0] !== YES && slot.slice(1).every((b) => b === 0);

/** Octets 8 à 13 : mode, 4 paramètres, puis allumer ou éteindre. */
function actionBytes(action: ScheduleAction, previous?: number[]): number[] {
  switch (action.kind) {
    case 'on':
      return [0, 0, 0, 0, 0, YES];
    case 'off':
      return [0, 0, 0, 0, 0, NO];
    case 'color': {
      const c = scale(action, percent(action.brightness));
      return [STATIC_COLOR, c.r, c.g, c.b, 0, YES];
    }
    case 'effect':
      return [clamp(action.id, FIRST_EFFECT, LAST_EFFECT), speedToByte(percent(action.speed)), 0, 0, 0, YES];
    case 'other':
      if (!previous) throw new Error('Action inconnue');
      return previous.slice(8);
  }
}

function slotBytes(input: ScheduleInput, now: number, previous?: number[]): number[] {
  const [hour, minute, days] = [clamp(input.hour, 0, 23), clamp(input.minute, 0, 59), clamp(input.days, 0, 0x7f)];
  let date = [0, 0, 0];
  if (days === 0) {
    const next = new Date(now);
    next.setHours(hour, minute, 0, 0);
    if (next.getTime() <= now) next.setDate(next.getDate() + 1);
    const t = clockFields(next.getTime());
    date = [t.year, t.month, t.day];
  }
  // Le masque des jours est stocké décalé d'un bit.
  return [input.enabled ? YES : NO, ...date, hour, minute, 0, days << 1, ...actionBytes(input.action, previous)];
}

function readSlot(bytes: number[], slot: number): Schedule {
  const [flag, year, month, day, hour, minute, , mask, mode, a, b, c] = bytes as [
    number, number, number, number, number, number, number, number, number, number, number, number];
  const two = (n: number) => String(n).padStart(2, '0');
  const action = (): ScheduleAction => {
    if (bytes[13] === NO) return { kind: 'off' };
    if (mode === 0) return { kind: 'on' };
    if (mode === STATIC_COLOR) {
      const { rgb, brightness } = normalize(a, b, c);
      return { kind: 'color', ...rgb, brightness };
    }
    if (mode >= FIRST_EFFECT && mode <= LAST_EFFECT && a >= FASTEST && a <= SLOWEST) return { kind: 'effect', id: mode, speed: byteToSpeed(a) };
    return { kind: 'other' };
  };
  return {
    slot, enabled: flag === YES, hour, minute, days: mask >> 1,
    date: year || month || day ? `20${two(year)}-${two(month)}-${two(day)}` : null, action: action(),
  };
}

const readSlots = (slots: number[][]) => slots.flatMap((bytes, slot) => (isEmpty(bytes) ? [] : [readSlot(bytes, slot)]));

/** Date précise, aucun jour de répétition, et passée depuis plus d'une minute : l'horaire de l'instant doit pouvoir se déclencher. */
function isExpired(slot: number[], now: number): boolean {
  const [, year, month, day, hour, minute, second, mask] = slot as [number, number, number, number, number, number, number, number];
  if (mask >> 1 !== 0 || month < 1 || month > 12 || day < 1 || day > 31) return false;
  return new Date(2000 + year, month - 1, day, hour, minute, second).getTime() + 60_000 < now;
}

function encode(state: DeviceState, command: Command): Encoded {
  const send = (next: DeviceState, payload: number[], { read = false, coalesce = null as string | null } = {}) => ({
    state: { ...next, seq: (state.seq + 1) & 0xff },
    writes: [write(frame(state.seq, payload, read), { coalesce })],
  });
  /** Plusieurs trames à la suite, `true` = lecture. */
  const sequence = (next: DeviceState, payloads: [number[], boolean][]): Encoded => ({
    state: { ...next, seq: (state.seq + payloads.length) & 0xff },
    writes: payloads.map(([payload, read], i) => write(frame(state.seq + i, payload, read))),
  });
  /** Écrit la table puis la relit : c'est la réponse de l'appareil qui fait foi. */
  const store = (slots: number[][], now?: number) => sequence(
    {
      ...state, slots, schedules: readSlots(slots), expiredSchedules: [], schedulesConfirmed: false, pendingTables: (state.pendingTables ?? 0) + 1,
      ...(now === undefined ? {} : { clock: { setAt: now, driftSeconds: null } }),
    },
    [
      ...(now === undefined ? [] : [[clockPayload(now), false] as [number[], boolean]]), [tablePayload(slots), false], [READ_TABLE, true],
      ...(now === undefined ? [] : [[READ_CLOCK, true] as [number[], boolean]]),
    ],
  );
  const known = () => {
    // Écrire sans avoir lu effacerait les horaires créés par une autre app.
    if (!state.slots) throw new Error('Horaires de l’appareil pas encore lus : touchez « Relire »');
    return state.slots;
  };
  // Couleur, effet et bougie rallument le ruban d'eux-mêmes.
  const show = (change: Partial<DeviceState>) => {
    const next = { ...state, ...change, power: true };
    const payload = lookPayload(next);
    const key = echoKey(payload);
    if (key) next.pendingEchoes = [...(state.pendingEchoes ?? []), key].slice(-MAX_PENDING_ECHOES);
    return send(next, payload, { coalesce: 'look' });
  };

  switch (command.type) {
    case 'connect': // Aucun handshake requis : lire l'état réel, mettre à l'heure, puis relire horloge et horaires.
      return sequence(
        {
          ...state, power: null, lastPower: state.power ?? state.lastPower ?? null, pendingEchoes: [], clock: { setAt: command.now, driftSeconds: null },
          schedulesConfirmed: false, pendingTables: 1, partial: '', expiredSchedules: [], purgeTried: [],
        },
        [[READ_STATE, true], [clockPayload(command.now), false], [READ_CLOCK, true], [READ_TABLE, true]],
      );
    case 'query':
      return send(state, READ_STATE, { read: true });
    case 'syncClock':
      return sequence(
        { ...state, clock: { setAt: command.now, driftSeconds: null } },
        [[clockPayload(command.now), false], [READ_CLOCK, true]],
      );
    case 'readSchedules': // Repart de zéro : une réponse perdue ne doit pas bloquer les suivantes.
      return sequence({ ...state, pendingTables: 1, partial: '' }, [[READ_TABLE, true]]);
    case 'setSchedule': {
      const slots = known();
      const slot = command.schedule.slot ?? slots.findIndex(isEmpty);
      if (!slots[slot]) throw new Error(`Mémoire pleine : ${SLOTS} horaires au maximum, supprimez-en un`);
      return store(replace(slots, slot, slotBytes(command.schedule, command.now, slots[slot])), command.now);
    }
    case 'deleteSchedule':
      return store(replace(known(), clamp(command.slot, 0, SLOTS - 1), EMPTY_SLOT));
    case 'purgeSchedules': {
      const expired = new Set((state.expiredSchedules ?? []).map((s) => s.slot));
      if (!state.slots || expired.size === 0) return { state, writes: [] };
      const result = store(state.slots.map((slot, i) => (expired.has(i) ? EMPTY_SLOT : slot)));
      const tried = state.slots.filter((_, i) => expired.has(i)).map(toHex);
      return { ...result, state: { ...result.state, purgeTried: [...(state.purgeTried ?? []), ...tried] } };
    }
    case 'resetSchedules':
      return store(Array(SLOTS).fill(EMPTY_SLOT));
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

const PAYLOAD = /"payload":"((?:[0-9a-f]{2})+)"/i;

/**
 * Réponse FF02 : en-tête de 8 octets, puis `{"code":0,"payload":"81…"}` en texte.
 * La table d'horaires dépasse la taille d'une notification iOS : elle peut arriver en morceaux. Leur en-tête
 * n'est pas documenté (5 ou 8 octets) : on garde la coupe qui ne laisse que de l'hexadécimal.
 */
function decode(state: DeviceState, bytes: number[], now = Date.now()): DeviceState | null {
  const text = String.fromCharCode(...bytes);
  const whole = PAYLOAD.exec(text)?.[1];
  if (whole) return interpret(state, parseHex(whole), now);
  const start = text.indexOf('{"code"');
  if (start >= 0) return { ...state, partial: text.slice(start) };
  if (!state.partial) return null;
  const piece = [5, 8].map((header) => text.slice(header)).find((rest) => /^[0-9a-f]*("\}?)?$/i.test(rest) && rest);
  if (!piece) return null;
  const joined = state.partial + piece;
  const hex = PAYLOAD.exec(joined)?.[1];
  if (!hex) return { ...state, partial: joined.length < 1024 ? joined : '' };
  return interpret({ ...state, partial: '' }, parseHex(hex), now) ?? { ...state, partial: '' };
}

function interpret(state: DeviceState, p: number[], now: number): DeviceState | null {
  if (p[0] === 0x0f && p[1] === 0x11 && p[2] === 0x14 && p.length >= 9) {
    const device = new Date(2000 + p[3]!, p[4]! - 1, p[5]!, p[6]!, p[7]!, p[8]!).getTime();
    return { ...state, clock: { setAt: state.clock?.setAt ?? null, driftSeconds: Math.round((device - now) / 1000) } };
  }
  if (p[0] === 0x0f && p[1] === 0x22) {
    const slots = Array.from({ length: SLOTS }, (_, i) => p.slice(2 + i * SLOT_SIZE, 2 + (i + 1) * SLOT_SIZE));
    if (slots.some((slot) => slot.length !== SLOT_SIZE || (slot[0] !== YES && slot[0] !== NO))) return null;
    // Réponse à une lecture antérieure à notre dernière écriture : la suivante fera foi.
    const pendingTables = Math.max(0, (state.pendingTables ?? 1) - 1);
    if (pendingTables > 0) return { ...state, pendingTables };
    const expiredSchedules = readSlots(slots).filter(
      ({ slot }) => isExpired(slots[slot]!, now) && !state.purgeTried?.includes(toHex(slots[slot]!)),
    );
    return { ...state, pendingTables, slots, schedules: readSlots(slots), schedulesConfirmed: true, expiredSchedules };
  }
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
    const sent = lookPayload(state);
    // Le ruban renvoie le RGB déjà atténué : s'il correspond à notre envoi, ne pas l'atténuer deux fois.
    const unchanged = sent[0] === 0x31 && sent[1] === r && sent[2] === g && sent[3] === b;
    if (unchanged || r + g + b === 0) return next;
    return { ...next, ...normalize(r, g, b), look: { kind: 'color' } };
  }
  return next;
}

export const driver = {
  commands: [
    'connect', 'syncClock', 'query', 'power', 'color', 'brightness', 'white', 'effect', 'candle',
    'readSchedules', 'setSchedule', 'deleteSchedule', 'purgeSchedules', 'resetSchedules', 'raw',
  ],
  effects: EFFECT_NAMES.map((name, i) => ({ id: FIRST_EFFECT + i, name })),
  effectIdRange: [FIRST_EFFECT, LAST_EFFECT],
  schedules: { slots: 6, actions: ['on', 'off', 'color', 'effect'], readable: true, once: true },
  match(ad: Advertisement): Match | null {
    const name = ad.name ?? '';
    const data = ad.manufacturerData ?? [];
    const zenggeId = data[1] === 0x5a; // identifiants constructeur 0x5A00 à 0x5AFF, petit-boutistes
    if (/^IOTBT/i.test(name)) return null; // même fabricant, autre protocole
    if (!zenggeId && !/^LEDnetWF/i.test(name)) return null;
    // Seul le format complet (2 + 27 octets) contient la MAC et l'identifiant produit.
    const full = zenggeId && data.length >= 29;
    return {
      confidence: 'certain',
      mac: full ? toHex(data.slice(4, 10)).replaceAll(' ', ':') : null,
      productId: full ? (data[10]! << 8) | data[11]! : null,
    };
  },
  encode,
  decode,
} satisfies Driver;
