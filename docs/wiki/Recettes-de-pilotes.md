# Recettes de pilotes

Des morceaux à copier dans votre pilote. Les trames sont des exemples : **remplacez-les par celles de votre LED**.

> [!IMPORTANT]
> Après chaque ajout, touchez **Tester sans enregistrer** et relisez les trames produites.

## Sommaire

- [Trames du Laboratoire et initialisation](#trames-du-laboratoire-et-initialisation)
- [Mise à l'heure à la connexion](#mise-à-lheure-à-la-connexion)
- [Vitesse inversée](#vitesse-inversée)
- [Luminosité sans commande dédiée](#luminosité-sans-commande-dédiée)
- [Rallumer avant une couleur](#rallumer-avant-une-couleur)
- [Ordre des couleurs différent](#ordre-des-couleurs-différent)
- [Vraie diode blanche](#vraie-diode-blanche)
- [Compteur de trames](#compteur-de-trames)
- [Checksum XOR ou CRC-8](#checksum-xor-ou-crc-8)
- [Afficher une valeur dans la Console](#afficher-une-valeur-dans-la-console)
- [Pilote court avec `kit.simple`](#pilote-court-avec-kitsimple)

## Trames du Laboratoire et initialisation

**Quand :** vos blocs marchent, mais seulement après le passage de l'app d'origine. Il manque une trame au moment de la connexion.

Gardez vos trames du Laboratoire et ajoutez **seulement** ceci dans le code :

<!-- avec-formules -->
```js
const driver = {
  commands: ['connect'],
  encode(state, command) {
    if (command.type !== 'connect') throw new Error(`Commande « ${command.type} » non prise en charge`);
    return { state, writes: [kit.write(kit.parseHex('a5 10 00 b5'), { delayAfterMs: 500 })] };
  },
};
```

Les trames du Laboratoire continuent de gérer la marche, la couleur et le reste. Le code ne s'occupe que de la connexion.

> [!WARNING]
> Ce code est incomplet **sans** les trames du Laboratoire : il ne déclare pas `power`. Si vous les retirez de la fiche, le pilote sera refusé.

## Mise à l'heure à la connexion

```js
      case 'connect': {
        const t = kit.clockFields(command.now);
        return {
          state: { ...state, clock: { setAt: command.now, driftSeconds: null } },
          writes: [kit.write([0x7e, 0x07, 0x83, t.hour, t.minute, t.second, t.weekday, 0xff, 0xef], { delayAfterMs: 500 })],
        };
      }
```

`clockFields` donne `year` (26 pour 2026), `month`, `day`, `hour`, `minute`, `second` et `weekday` (lundi = 1, dimanche = 7).

> [!WARNING]
> Certaines LED comptent à partir de dimanche, ou de 0. Vérifiez avec une capture faite un jour connu. Pour dimanche = 0 : `t.weekday % 7`.

## Vitesse inversée

**Quand :** la LED accélère lorsque la valeur diminue.

```js
const FASTEST = 0x01;
const SLOWEST = 0x1f;
const speedByte = (speed) => kit.byte(SLOWEST - ((speed - 1) / 99) * (SLOWEST - FASTEST));
```

`speedByte(100)` donne `0x01` et `speedByte(1)` donne `0x1f`.

> [!CAUTION]
> Trouvez la vraie limite lente avec le fuzzer avant de l'écrire. Sur certaines LED, une valeur trop grande transforme un fondu tranquille en **stroboscope**.

## Luminosité sans commande dédiée

La luminosité est appliquée à la couleur. Écrivez une fonction qui peint l'état entier, puis utilisez-la partout :

```js
const paint = (state) => {
  const base = state.look.kind === 'white' ? kit.kelvinToRgb(state.look.kelvin) : state.rgb;
  const c = kit.scale(base, state.brightness);
  return { state, writes: [kit.write([0x7e, 0x00, 0x05, 0x03, c.r, c.g, c.b, 0x00, 0xef], { coalesce: 'color' })] };
};
```

Puis, dans `encode` :

```js
      case 'color':
        return paint({ ...state, power: true, rgb: { r: kit.byte(command.r), g: kit.byte(command.g), b: kit.byte(command.b) }, look: { kind: 'color' } });
      case 'white':
        return paint({ ...state, power: true, look: { kind: 'white', kelvin: kit.clamp(command.kelvin, kit.KELVIN_MIN, kit.KELVIN_MAX) } });
      case 'brightness':
        return paint({ ...state, power: true, brightness: kit.percent(command.value) });
```

> [!WARNING]
> Gardez dans `state.rgb` la couleur **pleine**, jamais la couleur assombrie. Sinon, chaque mouvement du curseur l'assombrit davantage, jusqu'au noir.

Pendant un effet, `paint` l'arrêterait. Si votre pilote a des effets, traitez ce cas à part dans `brightness`.

## Rallumer avant une couleur

**Quand :** la LED ignore les couleurs tant qu'elle est éteinte.

```js
const wake = (state) => (state.power === false ? [kit.write([0x7e, 0x04, 0x04, 0xf0, 0x00, 0x01, 0xff, 0x00, 0xef])] : []);
```

Placez-la en tête des trames : `writes: [...wake(state), color(rgb)]`.

Le test est `=== false`, et non `!state.power` : l'état peut valoir `null` (inconnu), et il ne faut pas rallumer à chaque commande. Avec les trames du Laboratoire, LEDCore le fait déjà si vous avez fourni ON.

## Ordre des couleurs différent

**Quand :** le rouge donne du vert. Changez l'ordre **dans la trame seulement** :

```js
const color = ({ r, g, b }) => kit.write([0x7e, 0x00, 0x05, 0x03, g, r, b, 0x00, 0xef], { coalesce: 'color' });
```

## Vraie diode blanche

**Quand :** la LED a une diode blanche en plus (RVBW). Exemple avec une trame fictive dont le dernier octet de données règle le blanc :

```js
      case 'white': {
        const kelvin = kit.clamp(command.kelvin, kit.KELVIN_MIN, kit.KELVIN_MAX);
        const level = kit.byte((state.brightness * 255) / 100);
        return {
          state: { ...state, power: true, look: { kind: 'white', kelvin } },
          writes: [kit.write([0xa5, 0x05, 0x00, 0x00, 0x00, level], { coalesce: 'color' })],
        };
      }
```

La température n'est alors pas envoyée : une seule diode blanche ne peut pas en changer.

## Compteur de trames

**Quand :** un octet augmente de 1 à chaque envoi. L'état contient déjà un compteur, `seq`.

```js
const send = (state, payload) => ({
  state: { ...state, seq: (state.seq + 1) & 0xff },
  writes: [kit.write([0x00, state.seq, ...payload, kit.sum8(payload)])],
});
```

`& 0xff` fait revenir le compteur à 0 après 255.

> [!WARNING]
> Si une commande envoie **plusieurs** trames, chacune doit avoir son propre numéro, et `seq` doit avancer d'autant.

## Checksum XOR ou CRC-8

`kit.build` calcule une trame à partir de blocs, comme le constructeur du Laboratoire :

```js
const xor = (bytes) => kit.build([...bytes, { algorithm: { kind: 'xor' } }], {});
const crc8 = (bytes) => kit.build([...bytes, { algorithm: { kind: 'crc8', poly: 0x31, init: 0xff } }], {});
const sumFromByte2 = (bytes) => kit.build([...bytes, { algorithm: { kind: 'sum' }, from: 2 }], {});
```

Chaque fonction renvoie la trame **avec** son checksum à la fin : `kit.write(xor([0xa5, 0x01, 0x01]))`.

## Afficher une valeur dans la Console

```js
      case 'color': {
        host.log(`couleur demandée : ${command.r} ${command.g} ${command.b}`);
```

`host.log` accepte un texte, coupé à 500 caractères. Il apparaît dans **Réglages > Console de débogage** quand le pilote est utilisé, mais pas pendant **Tester sans enregistrer**.

> [!TIP]
> Retirez vos `host.log` avant de partager le pilote : un curseur en produit des dizaines par seconde et noie la Console.

## Pilote court avec `kit.simple`

À partir de LEDCore 0.3.1. Voici un pilote complet pour la famille Triones : allumage, couleur, blancs, luminosité et effets.

```js
const driver = kit.simple({
  power: (on) => [0xcc, on ? 0x23 : 0x24, 0x33],
  // Pas de trame de luminosité : elle est appliquée à la couleur.
  color: (rgb, level) => {
    const { r, g, b } = kit.scale(rgb, level);
    return [0x56, r, g, b, 0x00, 0xf0, 0xaa];
  },
  // Une liste de trames. Ici, vitesse inversée : 1 est rapide, 31 est lent.
  effect: (id, speed) => [[0xbb, id, kit.clamp(31 - ((speed - 1) / 99) * 30, 1, 31), 0x44]],
  effects: kit.effectList(0x25, ['Fondu 7 couleurs', 'Rouge graduel', 'Vert graduel']),
});
```

Canal d'écriture de cette famille : `FFD9`, service `FFD5`.

> [!TIP]
> Pour une vraie lampe Triones, prenez plutôt le pilote intégré, plus complet. Cet exemple sert de modèle : remplacez les trames par celles de votre LED. Tous les champs sont dans l'[API JavaScript](API-JavaScript#kitsimple).
