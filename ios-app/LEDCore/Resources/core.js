var LEDCore = (() => {
  var __defProp = Object.defineProperty;
  var __getOwnPropDesc = Object.getOwnPropertyDescriptor;
  var __getOwnPropNames = Object.getOwnPropertyNames;
  var __hasOwnProp = Object.prototype.hasOwnProperty;
  var __export = (target, all) => {
    for (var name in all)
      __defProp(target, name, { get: all[name], enumerable: true });
  };
  var __copyProps = (to, from, except, desc) => {
    if (from && typeof from === "object" || typeof from === "function") {
      for (let key of __getOwnPropNames(from))
        if (!__hasOwnProp.call(to, key) && key !== except)
          __defProp(to, key, { get: () => from[key], enumerable: !(desc = __getOwnPropDesc(from, key)) || desc.enumerable });
    }
    return to;
  };
  var __toCommonJS = (mod) => __copyProps(__defProp({}, "__esModule", { value: true }), mod);

  // index.ts
  var index_exports = {};
  __export(index_exports, {
    apiVersion: () => apiVersion,
    decode: () => decode2,
    drivers: () => drivers,
    encode: () => encode3,
    initialState: () => initialState,
    lab: () => lab,
    match: () => match,
    renderEffect: () => renderEffect,
    selfTest: () => selfTest,
    softwareEffects: () => softwareEffects
  });

  // bytes.ts
  function clamp(value, min, max) {
    if (typeof value !== "number" || !Number.isFinite(value)) {
      throw new RangeError(`Nombre attendu, reçu : ${String(value)}`);
    }
    return Math.min(max, Math.max(min, Math.round(value)));
  }
  var byte = (value) => clamp(value, 0, 255);
  var percent = (value) => clamp(value, 1, 100);
  var sum8 = (bytes) => bytes.reduce((acc, b) => acc + b & 255, 0);
  var toHex = (bytes) => bytes.map((b) => b.toString(16).padStart(2, "0")).join(" ");
  var MAX_FRAME = 512;
  function parseHex(text) {
    const digits = text.replace(/0x/gi, "").replace(/[\s:,-]/g, "");
    if (!/^([0-9a-f]{2})+$/i.test(digits)) throw new Error(`Trame hexadécimale invalide : « ${text} »`);
    if (digits.length / 2 > MAX_FRAME) throw new Error(`Trame trop longue (${MAX_FRAME} octets maximum)`);
    return digits.match(/../g).map((pair) => parseInt(pair, 16));
  }
  function write(bytes, options = {}) {
    return { bytes, delayAfterMs: 0, coalesce: null, verified: true, ...options };
  }
  var scale = (rgb, brightness2) => ({
    r: byte(rgb.r * brightness2 / 100),
    g: byte(rgb.g * brightness2 / 100),
    b: byte(rgb.b * brightness2 / 100)
  });
  var KELVIN_MIN = 1800;
  var KELVIN_MAX = 7e3;
  function kelvinToRgb(kelvin) {
    const t = kelvin / 100;
    return {
      r: byte(t <= 66 ? 255 : 329.7 * (t - 60) ** -0.1332),
      g: byte(t <= 66 ? 99.47 * Math.log(t) - 161.12 : 288.12 * (t - 60) ** -0.0755),
      b: byte(t >= 66 ? 255 : t <= 19 ? 0 : 138.52 * Math.log(t - 10) - 305.04)
    };
  }
  var initialState = () => ({
    seq: 0,
    power: null,
    brightness: 100,
    rgb: { r: 255, g: 255, b: 255 },
    look: { kind: "color" }
  });
  function clockFields(now) {
    const d = new Date(clamp(now, 0, Number.MAX_SAFE_INTEGER));
    return {
      year: d.getFullYear() - 2e3,
      month: d.getMonth() + 1,
      day: d.getDate(),
      hour: d.getHours(),
      minute: d.getMinutes(),
      second: d.getSeconds(),
      weekday: d.getDay() || 7
    };
  }

  // drivers/generic-fuzzer.ts
  function checksum(bytes, algorithm) {
    switch (algorithm.kind) {
      case "sum":
        return sum8(bytes);
      case "xor":
        return bytes.reduce((acc, b) => acc ^ b, 0);
      case "crc8": {
        const { poly = 7, init = 0, xorOut = 0, reflected = false } = algorithm;
        const mirror = (v) => parseInt(v.toString(2).padStart(8, "0").split("").reverse().join(""), 2);
        let crc = byte(init);
        for (const b of bytes) {
          crc ^= reflected ? mirror(b) : b;
          for (let i = 0; i < 8; i++) crc = (crc << 1 ^ (crc & 128 ? byte(poly) : 0)) & 255;
        }
        return (reflected ? mirror(crc) : crc) ^ byte(xorOut);
      }
      case "custom": {
        const result = new Function("bytes", algorithm.source)([...bytes]);
        if (typeof result !== "number" || !Number.isFinite(result)) {
          throw new Error("Le checksum JS doit renvoyer un nombre");
        }
        return result & 255;
      }
    }
  }
  function index(value, max, label) {
    if (!Number.isInteger(value) || value < 0 || value > max) throw new RangeError(`${label} hors trame : ${value}`);
    return value;
  }
  function applyChecksum(bytes, config) {
    if (config.algorithm.kind === "none") return [...bytes];
    const at = config.at === void 0 ? bytes.length : index(config.at, bytes.length - 1, "Position du checksum");
    const to = index(config.to ?? at, bytes.length, "Fin de plage");
    const from = index(config.from ?? 0, to, "Début de plage");
    const out = [...bytes];
    out[at] = checksum(bytes.slice(from, to), config.algorithm);
    return out;
  }
  function planFuzz(config) {
    const delay = (ms) => clamp(ms, 20, 6e4);
    const base = parseHex(config.base);
    const seal = (bytes) => config.checksum ? applyChecksum(bytes, config.checksum) : bytes;
    if (seal(base).length > MAX_FRAME) throw new Error(`Trame trop longue (${MAX_FRAME} octets maximum)`);
    if (config.indices.length === 0) throw new Error("Aucun octet sélectionné");
    const valuesFor = (original) => {
      const { mode } = config;
      if (mode.kind === "list") return mode.values.map(byte);
      if (mode.kind === "bits") return Array.from({ length: 8 }, (_, bit) => original ^ 1 << bit);
      const from = byte(mode.from ?? 0);
      const to = byte(mode.to ?? 255);
      if (from > to) throw new RangeError("Balayage : début supérieur à la fin");
      return Array.from({ length: to - from + 1 }, (_, i) => from + i);
    };
    const steps = (config.init ?? []).map(({ hex, delayMs }) => ({
      kind: "init",
      bytes: parseHex(hex),
      delayAfterMs: delay(delayMs)
    }));
    for (const position of new Set(config.indices)) {
      index(position, base.length - 1, "Octet");
      if (config.checksum && config.checksum.algorithm.kind !== "none" && config.checksum.at === position) {
        throw new Error(`L'octet ${position} contient le checksum : il serait recalculé à chaque essai`);
      }
      for (const value of valuesFor(base[position])) {
        const probe = [...base];
        probe[position] = value;
        steps.push({
          kind: "probe",
          bytes: seal(probe),
          delayAfterMs: delay(config.delayMs),
          index: position,
          value
        });
      }
      steps.push({ kind: "restore", bytes: seal(base), delayAfterMs: delay(config.restoreDelayMs ?? config.delayMs) });
    }
    return steps;
  }

  // drivers/magic-light-bar.ts
  var info = {
    id: "magic-light-bar",
    name: "Barre Magic Light",
    icon: "lightbulb.led.wide.fill",
    gatt: { write: "FFF3", notify: "FFF4", writeType: "withoutResponse", minIntervalMs: 40 },
    commands: ["connect", "syncClock", "power", "color", "brightness", "white", "effect", "setSchedule", "deleteSchedule", "resetSchedules", "raw"],
    unverifiedCommands: ["setSchedule", "deleteSchedule", "resetSchedules"],
    // Les noms d'effets diffèrent d'un modèle MELK à l'autre : à établir avec le Labo.
    effects: [{ id: 1, name: "Effet 1" }],
    effectIdRange: [0, 255],
    schedules: { slots: 2, actions: ["on", "off"], readable: false, once: false }
  };
  function clock(now) {
    const { hour, minute, second, weekday } = clockFields(now);
    return [126, 7, 131, hour, minute, second, weekday, 255, 239];
  }
  var power = (on) => on ? write([126, 4, 4, 240, 0, 1, 255, 0, 239]) : write([126, 4, 4, 0, 0, 0, 255, 0, 239]);
  var brightness = (value) => write([126, 4, 1, value, 1, 255, 255, 0, 239], { coalesce: "brightness" });
  var color = ({ r, g, b }) => write([126, 0, 5, 3, r, g, b, 0, 239], { coalesce: "color" });
  var WARM = 2e3;
  var COLD_TARGET = { r: 195, g: 225, b: 255 };
  function white(kelvin) {
    const base = kelvinToRgb(kelvin);
    const cold = kelvinToRgb(KELVIN_MAX);
    const t = Math.max(0, (kelvin - WARM) / (KELVIN_MAX - WARM));
    const shift = (key) => byte(base[key] + t * (COLD_TARGET[key] - cold[key]));
    return { r: shift("r"), g: shift("g"), b: shift("b") };
  }
  var wake = (state) => state.power === false ? [power(true)] : [];
  var ACTIONS = ["on", "off"];
  var timer = (slot, hour = 0, minute = 0, days = 0) => write([126, 0, 130, hour, minute, 0, slot, days, 239], { verified: false });
  function setSchedule(state, input, now) {
    const slot = ACTIONS.findIndex((kind) => kind === input.action.kind);
    if (slot < 0) throw new Error("La barre ne sait programmer que l’allumage et l’extinction");
    const known = state.schedules ?? [];
    if (input.slot !== slot && known.some((s) => s.slot === slot)) {
      throw new Error(`La barre n’a qu’un horaire ${slot === 0 ? "d’allumage" : "d’extinction"} : modifiez celui qui existe`);
    }
    const days = clamp(input.days, 0, 127);
    if (days === 0) throw new Error("Choisissez au moins un jour");
    const next = {
      slot,
      enabled: input.enabled,
      hour: clamp(input.hour, 0, 23),
      minute: clamp(input.minute, 0, 59),
      days,
      date: null,
      action: { kind: ACTIONS[slot] }
    };
    const moved = input.slot != null && input.slot !== slot;
    return {
      state: {
        ...state,
        clock: { setAt: now, driftSeconds: null },
        schedules: [...known.filter((s) => s.slot !== slot && s.slot !== input.slot), next].sort((a, b) => a.slot - b.slot),
        schedulesConfirmed: false
      },
      writes: [
        write(clock(now)),
        ...moved ? [timer(input.slot)] : [],
        timer(slot, next.hour, next.minute, days | (next.enabled ? 128 : 0))
      ]
    };
  }
  function encode(state, command) {
    switch (command.type) {
      case "connect":
        return {
          state: {
            ...state,
            power: null,
            lastPower: state.power ?? state.lastPower ?? null,
            clock: { setAt: command.now, driftSeconds: null }
          },
          writes: [write(clock(command.now), { delayAfterMs: 500 })]
        };
      case "syncClock":
        return { state: { ...state, clock: { setAt: command.now, driftSeconds: null } }, writes: [write(clock(command.now))] };
      case "setSchedule":
        return setSchedule(state, command.schedule, command.now);
      case "deleteSchedule": {
        const slot = clamp(command.slot, 0, 1);
        return {
          state: { ...state, schedules: (state.schedules ?? []).filter((s) => s.slot !== slot), schedulesConfirmed: false },
          writes: [timer(slot)]
        };
      }
      case "resetSchedules":
        return { state: { ...state, schedules: [], schedulesConfirmed: false }, writes: [timer(0), timer(1)] };
      case "power":
        return { state: { ...state, power: command.on }, writes: [power(command.on)] };
      case "color": {
        const rgb = { r: byte(command.r), g: byte(command.g), b: byte(command.b) };
        return {
          state: { ...state, power: true, rgb, look: { kind: "color" } },
          writes: [...wake(state), color(rgb)]
        };
      }
      case "brightness": {
        const value = percent(command.value);
        return { state: { ...state, power: true, brightness: value }, writes: [...wake(state), brightness(value)] };
      }
      case "white": {
        const kelvin = clamp(command.kelvin, KELVIN_MIN, KELVIN_MAX);
        return {
          state: { ...state, power: true, look: { kind: "white", kelvin } },
          writes: [...wake(state), color(white(kelvin))]
        };
      }
      case "effect": {
        const id = byte(command.id);
        const previous = state.look.kind === "effect" ? state.look.speed : 50;
        const speed = percent(command.speed ?? previous);
        const writes = [...wake(state), write([126, 5, 3, id, 6, 255, 255, 0, 239])];
        if (command.speed !== void 0) {
          writes.push(write([126, 4, 2, speed, 255, 255, 255, 0, 239], { coalesce: "speed" }));
        }
        const level = command.brightness === void 0 ? state.brightness : percent(command.brightness);
        if (command.brightness !== void 0) writes.push(brightness(level));
        return { state: { ...state, power: true, brightness: level, look: { kind: "effect", id, speed } }, writes };
      }
      case "raw":
        return { state, writes: [write(parseHex(command.hex), { verified: false })] };
      default:
        throw new Error(`${info.name} : commande « ${command.type} » non prise en charge`);
    }
  }
  var magicLightBar = {
    info,
    match(ad) {
      const found = (confidence) => ({ driverId: info.id, confidence, mac: null, productId: null });
      if (/^(MELK|ELK-|MODELX)/i.test(ad.name ?? "")) return found("certain");
      return ad.serviceUUIDs?.some((uuid) => /^(0000)?fff0(-|$)/i.test(uuid)) ? found("possible") : null;
    },
    encode,
    // Format des réponses FFF4 inconnu : elles restent visibles telles quelles dans le sniffer.
    decode: () => null
  };

  // drivers/zengge-lednetwf.ts
  var EFFECT_NAMES = [
    "Fondu 7 couleurs",
    "Rouge graduel",
    "Vert graduel",
    "Bleu graduel",
    "Jaune graduel",
    "Violet graduel",
    "Cyan graduel",
    "Blanc graduel",
    "Fondu rouge/vert",
    "Fondu rouge/bleu",
    "Fondu vert/bleu",
    "Strobe 7 couleurs",
    "Strobe rouge",
    "Strobe vert",
    "Strobe bleu",
    "Strobe jaune",
    "Strobe cyan",
    "Strobe violet",
    "Strobe blanc",
    "Saut 7 couleurs"
  ];
  var FIRST_EFFECT = 37;
  var LAST_EFFECT = FIRST_EFFECT + EFFECT_NAMES.length - 1;
  var info2 = {
    id: "zengge-lednetwf",
    name: "Ruban Zengge LEDnetWF",
    icon: "light.strip.2.fill",
    gatt: { write: "FF01", notify: "FF02", writeType: "withResponse", minIntervalMs: 40 },
    commands: [
      "connect",
      "syncClock",
      "query",
      "power",
      "color",
      "brightness",
      "white",
      "effect",
      "candle",
      "readSchedules",
      "setSchedule",
      "deleteSchedule",
      "purgeSchedules",
      "resetSchedules",
      "raw"
    ],
    unverifiedCommands: [],
    effects: EFFECT_NAMES.map((name, i) => ({ id: FIRST_EFFECT + i, name })),
    effectIdRange: [FIRST_EFFECT, LAST_EFFECT],
    schedules: { slots: 6, actions: ["on", "off", "color", "effect"], readable: true, once: true }
  };
  function frame(seq, payload, read = false) {
    const length = payload.length + 1;
    return [
      0,
      seq & 255,
      128,
      0,
      length >> 8,
      length & 255,
      length + 1 & 255,
      read ? 10 : 11,
      ...payload,
      sum8(payload)
    ];
  }
  var FASTEST = 1;
  var SLOWEST = 35;
  var speedToByte = (speed) => Math.round(SLOWEST - (speed - 1) / 99 * (SLOWEST - FASTEST));
  var byteToSpeed = (value) => percent(1 + (SLOWEST - value) / (SLOWEST - FASTEST) * 99);
  function lookPayload({ look, rgb, brightness: brightness2 }) {
    switch (look.kind) {
      case "color":
      case "white": {
        const c = scale(look.kind === "white" ? kelvinToRgb(look.kelvin) : rgb, brightness2);
        return [49, c.r, c.g, c.b, 0, 0, 15];
      }
      case "effect":
        return [56, look.id, speedToByte(look.speed), brightness2];
      case "candle":
        return [57, 209, rgb.r, rgb.g, rgb.b, 101 - look.speed, brightness2, look.amplitude];
    }
  }
  function echoKey(payload) {
    if (payload[0] === 49) return `rgb ${toHex(payload.slice(1, 4))}`;
    return payload[0] === 56 ? `effect ${payload[1]}` : null;
  }
  var MAX_PENDING_ECHOES = 8;
  function normalize(r, g, b) {
    const peak = Math.max(r, g, b, 1);
    const full = (v) => byte(v * 255 / peak);
    return { rgb: { r: full(r), g: full(g), b: full(b) }, brightness: percent(peak / 255 * 100) };
  }
  var READ_STATE = [129, 138, 139];
  var READ_CLOCK = [17, 26, 27, 15];
  var READ_TABLE = [34, 42, 43, 15];
  var SLOTS = 6;
  var SLOT_SIZE = 14;
  var YES = 240;
  var NO = 15;
  var STATIC_COLOR = 97;
  var EMPTY_SLOT = [NO, ...Array(SLOT_SIZE - 1).fill(0)];
  var clockPayload = (now) => {
    const t = clockFields(now);
    return [16, 20, t.year, t.month, t.day, t.hour, t.minute, t.second, t.weekday, 0, 15];
  };
  var tablePayload = (slots) => [33, ...slots.flat(), 0, 240];
  var replace = (slots, slot, bytes) => slots.map((old, i) => i === slot ? bytes : old);
  var isEmpty = (slot) => slot[0] !== YES && slot.slice(1).every((b) => b === 0);
  function actionBytes(action, previous) {
    switch (action.kind) {
      case "on":
        return [0, 0, 0, 0, 0, YES];
      case "off":
        return [0, 0, 0, 0, 0, NO];
      case "color": {
        const c = scale(action, percent(action.brightness));
        return [STATIC_COLOR, c.r, c.g, c.b, 0, YES];
      }
      case "effect":
        return [clamp(action.id, FIRST_EFFECT, LAST_EFFECT), speedToByte(percent(action.speed)), 0, 0, 0, YES];
      case "other":
        if (!previous) throw new Error("Action inconnue");
        return previous.slice(8);
    }
  }
  function slotBytes(input, now, previous) {
    const [hour, minute, days] = [clamp(input.hour, 0, 23), clamp(input.minute, 0, 59), clamp(input.days, 0, 127)];
    let date = [0, 0, 0];
    if (days === 0) {
      const next = new Date(now);
      next.setHours(hour, minute, 0, 0);
      if (next.getTime() <= now) next.setDate(next.getDate() + 1);
      const t = clockFields(next.getTime());
      date = [t.year, t.month, t.day];
    }
    return [input.enabled ? YES : NO, ...date, hour, minute, 0, days << 1, ...actionBytes(input.action, previous)];
  }
  function readSlot(bytes, slot) {
    const [flag, year, month, day, hour, minute, , mask, mode, a, b, c] = bytes;
    const two = (n) => String(n).padStart(2, "0");
    const action = () => {
      if (bytes[13] === NO) return { kind: "off" };
      if (mode === 0) return { kind: "on" };
      if (mode === STATIC_COLOR) {
        const { rgb, brightness: brightness2 } = normalize(a, b, c);
        return { kind: "color", ...rgb, brightness: brightness2 };
      }
      if (mode >= FIRST_EFFECT && mode <= LAST_EFFECT && a >= FASTEST && a <= SLOWEST) return { kind: "effect", id: mode, speed: byteToSpeed(a) };
      return { kind: "other" };
    };
    return {
      slot,
      enabled: flag === YES,
      hour,
      minute,
      days: mask >> 1,
      date: year || month || day ? `20${two(year)}-${two(month)}-${two(day)}` : null,
      action: action()
    };
  }
  var readSlots = (slots) => slots.flatMap((bytes, slot) => isEmpty(bytes) ? [] : [readSlot(bytes, slot)]);
  function isExpired(slot, now) {
    const [, year, month, day, hour, minute, second, mask] = slot;
    if (mask >> 1 !== 0 || month < 1 || month > 12 || day < 1 || day > 31) return false;
    return new Date(2e3 + year, month - 1, day, hour, minute, second).getTime() + 6e4 < now;
  }
  function encode2(state, command) {
    const send = (next, payload, { read = false, coalesce = null } = {}) => ({
      state: { ...next, seq: state.seq + 1 & 255 },
      writes: [write(frame(state.seq, payload, read), { coalesce })]
    });
    const sequence = (next, payloads) => ({
      state: { ...next, seq: state.seq + payloads.length & 255 },
      writes: payloads.map(([payload, read], i) => write(frame(state.seq + i, payload, read)))
    });
    const store = (slots, now) => sequence(
      {
        ...state,
        slots,
        schedules: readSlots(slots),
        expiredSchedules: [],
        schedulesConfirmed: false,
        pendingTables: (state.pendingTables ?? 0) + 1,
        ...now === void 0 ? {} : { clock: { setAt: now, driftSeconds: null } }
      },
      [
        ...now === void 0 ? [] : [[clockPayload(now), false]],
        [tablePayload(slots), false],
        [READ_TABLE, true],
        ...now === void 0 ? [] : [[READ_CLOCK, true]]
      ]
    );
    const known = () => {
      if (!state.slots) throw new Error("Horaires de l’appareil pas encore lus : touchez « Relire »");
      return state.slots;
    };
    const show = (change) => {
      const next = { ...state, ...change, power: true };
      const payload = lookPayload(next);
      const key = echoKey(payload);
      if (key) next.pendingEchoes = [...state.pendingEchoes ?? [], key].slice(-MAX_PENDING_ECHOES);
      return send(next, payload, { coalesce: "look" });
    };
    switch (command.type) {
      case "connect":
        return sequence(
          {
            ...state,
            power: null,
            lastPower: state.power ?? state.lastPower ?? null,
            pendingEchoes: [],
            clock: { setAt: command.now, driftSeconds: null },
            schedulesConfirmed: false,
            pendingTables: 1,
            partial: "",
            expiredSchedules: [],
            purgeTried: []
          },
          [[READ_STATE, true], [clockPayload(command.now), false], [READ_CLOCK, true], [READ_TABLE, true]]
        );
      case "query":
        return send(state, READ_STATE, { read: true });
      case "syncClock":
        return sequence(
          { ...state, clock: { setAt: command.now, driftSeconds: null } },
          [[clockPayload(command.now), false], [READ_CLOCK, true]]
        );
      case "readSchedules":
        return sequence({ ...state, pendingTables: 1, partial: "" }, [[READ_TABLE, true]]);
      case "setSchedule": {
        const slots = known();
        const slot = command.schedule.slot ?? slots.findIndex(isEmpty);
        if (!slots[slot]) throw new Error(`Mémoire pleine : ${SLOTS} horaires au maximum, supprimez-en un`);
        return store(replace(slots, slot, slotBytes(command.schedule, command.now, slots[slot])), command.now);
      }
      case "deleteSchedule":
        return store(replace(known(), clamp(command.slot, 0, SLOTS - 1), EMPTY_SLOT));
      case "purgeSchedules": {
        const expired = new Set((state.expiredSchedules ?? []).map((s) => s.slot));
        if (!state.slots || expired.size === 0) return { state, writes: [] };
        const result = store(state.slots.map((slot, i) => expired.has(i) ? EMPTY_SLOT : slot));
        const tried = state.slots.filter((_, i) => expired.has(i)).map(toHex);
        return { ...result, state: { ...result.state, purgeTried: [...state.purgeTried ?? [], ...tried] } };
      }
      case "resetSchedules":
        return store(Array(SLOTS).fill(EMPTY_SLOT));
      case "power":
        return send({ ...state, power: command.on }, [59, command.on ? 35 : 36, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]);
      case "color":
        return show({ rgb: { r: byte(command.r), g: byte(command.g), b: byte(command.b) }, look: { kind: "color" } });
      case "brightness":
        return show({ brightness: percent(command.value) });
      case "white":
        return show({ look: { kind: "white", kelvin: clamp(command.kelvin, KELVIN_MIN, KELVIN_MAX) } });
      case "effect": {
        const previous = state.look.kind === "effect" ? state.look.speed : 50;
        const look = {
          kind: "effect",
          id: clamp(command.id, FIRST_EFFECT, LAST_EFFECT),
          speed: percent(command.speed ?? previous)
        };
        return show({ look, brightness: percent(command.brightness ?? state.brightness) });
      }
      case "candle": {
        const previous = state.look.kind === "candle" ? state.look : { speed: 50, amplitude: 2 };
        const look = {
          kind: "candle",
          speed: percent(command.speed ?? previous.speed),
          amplitude: clamp(command.amplitude ?? previous.amplitude, 1, 3)
        };
        return show({ look, brightness: percent(command.brightness ?? state.brightness) });
      }
      case "raw":
        return { state, writes: [write(parseHex(command.hex), { verified: false })] };
    }
  }
  var PAYLOAD = /"payload":"((?:[0-9a-f]{2})+)"/i;
  function decode(state, bytes, now = Date.now()) {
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
    if (!hex) return { ...state, partial: joined.length < 1024 ? joined : "" };
    return interpret({ ...state, partial: "" }, parseHex(hex), now) ?? { ...state, partial: "" };
  }
  function interpret(state, p, now) {
    if (p[0] === 15 && p[1] === 17 && p[2] === 20 && p.length >= 9) {
      const device = new Date(2e3 + p[3], p[4] - 1, p[5], p[6], p[7], p[8]).getTime();
      return { ...state, clock: { setAt: state.clock?.setAt ?? null, driftSeconds: Math.round((device - now) / 1e3) } };
    }
    if (p[0] === 15 && p[1] === 34) {
      const slots = Array.from({ length: SLOTS }, (_, i) => p.slice(2 + i * SLOT_SIZE, 2 + (i + 1) * SLOT_SIZE));
      if (slots.some((slot) => slot.length !== SLOT_SIZE || slot[0] !== YES && slot[0] !== NO)) return null;
      const pendingTables = Math.max(0, (state.pendingTables ?? 1) - 1);
      if (pendingTables > 0) return { ...state, pendingTables };
      const expiredSchedules = readSlots(slots).filter(
        ({ slot }) => isExpired(slots[slot], now) && !state.purgeTried?.includes(toHex(slots[slot]))
      );
      return { ...state, pendingTables, slots, schedules: readSlots(slots), schedulesConfirmed: true, expiredSchedules };
    }
    if (p.length !== 14 || p[0] !== 129 || sum8(p.slice(0, 13)) !== p[13]) return null;
    const next = { ...state, power: p[2] === 35 ? true : p[2] === 36 ? false : state.power };
    const mode = p[3];
    const value = p[5];
    const pending = state.pendingEchoes ?? [];
    const echo = pending.indexOf(mode === 97 ? `rgb ${toHex(p.slice(6, 9))}` : `effect ${mode}`);
    if (echo >= 0) return { ...next, pendingEchoes: pending.slice(echo + 1) };
    if (mode >= FIRST_EFFECT && mode <= LAST_EFFECT) {
      if (state.look.kind === "effect" && state.look.id === mode) return next;
      const speed = value >= FASTEST && value <= SLOWEST ? byteToSpeed(value) : 50;
      return { ...next, look: { kind: "effect", id: mode, speed } };
    }
    if (mode === 97) {
      const [r, g, b] = [p[6], p[7], p[8]];
      const sent = lookPayload(state);
      const unchanged = sent[0] === 49 && sent[1] === r && sent[2] === g && sent[3] === b;
      if (unchanged || r + g + b === 0) return next;
      return { ...next, ...normalize(r, g, b), look: { kind: "color" } };
    }
    return next;
  }
  var zenggeLednetwf = {
    info: info2,
    match(ad) {
      const name = ad.name ?? "";
      const data = ad.manufacturerData ?? [];
      const zenggeId = data[1] === 90;
      if (/^IOTBT/i.test(name)) return null;
      if (!zenggeId && !/^LEDnetWF/i.test(name)) return null;
      const full = zenggeId && data.length >= 29;
      return {
        driverId: info2.id,
        confidence: "certain",
        mac: full ? toHex(data.slice(4, 10)).replaceAll(" ", ":") : null,
        productId: full ? data[10] << 8 | data[11] : null
      };
    },
    encode: encode2,
    decode
  };

  // self-test.ts
  function selfTest() {
    const failures = [];
    const check = (name, expected, actual) => {
      try {
        const got = actual();
        if (got !== expected) failures.push(`${name} : attendu ${expected}, obtenu ${got}`);
      } catch (error) {
        failures.push(`${name} : ${String(error)}`);
      }
    };
    const sent = (driver2, command, seq = 0) => () => driver2.encode({ ...initialState(), seq }, command).writes.map((w) => toHex(w.bytes)).join(" | ");
    check("barre ON", "7e 04 04 f0 00 01 ff 00 ef", sent(magicLightBar, { type: "power", on: true }));
    check("barre effet", "7e 05 03 01 06 ff ff 00 ef", sent(magicLightBar, { type: "effect", id: 1 }));
    check(
      "ruban ON",
      "00 38 80 00 00 0d 0e 0b 3b 23 00 00 00 00 00 00 00 00 00 00 5e",
      sent(zenggeLednetwf, { type: "power", on: true }, 56)
    );
    check(
      "ruban rouge",
      "00 23 80 00 00 08 09 0b 31 ff 00 00 00 00 0f 3f",
      sent(zenggeLednetwf, { type: "color", r: 255, g: 0, b: 0 }, 35)
    );
    check("fuzzer", "01 02 | 01 00", () => planFuzz({ base: "01 00", indices: [1], mode: { kind: "list", values: [2] }, delayMs: 100 }).map((step) => toHex(step.bytes)).join(" | "));
    return { ok: failures.length === 0, failures };
  }

  // software-effects.ts
  var softwareEffects = [
    { id: "breathe", name: "Respiration", usesColor: true, slowestMs: 12e3, fastestMs: 1500 },
    { id: "rainbow", name: "Arc-en-ciel", usesColor: false, slowestMs: 6e4, fastestMs: 3e3 },
    { id: "wave", name: "Vague", usesColor: false, slowestMs: 6e4, fastestMs: 3e3 },
    { id: "fire", name: "Feu", usesColor: false, slowestMs: 8e3, fastestMs: 1500 }
  ];
  var wave = (cycles) => Math.sin(cycles * 2 * Math.PI);
  function hue(turns) {
    const channel = (offset) => {
      const k = ((turns + offset) % 1 + 1) % 1;
      return byte(255 * Math.min(1, Math.max(0, Math.abs(k * 6 - 3) - 1)));
    };
    return { r: channel(0), g: channel(2 / 3), b: channel(1 / 3) };
  }
  function renderEffect(id, { phase, rgb, index: index2, count }) {
    switch (id) {
      case "breathe":
        return scale(rgb, 52.5 - 47.5 * Math.cos(phase * 2 * Math.PI));
      // 5 à 100 %, jamais éteint
      case "rainbow":
        return hue(phase);
      case "wave":
        return hue(phase + index2 / Math.max(1, count));
      case "fire": {
        const level = 0.65 + 0.2 * wave(3 * phase + index2 * 0.37) + 0.15 * wave(4.1 * phase + index2 * 0.71);
        return { r: byte(255 * level), g: byte(95 * level * level), b: byte(8 * level) };
      }
      default:
        throw new Error(`Effet inconnu : ${id}`);
    }
  }

  // index.ts
  var apiVersion = 1;
  var registry = [zenggeLednetwf, magicLightBar];
  var drivers = registry.map((driver2) => driver2.info);
  function driver(id) {
    const found = registry.find((d) => d.info.id === id);
    if (!found) throw new Error(`Pilote inconnu : ${id}`);
    return found;
  }
  function match(ad) {
    for (const candidate of registry) {
      const result = candidate.match(ad);
      if (result) return result;
    }
    return null;
  }
  var encode3 = (driverId, state, command) => driver(driverId).encode(state ?? initialState(), command);
  var decode2 = (driverId, state, bytes) => driver(driverId).decode(state ?? initialState(), bytes);
  var lab = { applyChecksum, planFuzz };
  return __toCommonJS(index_exports);
})();
