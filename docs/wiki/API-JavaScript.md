# API JavaScript

Référence du code d'un pilote. Pour apprendre, suivez plutôt le [tutoriel](Tutoriel-pilote-en-JavaScript).

## Environnement

Le code tourne dans JavaScriptCore, le moteur JavaScript d'Apple. Chaque pilote a son propre espace isolé.

| Disponible | Indisponible |
|---|---|
| JavaScript moderne, `Math`, `Date`, `JSON`, `RegExp` | `fetch`, `XMLHttpRequest` |
| `kit` (outils) | `setTimeout`, `setInterval` |
| `host.log(texte)` | `console`, `require`, `import` |
| | `async` et promesses dans `encode` et `decode` |

## L'objet `driver`

Le code doit définir `const driver = { … }`.

| Champ | Obligatoire | Rôle |
|---|:-:|---|
| `commands` | Oui | Liste des commandes prises en charge, dont `power` |
| `encode(state, command)` | Oui | Traduit une commande en trames |
| `decode(state, bytes)` | Non | Traduit une notification en état, ou renvoie `null` |
| `match(ad)` | Non | Reconnaît l'appareil d'après son annonce |
| `effects` | Non | `[{ id, name }]` |
| `effectIdRange` | Non | `[premier, dernier]`. Par défaut : du plus petit au plus grand `id` de `effects`. |
| `unverifiedCommands` | Non | Commandes marquées « ? » au banc d'essai |
| `schedules` | Non | Capacités d'horaires, voir [plus bas](#horaires) |

