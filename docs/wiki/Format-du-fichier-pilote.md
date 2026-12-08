# Format du fichier pilote

Un pilote est un fichier JSON encodé en UTF-8, de 512 Ko au plus. Cette page décrit tous ses champs.

> [!TIP]
> Vous n'avez presque jamais besoin d'écrire ce fichier à la main. Créez le pilote dans l'app, puis exportez-le.

## Exemple minimal

Seuls `name` et `ble.write` sont obligatoires, plus de quoi commander la LED : `formulas`, `code`, ou les deux.

```json
{
  "name": "Ma LED",
  "ble": { "write": "FFF3" },
  "formulas": {
    "setColor": [126, 0, 5, 3, "r", "g", "b", 0, 239]
  }
}
```

> [!WARNING]
> Le JSON **n'accepte pas l'hexadécimal**. `0x7e` y provoque l'erreur « Ce n'est pas un pilote LEDCore. » Écrivez `126`. Il n'accepte pas non plus les commentaires, ni la virgule après le dernier élément.

## Exemple complet

```json
{
  "format": 1,
  "id": "demo-led-strip",
  "name": "Demo LED (ruban)",
  "brand": "Demo",
  "author": "votre-pseudo",
  "version": "1.0",
  "icon": "light.strip.2.fill",
  "keywords": ["DEMOLED"],
  "serviceUUIDs": ["FFF0"],
  "ble": {
    "service": "FFF0",
    "write": "FFF3",
    "notify": "FFF4",
    "writeMode": "auto",
    "intervalMs": 40
  },
  "formulas": {
    "setPowerOn": [126, 4, 4, 240, 0, 1, 255, 0, 239],
    "setPowerOff": [126, 4, 4, 0, 0, 0, 255, 0, 239],
    "setColor": [126, 0, 5, 3, "r", "g", "b", 0, 239],
    "setBrightness": [126, 4, 1, "brightness", 1, 255, 255, 0, 239],
    "setEffect": [126, 5, 3, "effect", 6, 255, 255, 0, 239],
    "effects": [{ "id": 1, "name": "Arc-en-ciel" }]
  },
  "code": ""
}
```

## Champs

| Champ | Type | Par défaut | Règle |
|---|---|---|---|
| `format` | nombre | `1` | Version du format. Un nombre plus grand est refusé. |
| `id` | texte | Créé au hasard | 1 à 64 caractères : `a-z`, `0-9` et `-` |
| `name` | texte | **Obligatoire** | 80 caractères au plus |
| `brand`, `author` | texte | Vide | 80 caractères au plus |
| `version` | texte | `"1.0"` | Libre, 80 caractères au plus |
| `icon` | texte | `lightbulb.led.fill` | Nom d'un SF Symbol d'Apple |
| `keywords` | liste de textes | Vide | Cherchés au début des mots du nom Bluetooth |
| `serviceUUIDs` | liste d'UUID | Vide | Donne une suggestion « Possible » |
| `ble` | objet | **Obligatoire** | Voir ci-dessous |
| `formulas` | objet | Aucun | Trames composées avec des blocs |
| `code` | texte | Vide | JavaScript, 256 Ko au plus |

> [!CAUTION]
> **Ne changez jamais l'`id` d'un pilote déjà utilisé.** Les LED appairées et les raccourcis s'en servent : ils ne retrouveraient plus leur pilote. Les identifiants des [pilotes intégrés](https://github.com/h4469426pk-cpu/ledcore/blob/main/led-drivers/builtins.ts), comme `magic-light-bar` ou `triones`, leur sont réservés.

> [!TIP]
> Pour un pilote à partager, choisissez un `id` lisible et unique, comme `marque-modele`. Les versions suivantes pourront ainsi remplacer la précédente. Sans `id`, chaque import crée un nouveau pilote.

### `ble`

| Champ | Par défaut | Règle |
|---|---|---|
| `service` | Vide | UUID du service |
| `write` | **Obligatoire** | Canal d'écriture |
| `notify` | Vide | Canal de notification |
| `writeMode` | `"auto"` | `auto`, `withResponse` ou `withoutResponse` |
| `intervalMs` | `40` | Pause entre deux trames, ramenée entre 5 et 2000 ms |

Un UUID s'écrit avec 4 caractères (`FFF3`), 8 caractères, ou 36 caractères avec les tirets. En mode `auto`, l'écriture se fait avec réponse si la LED le permet.

### `formulas`

| Champ | Contenu |
|---|---|
| `setPowerOn`, `setPowerOff` | Trame |
| `setColor` | Trame avec `"r"`, `"g"` et `"b"` |
| `setBrightness` | Trame avec `"brightness"` ou `"brightness255"` |
| `setEffect` | Trame avec `"effect"`, et une vitesse si la LED en a une |
| `effects` | Liste `{ "id": nombre, "name": texte }` |

Une trame est une liste. Chaque élément produit **un octet** :

| Élément | Octet produit |
|---|---|
| Nombre de `0` à `255` | Ce nombre |
| `"r"`, `"g"`, `"b"` | Composante de la couleur |
| `"brightness"`, `"speed"` | 1 à 100 |
| `"brightness255"`, `"speed255"` | Pourcentage ramené sur 255 |
| `"effect"` | Numéro de l'effet |
| `"seq"` | Compteur de 0 à 255 |
| `{ "algorithm": { "kind": "sum" }, "from": 0 }` | Checksum des octets précédents, à partir de `from` |

`kind` vaut `sum`, `xor`, `crc8` ou `custom` :

| `kind` | Options |
|---|---|
| `crc8` | `poly` (7), `init` (0), `xorOut` (0), `reflected` (`false`) |
| `custom` | `source` : corps d'une fonction qui reçoit `bytes` et renvoie un nombre |

Exemple avec un checksum calculé à partir de l'octet 0 :

```json
{
  "name": "LED avec checksum",
  "ble": { "write": "FFE1" },
  "formulas": {
    "setColor": [165, 2, 3, "r", "g", "b", { "algorithm": { "kind": "sum" }, "from": 0 }]
  }
}
```

### `code`

Le JavaScript tient dans **un seul texte JSON** : les retours à la ligne y sont écrits `\n` et les guillemets `\"`. Écrivez le code dans l'éditeur de l'app et laissez l'export s'en charger. Le contenu attendu est décrit dans [API JavaScript](API-JavaScript).

## Qui l'emporte, `formulas` ou `code` ?

1. Si une formule existe pour la commande demandée, elle est utilisée.
2. Sinon, la fonction du code est utilisée.
3. Sinon, LEDCore déduit ce qu'il peut de `setColor` : blancs, luminosité, marche et arrêt.

Les effets nommés dans `formulas` complètent ceux du code. À numéro égal, le nom donné dans `formulas` gagne.
