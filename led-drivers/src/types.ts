export type RGB = { r: number; g: number; b: number };

export type Look =
  | { kind: 'color' }
  | { kind: 'white'; kelvin: number }
  | { kind: 'effect'; id: number; speed: number }
  | { kind: 'candle'; speed: number; amplitude: number };

export type ScheduleAction =
  | { kind: 'on' }
  | { kind: 'off' }
  | ({ kind: 'color'; brightness: number } & RGB)
  | { kind: 'effect'; id: number; speed: number }
  /** Écrite par une autre app, non reconnue : conservée telle quelle. */
  | { kind: 'other' };

/** Horaire gardé dans la mémoire du contrôleur : il s'exécute sans l'iPhone. */
export interface Schedule {
  slot: number;
  enabled: boolean;
  hour: number;
  minute: number;
  /** Bit 0 = lundi … bit 6 = dimanche. 0 = une seule fois. */
  days: number;
  /** « AAAA-MM-JJ » pour un horaire unique. */
  date: string | null;
  action: ScheduleAction;
}
/** Sans `slot` : nouvel horaire. */
export type ScheduleInput = Omit<Schedule, 'slot' | 'date'> & { slot?: number | null };

export interface Clock {
  /** Dernière mise à l'heure envoyée, ms epoch. */
  setAt: number | null;
  /** Écart relevé avec l'iPhone ; null tant que l'appareil n'a pas répondu. */
  driftSeconds: number | null;
}

/** État sérialisable d'un appareil. L'app le conserve, il survit donc à un rechargement du cœur. */
/** Pourcentages par canal : `white` dose chaque canal, `red`, `green` et `blue` disent ce qu'allume chaque primaire. */
export interface Calibration {
  white: RGB;
  red: RGB;
  green: RGB;
  blue: RGB;
}

export interface DeviceState {
  seq: number;
  /** null = inconnu (pas encore lu ni commandé). */
  power: boolean | null;
  /** Dernier état connu avant une reconnexion, pour l'affichage seulement. */
  lastPower?: boolean | null;
  /** 1 à 100. */
  brightness: number;
  /** Couleur choisie, avant application de la luminosité. */
  rgb: RGB;
  /** Étalonnage des couleurs de cette lampe. Fourni par l'app à chaque commande ; absent = aucune correction. */
  calibration?: Calibration | null;
  look: Look;
  /** Apparences envoyées dont l'appareil n'a pas encore renvoyé l'écho, de la plus ancienne à la plus récente. */
  pendingEchoes?: string[];
  clock?: Clock;
  /** Absent : mémoire de l'appareil pas encore lue. */
  schedules?: Schedule[];
  /** true : relus dans l'appareil. false : seulement envoyés. */
  schedulesConfirmed?: boolean;
  /** Mémoire brute des horaires, réécrite en entier à chaque changement. */
  slots?: number[][];
  /** Lectures d'horaires demandées et pas encore reçues. */
  pendingTables?: number;
  /** Horaires uniques déjà passés, à supprimer avec `purgeSchedules`. */
  expiredSchedules?: Schedule[];
  /** Emplacements que l'appareil a déjà refusé d'effacer depuis la connexion. */
  purgeTried?: string[];
  /** Début d'une réponse reçue en plusieurs notifications. */
  partial?: string;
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
  | { type: 'readSchedules' }
  | { type: 'setSchedule'; now: number; schedule: ScheduleInput }
  | { type: 'deleteSchedule'; slot: number }
  /** Efface les horaires de `expiredSchedules`. */
  | { type: 'purgeSchedules' }
  /** Vide toute la mémoire d'horaires, même si elle n'a pas pu être lue. */
  | { type: 'resetSchedules' }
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
  confidence: 'certain' | 'possible';
  /** MAC publiée dans l'annonce, si l'appareil le fait : iOS ne la donne pas autrement. */
  mac: string | null;
  productId: number | null;
}

/** Partie du fichier de pilote remplie dans des champs sur l'iPhone. Voir `DriverFile` dans l'app. */
export interface Manifest {
  /** Lettres minuscules, chiffres et tirets. Ne change jamais : appareils et raccourcis le mémorisent. */
  id: string;
  name: string;
  brand: string;
  author: string;
  version: string;
  /** SF Symbol proposé par défaut. */
  icon: string;
  /** Début d'un mot du nom Bluetooth, sans tenir compte des majuscules. */
  keywords: string[];
  /** Services annoncés qui suggèrent ce pilote, sans certitude. */
  serviceUUIDs: string[];
  ble: {
    service: string;
    write: string;
    notify: string;
    writeMode: 'auto' | 'withResponse' | 'withoutResponse';
    intervalMs: number;
  };
}

/** L'objet `driver` que définit le code d'un pilote. Seuls `commands` et `encode` sont obligatoires. */
export interface Driver {
  commands: Command['type'][];
  /** Commandes à signaler « à tester » dans l'interface. */
  unverifiedCommands?: Command['type'][];
  effects?: { id: number; name: string }[];
  effectIdRange?: [number, number];
  schedules?: {
    slots: number;
    actions: ScheduleAction['kind'][];
    /** L'appareil peut renvoyer ses horaires. */
    readable: boolean;
    /** Accepte un horaire unique, sans jour de répétition. */
    once: boolean;
  };
  /** Pour ce que les mots-clés ne disent pas : données constructeur, MAC. */
  match?(ad: Advertisement): Match | null;
  encode(state: DeviceState, command: Command): { state: DeviceState; writes: (Partial<Write> & Pick<Write, 'bytes'>)[] };
  /** Nouvel état, ou null si la notification n'est pas un état reconnu. */
  decode?(state: DeviceState, bytes: number[], now?: number): DeviceState | null;
}
