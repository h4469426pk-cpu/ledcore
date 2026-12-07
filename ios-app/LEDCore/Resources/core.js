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
    check: () => check,
    decode: () => decode,
    describe: () => describe,
    encode: () => encode,
    install: () => install,
    kit: () => kit,
    lab: () => lab,
    match: () => match,
    renderEffect: () => renderEffect,
    softwareEffects: () => softwareEffects
  });

  // bytes.ts
  var bytes_exports = {};
  __export(bytes_exports, {
    KELVIN_MAX: () => KELVIN_MAX,
    KELVIN_MIN: () => KELVIN_MIN,
    MAX_FRAME: () => MAX_FRAME,
    byte: () => byte,
    clamp: () => clamp,
    clockFields: () => clockFields,
    initialState: () => initialState,
    kelvinToRgb: () => kelvinToRgb,
    parseHex: () => parseHex,
    percent: () => percent,
    scale: () => scale,
    sum8: () => sum8,
    toHex: () => toHex,
    write: () => write
  });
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
  var scale = (rgb, brightness) => ({
    r: byte(rgb.r * brightness / 100),
    g: byte(rgb.g * brightness / 100),
    b: byte(rgb.b * brightness / 100)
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

  // generic-fuzzer.ts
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
  var kit = { ...bytes_exports };
  var driver;
  function current() {
    if (!driver) throw new TypeError("Aucun pilote chargé");
    return driver;
  }
  function install(candidate) {
    if (typeof candidate?.encode !== "function") throw new TypeError("Le code doit définir « const driver = { commands, encode, … } »");
    if (!Array.isArray(candidate.commands) || !candidate.commands.includes("power")) {
      throw new TypeError("« commands » doit être une liste contenant au moins « power »");
    }
    driver = candidate;
  }
  function describe() {
    const { commands, unverifiedCommands = [], effects = [], effectIdRange, schedules = null } = current();
    const ids = effects.map((effect) => effect.id);
    return { commands, unverifiedCommands, effects, effectIdRange: effectIdRange ?? (ids.length ? [Math.min(...ids), Math.max(...ids)] : []), schedules };
  }
  function encode(state, command) {
    const result = current().encode(state ?? initialState(), command);
    if (!result?.state || typeof result.state !== "object" || !Array.isArray(result.writes)) {
      throw new TypeError(`« ${command.type} » : encode doit renvoyer { state, writes }`);
    }
    return {
      state: result.state,
      writes: result.writes.map((write2) => {
        const frame = write2?.bytes;
        if (!Array.isArray(frame) || frame.length === 0 || frame.length > MAX_FRAME || !frame.every((b) => Number.isInteger(b) && b >= 0 && b <= 255)) {
          throw new TypeError(`« ${command.type} » : une trame doit contenir des octets de 0 à 255`);
        }
        return write(frame, write2);
      })
    };
  }
  function decode(state, data) {
    const next = current().decode?.(state ?? initialState(), data) ?? null;
    if (next !== null && typeof next !== "object") throw new TypeError("decode doit renvoyer un état ou null");
    return next;
  }
  var match = (ad) => current().match?.(ad) ?? null;
  function check() {
    const { commands, effectIdRange, schedules } = describe();
    const now = Date.now();
    const action = { kind: schedules?.actions[0] ?? "on", r: 255, g: 0, b: 0, brightness: 50, id: effectIdRange[0] ?? 0, speed: 50 };
    const samples = {
      connect: [{ now }],
      syncClock: [{ now }],
      query: [{}],
      power: [{ on: true }, { on: false }],
      color: [{ r: 255, g: 0, b: 0 }, { r: 12, g: 34, b: 56 }],
      brightness: [{ value: 1 }, { value: 100 }],
      white: [{ kelvin: 2e3 }, { kelvin: 7e3 }],
      effect: [{ id: effectIdRange[0] ?? 0 }, { id: effectIdRange.at(-1) ?? 0, speed: 100, brightness: 50 }],
      candle: [{}, { speed: 50, brightness: 50, amplitude: 2 }],
      readSchedules: [{}],
      setSchedule: [{ now, schedule: { enabled: true, hour: 7, minute: 30, days: 127, action } }],
      deleteSchedule: [{ slot: 0 }],
      purgeSchedules: [{}],
      resetSchedules: [{}],
      raw: [{ hex: "01 02" }]
    };
    let state = initialState();
    const report = commands.map((type) => {
      if (!Object.hasOwn(samples, type)) throw new TypeError(`Commande inconnue dans « commands » : ${String(type)}`);
      const frames = samples[type].flatMap((fields) => {
        try {
          const result = encode(state, { type, ...fields });
          state = result.state;
          return result.writes.map((write2) => toHex(write2.bytes));
        } catch (error) {
          if (/Schedule/.test(type) && error instanceof Error && error.name === "Error") return [];
          throw error;
        }
      });
      return { command: type, frames };
    });
    for (const data of [[], [0], Array(20).fill(255)]) decode(state, data);
    for (const ad of [{}, { name: "LED", serviceUUIDs: ["FFF0"], manufacturerData: [0, 1, 2, 3] }]) match(ad);
    return report;
  }
  var lab = { applyChecksum, planFuzz };
  return __toCommonJS(index_exports);
})();
