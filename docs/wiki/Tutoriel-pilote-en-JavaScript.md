# Tutoriel : pilote en JavaScript

Le JavaScript prend le relais quand les blocs ne suffisent plus : initialisation, horloge, vitesse inversée, lecture de l'état. Vous allez écrire un pilote pas à pas, en le testant à chaque étape.

**Durée :** environ une heure. **Niveau :** savoir lire un peu de code aide, mais chaque ligne est expliquée. Lisez d'abord [Comprendre les pilotes](Comprendre-les-pilotes).

## La LED de l'exemple

Nous inventons une LED, **AURA**, pour montrer toutes les difficultés courantes. Elle n'existe pas : remplacez ses trames par les vôtres.

```
a5 | commande | nombre de données | données… | somme de tout ce qui précède
```

| Action | Commande | Données | Trame complète |
|---|:-:|---|---|
| Allumer | `01` | `01` | `a5 01 01 01 a8` |
| Éteindre | `01` | `00` | `a5 01 01 00 a7` |
| Couleur | `02` | R, V, B | `a5 02 03 ff 00 00 a9` (rouge) |
| Luminosité | `03` | 0 à 255 | `a5 03 01 ff a8` (maximum) |
| Effet | `04` | Numéro, puis vitesse de 1 (rapide) à 31 (lente) | `a5 04 02 01 10 bc` |
| Mise à l'heure | `10` | Heure, minute, seconde | Change sans cesse |
| Demander l'état | `11` | Aucune | `a5 11 00 b6` |

> [!TIP]
> Faites ce tableau pour **votre** LED avant d'écrire la moindre ligne. Il servira à vérifier chaque étape.

## Où écrire le code ?

**Sur l'iPhone :** **Réglages > Gérer les pilotes > Nouveau pilote**, puis **Code JavaScript**. L'éditeur colore le code et ne transforme pas les guillemets.

**Sur un ordinateur :** écrivez dans un éditeur de code, copiez, puis collez sur l'iPhone grâce au presse-papiers partagé d'Apple, un message ou un fichier.

> [!WARNING]
> N'écrivez pas le code dans Notes, Word ou une messagerie. Ces apps remplacent `'` par `’` et `"` par `“`, et le pilote est refusé avec une erreur de syntaxe.

> [!IMPORTANT]
> **Enregistrer** installe le pilote. **Tester sans enregistrer** l'exécute seulement, sans rien envoyer à la LED. Prenez l'habitude de tester après chaque étape.

## Étape 1 : remplir la fiche

| Champ | Valeur de l'exemple | Conseil |
|---|---|---|
| Nom | `AURA (tutoriel)` | Obligatoire, 80 caractères au plus |
| Mots-clés | `AURA-` | Début du nom Bluetooth |
| Service | `FFE0` | Relevé dans **Laboratoire > Explorer** |
| Écriture | `FFE1` | Obligatoire |
| Notification | `FFE2` | Laissez vide si la LED ne répond pas |
| Mode d'écriture | Auto | À changer seulement en cas de problème |
| Intervalle | 40 ms | Augmentez si la LED saute des trames |

## Étape 2 : le plus petit pilote possible

Effacez le code proposé et collez celui-ci :

```js
// a5 | commande | nombre de données | données | somme
const frame = (command, data) => {
  const bytes = [0xa5, command, data.length, ...data];
  return [...bytes, kit.sum8(bytes)];
};

const driver = {
  commands: ['power', 'raw'],

  encode(state, command) {
    switch (command.type) {
      case 'power':
        return {
          state: { ...state, power: command.on },
          writes: [kit.write(frame(0x01, [command.on ? 1 : 0]))],
        };
      case 'raw':
        return { state, writes: [kit.write(kit.parseHex(command.hex))] };
      default:
        throw new Error(`Commande « ${command.type} » non prise en charge`);
    }
  },
};
```

Ce qu'il faut comprendre :

- **`const driver = { … }`** est obligatoire, avec ce nom exact. C'est lui que l'app cherche.
- **`commands`** annonce ce que le pilote sait faire. L'app ne demandera rien d'autre, sauf `connect`, envoyé à chaque connexion. **`power` est obligatoire.**
- **`encode(state, command)`** reçoit l'état actuel et une demande. Elle renvoie **toujours** deux choses : le nouvel état à afficher, et les trames à envoyer.
- **`{ ...state, power: command.on }`** copie l'état en changeant un seul champ.
- **`kit`** est la boîte à outils fournie par LEDCore. `kit.sum8` additionne les octets.
- **`raw`** laisse passer les trames brutes, utiles à l'action de raccourci **Envoyer une trame BLE**.

Touchez **Tester sans enregistrer**, puis dépliez **Essai réussi**. Vous devez lire :

