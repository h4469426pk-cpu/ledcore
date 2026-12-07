export type RGB = { r: number; g: number; b: number };

export type Look =
  | { kind: 'color' }
  | { kind: 'white'; kelvin: number }
  | { kind: 'effect'; id: number; speed: number }
  | { kind: 'candle'; speed: number; amplitude: number };

/** État sérialisable d'un appareil. L'app le conserve, il survit donc à un rechargement du cœur. */
export interface DeviceState {
  seq: number;
  /** null = inconnu (pas encore lu ni commandé). */
  power: boolean | null;
  /** 1 à 100. */
  brightness: number;
  /** Couleur choisie, avant application de la luminosité. */
  rgb: RGB;
  look: Look;
  /** Apparences envoyées dont l'appareil n'a pas encore renvoyé l'écho, de la plus ancienne à la plus récente. */
  pendingEchoes?: string[];
}

/** Vitesses et luminosités en pourcentage (1 à 100, 100 = le plus rapide / le plus fort). `now` en ms epoch. */
export type Command =
  | { type: 'connect'; now: number }
  | { type: 'syncClock'; now: number }
  | { type: 'query' }
  | { type: 'power'; on: boolean }
  | { type: 'color'; r: number; g: number; b: number }
  | { type: 'brightness'; value: number }
  | { type: 'white'; kelvin: number }
  | { type: 'effect'; id: number; speed?: number; brightness?: number }
  | { type: 'candle'; speed?: number; brightness?: number; amplitude?: number }
  | { type: 'raw'; hex: string };

export interface Write {
  bytes: number[];
  /** Pause à respecter après cette écriture. */
  delayAfterMs: number;
  /**
   * Si non nul : retirer de la file les écritures en attente de même clé, puis ajouter celle-ci À LA FIN.
   * La remplacer sur place inverserait l'ordre par rapport à un effet envoyé entre-temps.
   */
  coalesce: string | null;
  /** false = trame pas encore confirmée sur ce type d'appareil. */
  verified: boolean;
}

export interface Encoded {
  state: DeviceState;
  writes: Write[];
}

/** Données d'annonce telles que CoreBluetooth les donne (identifiant constructeur inclus en tête). */
export interface Advertisement {
  name?: string | null;
  serviceUUIDs?: string[];
  manufacturerData?: number[] | null;
}

export interface Match {
  driverId: string;
  confidence: 'certain' | 'possible';
  /** MAC publiée dans l'annonce, si l'appareil le fait : iOS ne la donne pas autrement. */
  mac: string | null;
  productId: number | null;
}

export interface DriverInfo {
  id: string;
  name: string;
  gatt: {
    write: string;
    notify: string;
    writeType: 'withResponse' | 'withoutResponse';
    minIntervalMs: number;
  };
  commands: Command['type'][];
  /** Commandes à signaler « à tester » dans l'interface. */
  unverifiedCommands: Command['type'][];
  effects: { id: number; name: string }[];
  effectIdRange: [number, number];
}

export interface Driver {
  info: DriverInfo;
  match(ad: Advertisement): Match | null;
  encode(state: DeviceState, command: Command): Encoded;
  /** Nouvel état, ou null si la notification n'est pas un état reconnu. */
  decode(state: DeviceState, bytes: number[]): DeviceState | null;
}
