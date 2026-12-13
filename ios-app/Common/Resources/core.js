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
    calibrate: () => calibrate,
    clamp: () => clamp,
    clockFields: () => clockFields,
    effectList: () => effectList,
    initialState: () => initialState,
    kelvinToRgb: () => kelvinToRgb,
    parseHex: () => parseHex,
    percent: () => percent,
    scale: () => scale,
    simple: () => simple,
    sum8: () => sum8,
    toHex: () => toHex,
    toHsv: () => toHsv,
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
  function calibrate(rgb, { calibration: c }) {
    if (!c) return rgb;
    const out = (k) => byte(c.white[k] * (rgb.r * c.red[k] + rgb.g * c.green[k] + rgb.b * c.blue[k]) / 1e4);
    return { r: out("r"), g: out("g"), b: out("b") };
  }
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
  function toHsv({ r, g, b }) {
    const max = Math.max(r, g, b);
    const range = max - Math.min(r, g, b);
    const sector = range === 0 ? 0 : max === r ? ((g - b) / range + 6) % 6 : max === g ? (b - r) / range + 2 : (r - g) / range + 4;
    return { h: Math.round(sector * 60) % 360, s: max === 0 ? 0 : Math.round(range / max * 100), v: Math.round(max / 255 * 100) };
  }
  function simple(protocol) {
    const { query, effects = [], match: match2, decode: decode2 } = protocol;
    const range = protocol.effectIdRange ?? [Math.min(...effects.map((e) => e.id)), Math.max(...effects.map((e) => e.id))];
    const tested = [
      "power",
      ...protocol.color ? ["color"] : [],
      ...protocol.color || protocol.white ? ["white"] : [],
      "brightness",
      ...protocol.effect ? ["effect"] : []
    ];
    const send = (bytes, coalesce = null) => write(bytes, { coalesce, verified: false });
    function paint(next, state) {
      const { look, rgb, brightness: level } = next;
      if (look.kind === "effect" && protocol.effect) return protocol.effect(look.id, look.speed, level, state).map((bytes, i) => send(bytes, `effect${i}`));
      if (look.kind === "white" && protocol.white) return [send(protocol.white(look.kelvin, level, state), "color")];
      if (!protocol.color) return [];
      return [send(protocol.color(calibrate(look.kind === "white" ? kelvinToRgb(look.kelvin) : rgb, next), level, state), "color")];
    }
    function power(on, state) {
      if (protocol.power) return [send(protocol.power(on))];
      return on ? paint(state, state) : [send(protocol.color({ r: 0, g: 0, b: 0 }, 100, state))];
    }
    function show(state, change, writes) {
      const next = { ...state, ...change, power: true };
      const wake = state.power === false && protocol.power ? power(true, state) : [];
      return { state: next, writes: [...wake, ...writes ?? paint(next, state)] };
    }
    function encode2(state, command) {
      if (command.type !== "raw" && command.type !== "connect" && command.type !== "query" && !tested.includes(command.type)) {
        throw new Error(`Commande « ${command.type} » non prise en charge`);
      }
      switch (command.type) {
        case "connect":
          return { state: { ...state, power: null, lastPower: state.power ?? state.lastPower ?? null }, writes: query ? [send(query)] : [] };
        case "query":
          return { state, writes: query ? [send(query)] : [] };
        case "power":
          return { state: { ...state, power: command.on }, writes: power(command.on, state) };
        case "color":
          return show(state, { rgb: { r: byte(command.r), g: byte(command.g), b: byte(command.b) }, look: { kind: "color" } });
        case "white":
          return show(state, { look: { kind: "white", kelvin: clamp(command.kelvin, KELVIN_MIN, KELVIN_MAX) } });
        case "brightness": {
          const brightness = percent(command.value);
          return show(state, { brightness }, protocol.brightness && [send(protocol.brightness(brightness), "brightness")]);
        }
        case "effect": {
          const speed = percent(command.speed ?? (state.look.kind === "effect" ? state.look.speed : 50));
          const brightness = percent(command.brightness ?? state.brightness);
          const next = show(state, { brightness, look: { kind: "effect", id: clamp(command.id, ...range), speed } });
          if (command.brightness !== void 0 && protocol.brightness) next.writes.push(send(protocol.brightness(brightness), "brightness"));
          return next;
        }
        case "raw":
          return { state, writes: [send(parseHex(command.hex))] };
        default:
          throw new Error(`Commande « ${command.type} » non prise en charge`);
      }
    }
    return {
      commands: ["connect", ...query ? ["query"] : [], ...tested, "raw"],
      unverifiedCommands: tested,
      ...protocol.effect ? { effects, effectIdRange: range } : {},
      ...match2 ? { match: match2 } : {},
      ...decode2 ? { decode: decode2 } : {},
      encode: encode2
    };
  }
  var effectList = (first, names) => names.map((name, i) => ({ id: first + i, name }));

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
  var MAX_PAIRS = 2e4;
  function planFuzz(config) {
    const delay = (ms) => clamp(ms, 20, 6e4);
    const base = parseHex(config.base);
    const seal = (bytes) => config.checksum ? applyChecksum(bytes, config.checksum) : bytes;
    if (seal(base).length > MAX_FRAME) throw new Error(`Trame trop longue (${MAX_FRAME} octets maximum)`);
    if (config.indices.length === 0) throw new Error("Aucun octet sélectionné");
    const range = (first, last) => {
      const [from, to] = [byte(first), byte(last)];
      if (from > to) throw new RangeError("Balayage : début supérieur à la fin");
      return Array.from({ length: to - from + 1 }, (_, i) => from + i);
    };
    const valuesFor = (original, mode = config.mode) => {
      if (mode.kind === "list") return [...new Set(mode.values.flatMap((v) => Array.isArray(v) ? range(...v) : byte(v)))];
      if (mode.kind === "bits") return Array.from({ length: 8 }, (_, bit) => original ^ 1 << bit);
      return range(mode.from ?? 0, mode.to ?? 255);
    };
    const steps = (config.init ?? []).map(({ hex, delayMs }) => ({
      kind: "init",
      bytes: parseHex(hex),
      delayAfterMs: delay(delayMs)
    }));
    const positions = [...new Set(config.indices)];
    for (const position of positions) {
      index(position, base.length - 1, "Octet");
      if (config.checksum && config.checksum.algorithm.kind !== "none" && config.checksum.at === position) {
        throw new Error(`L'octet ${position} contient le checksum : il serait recalculé à chaque essai`);
      }
    }
    const restore = { kind: "restore", bytes: seal(base), delayAfterMs: delay(config.restoreDelayMs ?? config.delayMs) };
    if (config.second) {
      if (positions.length !== 2) throw new Error("Choisissez exactement 2 octets à combiner");
      const [a, b] = positions;
      const [first, second] = [valuesFor(base[a]), valuesFor(base[b], config.second)];
      if (first.length * second.length > MAX_PAIRS) {
        throw new Error(`${first.length * second.length} combinaisons, ${MAX_PAIRS} au maximum : réduisez les plages`);
      }
      for (const value of first) {
        for (const value2 of second) {
          const probe = [...base];
          probe[a] = value;
          probe[b] = value2;
          steps.push({ kind: "probe", bytes: seal(probe), delayAfterMs: delay(config.delayMs), index: a, value, index2: b, value2 });
        }
      }
      return [...steps, restore];
    }
    for (const position of positions) {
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
      steps.push(restore);
    }
    return steps;
  }

  // formulas.ts
  function build(tokens, values) {
    if (!Array.isArray(tokens) || tokens.length === 0 || tokens.length > MAX_FRAME) throw new Error(`Une trame contient de 1 à ${MAX_FRAME} octets`);
    const bytes = [];
    const full = (value) => byte(percent(value) * 255 / 100);
    for (const token of tokens) {
      if (typeof token === "number") bytes.push(byte(token));
      else if (typeof token === "object" && token) {
        if (token.algorithm.kind === "none") throw new Error("Choisissez un type de checksum");
        const from = token.from ?? 0;
        if (from >= bytes.length) throw new Error("Le checksum doit suivre les octets qu’il couvre");
        bytes.push(checksum(bytes.slice(from), token.algorithm));
      } else {
        switch (token) {
          case "r":
          case "g":
          case "b":
          case "effect":
            bytes.push(byte(values[token]));
            break;
          case "brightness":
          case "speed":
            bytes.push(percent(values[token]));
            break;
          case "brightness255":
            bytes.push(full(values.brightness));
            break;
          case "speed255":
            bytes.push(full(values.speed));
            break;
          case "seq":
            bytes.push((values.seq ?? 0) & 255);
            break;
          default:
            throw new Error(`Bloc inconnu : ${String(token)}`);
        }
      }
    }
    return bytes;
  }
  function withFormulas(base, formulas) {
    const { setPowerOn, setPowerOff, setColor, setBrightness, setEffect } = formulas;
    const native = (type) => base?.commands?.includes(type) ?? false;
    const added = [
      ...setColor || setPowerOn && setPowerOff ? ["power"] : [],
      ...setColor ? ["color", "white", "brightness"] : [],
      ...setBrightness ? ["brightness"] : [],
      ...setEffect ? ["effect"] : [],
      "raw"
    ];
    const dims = !setBrightness && !native("brightness") && !setColor?.some((t) => t === "brightness" || t === "brightness255");
    function encode2(state, command) {
      const send = (next, tokens, coalesce, rgb = next.rgb) => {
        const look = next.look.kind === "effect" ? next.look : { id: 0, speed: 50 };
        const bytes = build(tokens, { ...rgb, brightness: next.brightness, speed: look.speed, effect: look.id, seq: next.seq });
        const wake = state.power === false && command.type !== "power" && (setPowerOn || native("power")) ? encode2(state, { type: "power", on: true }) : null;
        return {
          state: { ...next, seq: (wake?.state.seq ?? next.seq) + (tokens.includes("seq") ? 1 : 0) & 255 },
          // Le compteur a pu avancer avec l'allumage.
          writes: wake ? [...wake.writes, write(build(tokens, { ...rgb, brightness: next.brightness, speed: look.speed, effect: look.id, seq: wake.state.seq }), { coalesce })] : [write(bytes, { coalesce })]
        };
      };
      const shown = (state2) => {
        const { look, rgb, brightness } = state2;
        const color = calibrate(look.kind === "white" ? kelvinToRgb(look.kelvin) : rgb, state2);
        return dims ? scale(color, brightness) : color;
      };
      const paint = (next) => send(next, setColor, "color", shown(next));
      switch (command.type) {
        case "power": {
          const tokens = command.on ? setPowerOn : setPowerOff;
          const next = { ...state, power: command.on };
          if (tokens) return send(next, tokens, null);
          if (native("power") || !setColor) break;
          return send(next, setColor, null, command.on ? shown(state) : { r: 0, g: 0, b: 0 });
        }
        case "color":
          if (!setColor) break;
          return paint({ ...state, power: true, rgb: { r: byte(command.r), g: byte(command.g), b: byte(command.b) }, look: { kind: "color" } });
        case "white":
          if (!setColor || native("white")) break;
          return paint({ ...state, power: true, look: { kind: "white", kelvin: clamp(command.kelvin, KELVIN_MIN, KELVIN_MAX) } });
        case "brightness": {
          const next = { ...state, power: true, brightness: percent(command.value) };
          if (setBrightness) return send(next, setBrightness, "brightness");
          if (native("brightness") || !setColor) break;
          if (state.look.kind === "effect") return setEffect ? send(next, setEffect, "effect") : { state: next, writes: [] };
          return paint(next);
        }
        case "effect": {
          if (!setEffect) break;
          const speed = percent(command.speed ?? (state.look.kind === "effect" ? state.look.speed : 50));
          const brightness = percent(command.brightness ?? state.brightness);
          return send({ ...state, power: true, brightness, look: { kind: "effect", id: byte(command.id), speed } }, setEffect, "effect");
        }
        case "raw":
          if (native("raw")) break;
          return { state, writes: [write(parseHex(command.hex), { verified: false })] };
      }
      if (!base || !native(command.type)) throw new Error(`Commande « ${command.type} » non prise en charge`);
      return base.encode(state, command);
    }
    const known = base?.effects ?? [];
    const named = formulas.effects ?? [];
    return {
      ...base,
      commands: [.../* @__PURE__ */ new Set([...base?.commands ?? [], ...added])],
      effects: [...known.filter((effect) => !named.some(({ id }) => id === effect.id)), ...named].sort((a, b) => a.id - b.id),
      ...setEffect ? { effectIdRange: [0, 255] } : {},
      encode: encode2
    };
  }
  var buildFrame = (tokens, values) => build(tokens, { ...initialState().rgb, brightness: 100, speed: 50, effect: 0, seq: 0, ...values });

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
  var kit = { ...bytes_exports, build };
  var driver;
  function current() {
    if (!driver) throw new TypeError("Aucun pilote chargé");
    return driver;
  }
  function install(candidate, formulas) {
    if (formulas) candidate = withFormulas(candidate, formulas);
    if (typeof candidate?.encode !== "function") throw new TypeError("Le code doit définir « const driver = { commands, encode, … } »");
    if (!Array.isArray(candidate.commands) || !candidate.commands.includes("power")) {
      throw new TypeError(formulas ? "Il manque les trames ON et OFF, ou une formule de couleur" : "« commands » doit être une liste contenant au moins « power »");
    }
    driver = candidate;
  }
  function describe() {
    const { commands, unverifiedCommands = [], effects = [], effectIdRange, schedules = null, match: match2 } = current();
    const ids = effects.map((effect) => effect.id);
    return {
      commands,
      unverifiedCommands,
      effects,
      effectIdRange: effectIdRange ?? (ids.length ? [Math.min(...ids), Math.max(...ids)] : []),
      schedules,
      matches: typeof match2 === "function"
    };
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
  var lab = { applyChecksum, buildFrame, planFuzz };
  return __toCommonJS(index_exports);
})();