```
power
a5 01 01 01 a8
a5 01 01 00 a7
```

Comparez avec votre tableau, **octet par octet**.

> [!CAUTION]
> « Essai réussi » veut dire que le code ne plante pas. Cela ne prouve **pas** que les trames sont les bonnes. Seule la comparaison avec des trames connues, puis la LED elle-même, le prouve.

> [!WARNING]
> N'oubliez jamais `...state`. Sans lui, vous effacez la couleur, la luminosité et l'effet mémorisés, et l'interface affiche n'importe quoi.

## Étape 3 : la couleur

Ajoutez `'color'` dans `commands`, puis ce cas dans le `switch` :

```js
      case 'color': {
        const rgb = { r: kit.byte(command.r), g: kit.byte(command.g), b: kit.byte(command.b) };
        return {
          state: { ...state, power: true, rgb, look: { kind: 'color' } },
          writes: [kit.write(frame(0x02, [rgb.r, rgb.g, rgb.b]), { coalesce: 'color' })],
        };
      }
```

- **`kit.byte`** arrondit et garde la valeur entre 0 et 255.
- **`look: { kind: 'color' }`** dit à l'interface que la LED montre une couleur fixe, et non un effet.
- **`coalesce: 'color'`** est essentiel pour les curseurs. Si dix couleurs attendent leur tour, seule la **dernière** est envoyée.

> [!IMPORTANT]
> Mettez `coalesce` sur tout ce qui se règle avec un curseur : couleur, luminosité, vitesse. Sans lui, la LED continue de changer plusieurs secondes après que vous avez lâché le curseur. N'en mettez **pas** sur la marche et l'arrêt : chaque ordre compte.

> [!TIP]
> Les accolades après `case 'color':` évitent l'erreur « Can't create duplicate variable » quand deux cas utilisent le même nom de variable.

## Étape 4 : la luminosité

LEDCore donne un pourcentage de 1 à 100. La LED attend 0 à 255 : il faut convertir.

```js
      case 'brightness': {
        const value = kit.percent(command.value);
        return {
          state: { ...state, power: true, brightness: value },
          writes: [kit.write(frame(0x03, [kit.byte((value * 255) / 100)]), { coalesce: 'brightness' })],
        };
      }
```

> [!WARNING]
> Gardez toujours le **pourcentage** dans l'état (`brightness: value`), jamais la valeur convertie. L'interface attend un nombre de 1 à 100.

**Votre LED n'a pas de commande de luminosité ?** Assombrissez la couleur avec `kit.scale(rgb, brightness)`. Voir [la recette](Recettes-de-pilotes#luminosité-sans-commande-dédiée).

## Étape 5 : les blancs

La LED n'a pas de commande de blanc : on mélange les trois couleurs.

```js
      case 'white': {
        const kelvin = kit.clamp(command.kelvin, kit.KELVIN_MIN, kit.KELVIN_MAX);
        const c = kit.kelvinToRgb(kelvin);
        return {
          state: { ...state, power: true, look: { kind: 'white', kelvin } },
          writes: [kit.write(frame(0x02, [c.r, c.g, c.b]), { coalesce: 'color' })],
        };
      }
```

Le blanc utilise la même trame que la couleur, donc le même nom de `coalesce`. Remarquez que `rgb` n'est pas modifié : la couleur choisie par l'utilisateur est conservée.

## Étape 6 : les effets et la vitesse inversée

Sur AURA, 1 est rapide et 31 est lent. Dans LEDCore, 100 est **toujours** le plus rapide.

Avant `const driver` :

```js
const FASTEST = 1;
const SLOWEST = 31;
const speedByte = (speed) => kit.byte(SLOWEST - ((speed - 1) / 99) * (SLOWEST - FASTEST));
```

Dans `driver`, à côté de `commands` :

```js
  effects: [
    { id: 1, name: 'Arc-en-ciel' },
    { id: 2, name: 'Respiration' },
    { id: 3, name: 'Feu' },
  ],
```

Dans le `switch` :

```js
      case 'effect': {
        const before = state.look.kind === 'effect' ? state.look.speed : 50;
        const id = kit.byte(command.id);
        const speed = kit.percent(command.speed ?? before);
        return {
          state: { ...state, power: true, look: { kind: 'effect', id, speed } },
          writes: [kit.write(frame(0x04, [id, speedByte(speed)]), { coalesce: 'effect' })],
        };
      }
```

> [!WARNING]
> `command.speed` et `command.brightness` peuvent être **absents** de la commande `effect`. Prévoyez toujours une valeur de remplacement avec `??`, sinon `kit.percent` refuse la valeur.

