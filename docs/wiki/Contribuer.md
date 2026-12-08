# Contribuer

Toutes les aides comptent : signaler un modèle qui marche, partager un pilote, corriger ce wiki ou améliorer le code.

## Signaler un modèle compatible

Ouvrez une [issue](https://github.com/h4469426pk-cpu/ledcore/issues) avec la marque, la référence, le nom Bluetooth (sans le numéro propre à votre LED) et les fonctions essayées.

## Partager un pilote

Suivez [Partager un pilote](Partager-un-pilote#publier-pour-les-autres).

## Travailler sur le code

| Dossier | Contenu |
|---|---|
| `ios-app/LEDCore` | App iPhone |
| `ios-app/LEDCoreWatch` | App Apple Watch |
| `ios-app/Common` | Moteur, Bluetooth et pilotes, communs aux deux apps |
| `ios-app/LEDCoreWidgets`, `LEDCoreWatchWidgets` | Widgets, et Live Activity de l'iPhone |
| `ios-app/Shared` | Code commun aux apps et aux widgets |
| `ios-app/CommonTests`, `LEDCoreTests`, `LEDCoreWatchTests` | Tests |
| `led-drivers` | Pilotes intégrés et noyau JavaScript, en TypeScript |

```mermaid
flowchart LR
    A["led-drivers/src<br>TypeScript"] -- "npm run build" --> B["core.js<br>drivers.json"]
    B --> C["Apps iPhone<br>et Apple Watch"]
    C -- "pilote créé ou modifié" --> D["Base de pilotes<br>sur l'iPhone"]
```

### Modifier un pilote intégré

Il faut Node.js 24 ou plus récent.

1. Modifiez le fichier dans `led-drivers/src/drivers/`.
2. Ajoutez un test dans `led-drivers/test/`, avec une trame **confirmée sur un vrai appareil** ou, à défaut, tirée d'une source citée.
3. Lancez :

   ```bash
   cd led-drivers
   npm install
   npm test
   npm run build
   ```

4. Ajoutez au commit les fichiers régénérés dans `ios-app/Common/Resources/`.

> [!WARNING]
> Ne modifiez pas `core.js` ni `drivers.json` à la main : `npm run build` les réécrit.

### Ajouter un pilote intégré

1. Écrivez-le et éprouvez-le d'abord sur l'iPhone. Sans l'appareil, dites-le en tête du fichier et marquez le pilote * dans le README.
2. Créez `led-drivers/src/drivers/<id>.ts`, avec `manifest` et `driver`. Protocole simple : partez de [`triones.ts`](https://github.com/h4469426pk-cpu/ledcore/blob/main/led-drivers/src/drivers/triones.ts), bâti sur [`simple`](API-JavaScript#kitsimple).
3. Ajoutez son `id` à la liste de `led-drivers/builtins.ts`.
4. Ajoutez ses trames à `led-drivers/test/simple-drivers.test.ts`, ou écrivez son propre fichier de tests, puis lancez les commandes ci-dessus.
5. Ajoutez-le au tableau du README, et sa source aux crédits.

### Règles

- Aucun protocole LED dans le code Swift : tout passe par les pilotes.
- Ne changez jamais l'`id` d'un pilote publié.
- Ne publiez ni adresse Bluetooth réelle, ni identifiant d'équipe Apple, ni capture contenant les appareils d'autrui.
- Indiquez dans le code d'où vient chaque trame, et si elle a été confirmée.
- Le projet est sous licence GPL v3 : n'ajoutez que du code compatible, en citant sa source.

### Lancer les tests de l'app

```bash
xcodebuild -project ios-app/LEDCore.xcodeproj -scheme LEDCore \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' test
```

Adaptez le nom du simulateur à ceux installés sur votre Mac.