Si des [trames du Laboratoire](Format-du-fichier-pilote#formulas) existent, `power` peut venir d'elles plutôt que du code.

## `encode(state, command)`

Doit renvoyer `{ state, writes }` :

- **`state`** : le nouvel état ;
- **`writes`** : la liste des trames, vide si rien n'est à envoyer.

### Commandes

| `command.type` | Champs | Quand |
|---|---|---|
| `connect` | `now` | Après chaque connexion |
| `power` | `on` : `true` ou `false` | Marche, arrêt, clignotement |
| `color` | `r`, `g`, `b` : 0 à 255 | Couleur, scènes, effets synchronisés |
| `brightness` | `value` : 1 à 100 | Curseur de luminosité |
| `white` | `kelvin` : 1800 à 7000 | Blancs |
| `effect` | `id`, et parfois `speed` et `brightness` : 1 à 100 | Effets de l'appareil |
| `candle` | Parfois `speed`, `brightness` (1 à 100) et `amplitude` (1 à 3) | Effet bougie |
| `query` | | Relire l'état |
| `syncClock` | `now` | Synchroniser l'horloge |
| `raw` | `hex` : texte | Action **Envoyer une trame BLE** |
| `readSchedules` | | **Relire** les horaires |
| `setSchedule` | `now`, `schedule` | Créer ou modifier un horaire |
| `deleteSchedule` | `slot` | Supprimer un horaire |
| `purgeSchedules` | | Effacer les horaires uniques passés |
| `resetSchedules` | | **Tout effacer** |

`now` est un nombre de millisecondes depuis 1970, comme `Date.now()`.

> [!IMPORTANT]
> `connect` est envoyé même s'il n'est pas dans `commands`. Le pilote le refuse alors, et une ligne ERR sans gravité apparaît dans la Console. Pour l'éviter, déclarez `connect` et renvoyez `{ state, writes: [] }`.

### Une trame (`write`)

Créez-la avec `kit.write(octets, options)` :

| Option | Par défaut | Rôle |
|---|---|---|
| `delayAfterMs` | `0` | Pause minimale après la trame. Si l'intervalle du pilote est plus long, c'est lui qui compte. |
| `coalesce` | `null` | Nom d'un groupe : les trames en attente du même groupe sont retirées, et celle-ci est ajoutée à la fin |
| `verified` | `true` | `false` : trame pas encore confirmée sur un appareil |

Une trame contient de 1 à 512 octets, tous entiers de 0 à 255.

> [!WARNING]
> Un calcul donne souvent un nombre à virgule. `[0x03, 50 * 2.55]` est refusé : passez toujours par `kit.byte(50 * 2.55)`.

## L'état (`state`)

| Champ | Valeur | Remarque |
|---|---|---|
| `power` | `true`, `false` ou `null` | `null` = inconnu |
| `brightness` | 1 à 100 | Toujours un pourcentage |
| `rgb` | `{ r, g, b }` | Couleur **pleine**, avant luminosité |
| `look` | Voir ci-dessous | Ce que montre la LED |
| `seq` | 0 à 255 | Compteur à votre disposition |
| `clock` | `{ setAt, driftSeconds }` | Dernière mise à l'heure, et écart relevé ou `null` |

Formes de `look` :

```text
{ kind: 'color' }
{ kind: 'white', kelvin: 4000 }
{ kind: 'effect', id: 1, speed: 50 }
{ kind: 'candle', speed: 50, amplitude: 2 }
```

Vous pouvez ajouter vos propres champs. L'état est enregistré **par appareil**, en JSON : textes, nombres, booléens, listes et objets simples seulement.

> [!CAUTION]
> Ne modifiez pas `state` directement et ne gardez rien dans une variable globale. Une variable globale est partagée par toutes les LED du pilote, et perdue au redémarrage.

## `decode(state, bytes)`

Appelée pour chaque notification du canal `notify`. Renvoie le nouvel état, ou `null`.

Pendant que vous bougez un curseur, la réponse à un **ancien** ordre peut arriver après l'envoi d'un nouveau. Si l'interface « saute en arrière », ne reprenez que `power` dans `decode`, ou ignorez l'écho de vos propres trames, comme le fait le pilote intégré Zengge.

Une réponse longue peut arriver en plusieurs notifications. Gardez alors le début dans un champ de l'état, et limitez sa taille.

## `match(ad)`

| Champ de `ad` | Contenu |
|---|---|
| `name` | Nom Bluetooth, parfois absent |
| `serviceUUIDs` | Liste de textes |
| `manufacturerData` | Liste d'octets, identifiant du constructeur en tête, parfois absente |

Renvoie `null`, ou `{ confidence, mac, productId }` :

- `confidence` : `'certain'` (Recommandé) ou `'possible'` ;
- `mac` : adresse lue dans l'annonce, en texte, ou `null` ;
- `productId` : nombre ou `null`.

`match` s'ajoute aux mots-clés, elle ne les remplace pas : renvoyer `null` n'empêche pas un mot-clé de correspondre.

## Boîte à outils `kit`

| Outil | Résultat |
|---|---|
| `kit.write(octets, options)` | Trame prête à envoyer |
| `kit.byte(n)` | Entier de 0 à 255 |
| `kit.percent(n)` | Entier de 1 à 100 |
| `kit.clamp(n, min, max)` | Entier entre `min` et `max` |
| `kit.sum8(octets)` | Somme sur 8 bits |
| `kit.toHex(octets)` | Texte `"7e 04 ff"` |
| `kit.parseHex(texte)` | Octets. Accepte `7e04`, `7e 04`, `7e:04` et `0x7e, 0x04`. |
| `kit.scale(rgb, pourcentage)` | Couleur assombrie |
| `kit.toHsv(rgb)` * | `{ h, s, v }` : teinte de 0 à 360, saturation et intensité de 0 à 100 |
| `kit.kelvinToRgb(kelvin)` | Blanc approché en RVB |
| `kit.calibrate(rgb, state)` | Couleur corrigée par l'étalonnage des couleurs de la lampe (réglé dans l'app) ; à appeler juste avant de bâtir la trame |
| `kit.KELVIN_MIN`, `kit.KELVIN_MAX` | 1800 et 7000 |
| `kit.clockFields(now)` | `{ year, month, day, hour, minute, second, weekday }` |
| `kit.build(blocs, valeurs)` | Octets d'une trame en blocs, checksum compris |
| `kit.effectList(premier, noms)` * | Liste `effects`, numérotée à partir de `premier` |
| `kit.simple(protocole)` * | Pilote complet à partir de ses seules trames, voir [plus bas](#kitsimple) |
| `kit.initialState()` | État de départ |
| `kit.MAX_FRAME` | 512 |

`byte`, `percent` et `clamp` **arrondissent**, et lèvent une erreur si la valeur n'est pas un nombre. Les blocs de `kit.build` sont ceux du [format de fichier](Format-du-fichier-pilote#formulas).

\* À partir de LEDCore 0.3.1. Un pilote qui s'en sert ne se charge pas dans une version plus ancienne.

### `kit.simple`

Pour un protocole sans compteur ni horaires, décrivez seulement les trames. `kit.simple` s'occupe de l'état, de l'allumage avant une couleur, des curseurs et de `raw`. Exemple complet : [Pilote court avec `kit.simple`](Recettes-de-pilotes#pilote-court-avec-kitsimple).

| Champ | Renvoie | S'il est absent |
|---|---|---|
| `power(on)` | Octets | Éteindre envoie du noir, allumer renvoie la dernière couleur. `color` devient alors obligatoire. |
| `color(rgb, level, state)` | Octets | Pas de couleur |
| `brightness(level)` | Octets | La couleur, le blanc ou l'effet est renvoyé : appliquez-y `level` vous-même |
| `white(kelvin, level, state)` | Octets | Blanc mélangé en RVB |
| `effect(id, speed, level, state)` | **Liste** de trames | Pas d'effets |
| `effects`, `effectIdRange` | | `effects` est nécessaire avec `effect` |
| `query` | Octets de la demande d'état, envoyée aussi à la connexion | Rien n'est demandé |
| `match(ad)`, `decode(state, bytes)` | Comme dans `driver` | |

`level` et `speed` vont de 1 à 100.

> [!NOTE]
> Toutes les commandes d'un pilote `kit.simple` sont marquées « ? » au banc d'essai, même après un essai réussi.

## Erreurs

| Vous écrivez | Effet |
|---|---|
| `throw new Error('Choisissez au moins un jour')` | Refus volontaire : le message s'affiche, le pilote reste actif |
| Une faute : variable inconnue, `undefined.x`, résultat illisible | Panne : LEDCore passe à la version précédente du pilote, puis à la version intégrée |

Un pilote personnel sans version précédente en état de marche devient **En erreur** et ses LED ne répondent plus. Un pilote qui bloque l'app plus de 2 secondes est écarté au lancement suivant.

> [!TIP]
> Pour refuser une demande, levez `Error` ou `RangeError` avec un message clair, en français, qui dit **quoi faire**. N'utilisez pas `TypeError` : il serait pris pour une panne.

## Ce que fait « Tester sans enregistrer »

1. Charge le code et vérifie `driver`.
2. Exécute chaque commande déclarée avec des valeurs d'exemple.
3. Appelle `decode` avec une trame vide, un octet, puis vingt octets `ff`.
4. Appelle `match` avec une annonce vide, puis une annonce d'exemple.
5. Refuse au bout de 3 secondes sans réponse.

Il ne vérifie **pas** que les trames conviennent à votre LED.

## Horaires

Fonction avancée : les horaires sont gardés dans la mémoire de la LED. Déclarez :

```js
  schedules: { slots: 6, actions: ['on', 'off', 'color', 'effect'], readable: true, once: true },
```

| Champ | Sens |
|---|---|
| `slots` | Nombre d'emplacements |
| `actions` | Actions possibles : `on`, `off`, `color`, `effect` |
| `readable` | La LED peut renvoyer ses horaires |
| `once` | Accepte un horaire sans répétition |

Un horaire contient `slot`, `enabled`, `hour`, `minute`, `days` (bit 0 = lundi, bit 6 = dimanche, 0 = une seule fois), `date` et `action`. Rangez la liste dans `state.schedules`, et mettez `state.schedulesConfirmed` à `true` seulement si elle a été **relue** dans la LED.

> [!CAUTION]
> Sur beaucoup de LED, tous les horaires sont écrits d'un bloc. Écrire sans avoir **lu** d'abord efface ceux qui existent.

Partez des deux pilotes intégrés qui gèrent les horaires plutôt que de zéro : [Magic Light](https://github.com/h4469426pk-cpu/ledcore/blob/main/led-drivers/src/drivers/magic-light-bar.ts) pour un cas simple sans relecture, [Zengge](https://github.com/h4469426pk-cpu/ledcore/blob/main/led-drivers/src/drivers/zengge-lednetwf.ts) pour une table relue et réécrite.