> [!TIP]
> Vous ne connaissez pas tous les effets ? Ajoutez `effectIdRange: [1, 60]`. L'app affichera un compteur pour les parcourir, et vous nommerez les meilleurs plus tard.

## Étape 7 : l'initialisation

`connect` est envoyé juste après chaque connexion. C'est l'endroit pour l'initialisation et la mise à l'heure.

```js
      case 'connect': {
        const { hour, minute, second } = kit.clockFields(command.now);
        return {
          state,
          writes: [
            kit.write(frame(0x10, [hour, minute, second]), { delayAfterMs: 300 }),
            kit.write(frame(0x11, [])),
          ],
        };
      }
```

- **`delayAfterMs: 300`** laisse à la LED le temps de digérer la trame avant la suivante.
- La seconde trame demande l'état. La réponse sera lue à l'étape suivante.

> [!CAUTION]
> N'allumez pas et ne changez pas la couleur dans `connect`. LEDCore se reconnecte tout seul, par exemple au retour de l'app à l'écran : la LED s'allumerait en pleine nuit.

> [!WARNING]
> N'écrivez jamais une heure **fixe** copiée d'une capture. La LED serait remise à cette heure à chaque connexion, et ses horaires se déclencheraient au mauvais moment.

## Étape 8 : lire l'état de la LED

Quand on lui demande, AURA répond `a5 81 05 | marche | R | V | B | luminosité | somme`. Ajoutez `decode` après `encode` :

```js
  decode(state, bytes) {
    const valid = bytes.length === 9 && bytes[0] === 0xa5 && bytes[1] === 0x81
      && kit.sum8(bytes.slice(0, 8)) === bytes[8];
    if (!valid) return null;
    const [on, r, g, b, level] = bytes.slice(3);
    const next = { ...state, power: on === 1, brightness: kit.percent((level * 100) / 255) };
    return state.look.kind === 'color' ? { ...next, rgb: { r, g, b } } : next;
  },
```

- Elle renvoie un **nouvel état**, ou **`null`** si la trame n'apprend rien.
- Elle vérifie tout avant de lire : longueur, début, type et checksum.
- La couleur n'est reprise que si la LED montre une couleur fixe. Sinon, le mélange d'un blanc remplacerait la couleur choisie.

> [!IMPORTANT]
> `decode` reçoit **toutes** les notifications du canal, y compris des trames vides ou inattendues. L'essai lui envoie exprès une trame vide, un seul octet, puis vingt octets `ff`. Elle doit renvoyer `null`, pas planter.

> [!TIP]
> Vous ne connaissez pas le format des réponses ? N'écrivez pas `decode`. Le pilote marchera très bien : l'app affichera simplement le dernier ordre envoyé.

## Étape 9 : reconnaître la LED plus finement (facultatif)

Les mots-clés suffisent presque toujours. Si la LED n'a pas de nom utile, `match` peut lire ses données constructeur, visibles dans **Explorer** :

```js
  match(ad) {
    const data = ad.manufacturerData ?? [];
    if (data[0] !== 0x34 || data[1] !== 0x12) return null;
    return { confidence: 'certain', mac: null, productId: null };
  },
```

> [!WARNING]
> Les deux premiers octets sont l'identifiant du constructeur, **à l'envers** : Explorer affiche `0x1234`, le code lit `0x34` puis `0x12`. Et `ad.name` peut être absent : écrivez `ad.name ?? ''`.

## Le pilote complet

```js
// LED AURA (exemple fictif) : a5 | commande | nombre de données | données | somme
const frame = (command, data) => {
  const bytes = [0xa5, command, data.length, ...data];
  return [...bytes, kit.sum8(bytes)];
};

// Échelle inversée : 1 = rapide, 31 = lent.
const FASTEST = 1;
const SLOWEST = 31;
const speedByte = (speed) => kit.byte(SLOWEST - ((speed - 1) / 99) * (SLOWEST - FASTEST));

const color = ({ r, g, b }) => kit.write(frame(0x02, [r, g, b]), { coalesce: 'color' });

const driver = {
  commands: ['connect', 'syncClock', 'query', 'power', 'color', 'brightness', 'white', 'effect', 'raw'],
  effects: [
    { id: 1, name: 'Arc-en-ciel' },
    { id: 2, name: 'Respiration' },
    { id: 3, name: 'Feu' },
  ],

  encode(state, command) {
    const clock = () => {
      const { hour, minute, second } = kit.clockFields(command.now);
      return kit.write(frame(0x10, [hour, minute, second]), { delayAfterMs: 300 });
    };
    const synced = { ...state, clock: { setAt: command.now ?? null, driftSeconds: null } };
    const query = kit.write(frame(0x11, []));

    switch (command.type) {
      case 'connect':
        return { state: synced, writes: [clock(), query] };
      case 'syncClock':
        return { state: synced, writes: [clock()] };
      case 'query':
        return { state, writes: [query] };
      case 'power':
        return {
          state: { ...state, power: command.on },
          writes: [kit.write(frame(0x01, [command.on ? 1 : 0]))],
        };
      case 'color': {
        const rgb = { r: kit.byte(command.r), g: kit.byte(command.g), b: kit.byte(command.b) };
        return { state: { ...state, power: true, rgb, look: { kind: 'color' } }, writes: [color(rgb)] };
      }
      case 'white': {
        const kelvin = kit.clamp(command.kelvin, kit.KELVIN_MIN, kit.KELVIN_MAX);
        return {
          state: { ...state, power: true, look: { kind: 'white', kelvin } },
          writes: [color(kit.kelvinToRgb(kelvin))],
        };
      }
      case 'brightness': {
        const value = kit.percent(command.value);
        return {
          state: { ...state, power: true, brightness: value },
          writes: [kit.write(frame(0x03, [kit.byte((value * 255) / 100)]), { coalesce: 'brightness' })],
        };
      }
      case 'effect': {
        const before = state.look.kind === 'effect' ? state.look.speed : 50;
        const id = kit.byte(command.id);
        const speed = kit.percent(command.speed ?? before);
        return {
          state: { ...state, power: true, look: { kind: 'effect', id, speed } },
          writes: [kit.write(frame(0x04, [id, speedByte(speed)]), { coalesce: 'effect' })],
        };
      }
      case 'raw':
        return { state, writes: [kit.write(kit.parseHex(command.hex))] };
      default:
        throw new Error(`Commande « ${command.type} » non prise en charge`);
    }
  },

  decode(state, bytes) {
    const valid = bytes.length === 9 && bytes[0] === 0xa5 && bytes[1] === 0x81
      && kit.sum8(bytes.slice(0, 8)) === bytes[8];
    if (!valid) return null;
    const [on, r, g, b, level] = bytes.slice(3);
    const next = { ...state, power: on === 1, brightness: kit.percent((level * 100) / 255) };
    return state.look.kind === 'color' ? { ...next, rgb: { r, g, b } } : next;
  },
};
```

Par rapport aux étapes, il ajoute `query` (relire l'état à la demande) et `syncClock`, qui fait marcher le bouton **Synchroniser l'horloge maintenant** de la fiche de l'appareil.

## Étape 10 : essayer sur la vraie LED

1. Touchez **Enregistrer**.
2. Appairez la LED avec ce pilote dans l'onglet **Appareils**.
3. Ouvrez **Réglages > Console de débogage** et gardez **TX**, **RX** et **ERR**.
4. Dans **Laboratoire > Explorer**, choisissez la LED, puis dans **Exporter**, ouvrez **Banc d'essai de l'appareil** et suivez les essais dans l'ordre.
5. Débranchez et rebranchez la LED, puis recommencez.

Liste de contrôle :

- [ ] Allumer, puis éteindre, trois fois de suite
- [ ] Rouge, vert et bleu dans le bon ordre
- [ ] Le curseur de couleur suit sans retard
- [ ] Luminosité à 1 % : encore visible, pas éteinte
- [ ] Vitesse à 1 lente, à 100 rapide
- [ ] Une couleur choisie LED éteinte la rallume
- [ ] Tout marche encore après une coupure de courant
- [ ] Aucune ligne **ERR** dans la Console

> [!TIP]
> Une couleur ne rallume pas votre LED ? Envoyez la trame ON juste avant : voir [Rallumer avant une couleur](Recettes-de-pilotes#rallumer-avant-une-couleur).

## Les dix erreurs les plus fréquentes

| Erreur | Conséquence |
|---|---|
| Oublier `...state` | L'interface perd la couleur ou la luminosité |
| Déclarer une commande sans l'écrire dans `encode` | Pilote refusé |
| Écrire une commande sans la déclarer dans `commands` | Le bouton ne fait rien, ou n'apparaît pas |
| Écrire `7e` au lieu de `0x7e` | Erreur de syntaxe |
| Écrire `10` en pensant `0x10` | Mauvaise trame, sans message |
| Oublier `coalesce` sur un curseur | La LED a plusieurs secondes de retard |
| Inclure le checksum dans son propre calcul | La LED ignore tout |
| Garder l'état dans une variable globale | Valeur perdue au redémarrage, et **partagée entre toutes les LED** du même pilote |
| Utiliser `async`, `setTimeout`, `fetch` ou `console` | Indisponibles : utilisez `delayAfterMs` et `host.log` |
| Boucle `while` sans fin | « Le code ne répond pas » |

Ensuite : [Recettes de pilotes](Recettes-de-pilotes) et [API JavaScript](API-JavaScript).
