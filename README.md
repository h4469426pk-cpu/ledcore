# LEDCore

**Pilotez vos barres et rubans LED Bluetooth depuis l'iPhone, sans compte, sans serveur et sans Internet.**

LEDCore remplace les applications fournies avec les éclairages LED bon marché. Une seule app commande des marques différentes, et vous pouvez lui apprendre à parler à de nouveaux appareils directement depuis l'iPhone.

![iOS 26+](https://img.shields.io/badge/iOS-26%2B-black)
![Swift 6](https://img.shields.io/badge/Swift-6-orange)
![Bluetooth LE](https://img.shields.io/badge/Bluetooth-LE-blue)
[![Licence GPL v3](https://img.shields.io/badge/licence-GPL%20v3-green)](LICENSE)

<table>
  <tr>
    <td align="center" width="33%"><img src="docs/screenshot/pilotage.png" width="240" alt="Onglet Pilotage, avec un groupe et plusieurs LED allumées"><br><em>Pilotage</em></td>
    <td align="center" width="33%"><img src="docs/screenshot/reglage-led.png" width="240" alt="Roue des couleurs et curseur de luminosité"><br><em>Réglage d'une LED</em></td>
    <td align="center" width="33%"><img src="docs/screenshot/screen-lock.png" width="240" alt="Live Activity sur l'écran verrouillé"><br><em>Écran verrouillé</em></td>
  </tr>
</table>

## Sommaire

- [Fonctions](#fonctions)
- [Matériel pris en charge](#matériel-pris-en-charge)
- [Installation](#installation)
- [Premiers pas](#premiers-pas)
- [Comment ça marche](#comment-ça-marche)
- [Développement](#développement)
- [Limites connues](#limites-connues)
- [Feuille de route](#feuille-de-route)
- [Crédits et licence](#crédits-et-licence)

Pour aller plus loin, consultez le [wiki](../../wiki).

## Fonctions

### Piloter

- Marche, arrêt, luminosité, couleurs, blancs et couleurs favorites.
- Effets intégrés aux appareils, et effets calculés par l'app pour synchroniser plusieurs LED.
- Scènes prêtes à l'emploi ou enregistrées par vous.
- Groupes, dont « Tout contrôler » pour agir sur toutes les LED.
- Grille de tuiles à réorganiser et à redimensionner.
- Horaires enregistrés dans l'appareil lui-même, selon le modèle.

<table>
  <tr>
    <td align="center" width="33%"><img src="docs/screenshot/effets.png" width="240" alt="Effets synchronisés et effets de l'appareil"><br><em>Effets</em></td>
    <td align="center" width="33%"><img src="docs/screenshot/scenes.png" width="240" alt="Scènes Lecture, Cinéma, Cyber, Vague et Nuit"><br><em>Scènes</em></td>
    <td align="center" width="33%"><img src="docs/screenshot/alarme.png" width="240" alt="Horloge interne et horaires programmés"><br><em>Horaires</em></td>
  </tr>
</table>

### Commander sans ouvrir l'app

- **Widgets** petit, moyen et grand, avec boutons.
- **Live Activity et Dynamic Island** : marche, luminosité, couleurs et scènes depuis l'écran verrouillé.
- **Raccourcis et Siri** : allumer, changer la couleur ou la luminosité, lancer une scène, envoyer une trame brute.

<table>
  <tr>
    <td align="center" width="50%"><img src="docs/screenshot/widgets.png" width="240" alt="Grand et moyen widgets sur l'écran d'accueil"><br><em>Widgets</em></td>
    <td align="center" width="50%"><img src="docs/screenshot/raccourci.png" width="240" alt="Actions LEDCore dans l'app Raccourcis"><br><em>Raccourcis</em></td>
  </tr>
</table>

### Sur Apple Watch

Avec watchOS 27 :

- Allumer, éteindre, choisir une couleur, une scène ou un effet. La luminosité se règle avec la couronne.
- **iPhone à proximité** : il exécute les ordres de la montre avec ses propres connexions.
- **Sans iPhone** : la montre commande les LED elle-même, après une association à faire une fois pour chaque LED, avec le bouton **Sans iPhone**.
- Widget pour la pile intelligente, complication pour le cadran, et commandes Siri.

Les appareils, groupes, scènes et pilotes viennent de l'iPhone. L'app Apple Watch est récente et a surtout été essayée en simulateur.

### Personnaliser

- Interface Liquid Glass, avec quatre apparences, trois opacités de verre et quatre palettes.
- Mode **Caméléon** : l'app prend la couleur de vos LED.
- Mode **RGB Wave** : l'app fait défiler l'arc-en-ciel.
- Quatre icônes au choix.

<table>
  <tr>
    <td align="center" width="50%"><img src="docs/screenshot/apparence.png" width="240" alt="Réglages d'apparence avec aperçu"><br><em>Apparence</em></td>
    <td align="center" width="50%"><img src="docs/screenshot/live-dynamic-island.png" width="240" alt="Réglages de la Live Activity avec aperçu"><br><em>Live Activity et Dynamic Island</em></td>
  </tr>
</table>

### Ajouter ses propres appareils

Le **Laboratoire** sert à comprendre une LED inconnue et à en faire un pilote, en quatre étapes :

1. **Explorer** : voir ce que l'appareil annonce et les trames échangées.
2. **Construire** : composer une trame octet par octet et l'essayer.
3. **Fuzzer** : essayer des plages de valeurs et noter les réactions.
4. **Exporter** : enregistrer le résultat comme pilote, à garder ou à partager.

<table>
  <tr>
    <td align="center" width="25%"><img src="docs/screenshot/explorer.png" width="240" alt="Laboratoire, étape Explorer"><br><em>Explorer</em></td>
    <td align="center" width="25%"><img src="docs/screenshot/construct.png" width="240" alt="Laboratoire, étape Construire"><br><em>Construire</em></td>
    <td align="center" width="25%"><img src="docs/screenshot/fuzzer.png" width="240" alt="Laboratoire, étape Fuzzer"><br><em>Fuzzer</em></td>
    <td align="center" width="25%"><img src="docs/screenshot/pilotes.png" width="240" alt="Liste des pilotes Bluetooth"><br><em>Pilotes</em></td>
  </tr>
</table>

## Matériel pris en charge

| Pilote intégré | App d'origine | Nom Bluetooth | Modèle de référence |
|---|---|---|---|
| Magic Light (barre LED) | Magic Light | `MELK…`, `ELK-…` | Barre LED Geek Monkeys, SKU 9279696 |
| Zengge / LEDnetWF (rubans LED) | ZENGGE | `LEDnetWF…` | Ruban RGB Gaming Geek Monkeys 5 m, SKU 9250707 |

D'autres appareils au nom semblable peuvent fonctionner, sans garantie. Pour les autres, créez un pilote dans le Laboratoire ou importez-en un.

## Installation

LEDCore n'est pas sur l'App Store. Deux possibilités :

- [installer l'IPA](#installer-lipa-avec-un-store-alternatif), sans Xcode ;
- [compiler l'app](#compiler-avec-xcode) vous-même.

Dans les deux cas, il faut un iPhone sous iOS 26 ou plus récent.

### Installer l'IPA avec un store alternatif

L'IPA fourni n'est **pas signé** : iOS refuse de l'installer tel quel. Un outil comme [AltStore Classic](https://faq.altstore.io), [SideStore](https://sidestore.io) ou [Sideloadly](https://sideloadly.io) le signe avec votre propre compte Apple, puis l'installe.

1. Installez l'un de ces outils en suivant son guide officiel.
2. Téléchargez `LEDCore-x.y.z.ipa` depuis la page [Releases](../../releases).
3. Installez le fichier :
   - **AltStore Classic ou SideStore** : sur l'iPhone, ouvrez l'onglet **My Apps**, touchez **+**, puis choisissez l'IPA.
   - **Sideloadly** : branchez l'iPhone à l'ordinateur, glissez l'IPA dans la fenêtre, puis lancez l'installation.
4. Si iOS le demande, activez **Réglages > Confidentialité et sécurité > Mode développeur**, puis faites confiance à votre compte dans **Réglages > Général > VPN et gestion de l'appareil**.
5. Ouvrez LEDCore et autorisez le Bluetooth.

**Bon à savoir :**

- Avec un compte Apple gratuit, l'app expire après 7 jours. Renouvelez-la depuis l'outil avant cette date.
- Si l'outil propose de retirer les extensions, gardez-les : elles contiennent les widgets et la Live Activity.
- Les widgets peuvent rester vides : certains outils renomment l'espace partagé entre l'app et ses widgets. Pour des widgets fiables, compilez l'app.
- L'app Apple Watch n'est pas garantie avec ces outils. Pour l'avoir, compilez l'app.
- AltStore PAL, la version européenne, n'accepte que les apps validées par Apple. Utilisez AltStore Classic.
- Téléchargez l'IPA uniquement depuis ce dépôt.

### Compiler avec Xcode

**Il vous faut :**

- un Mac avec Xcode 27 ;
- un compte développeur Apple, pour signer l'app.

**Étapes :**

1. Téléchargez ou clonez ce dépôt.
2. Créez le fichier `ios-app/Local.xcconfig` avec l'identifiant de votre équipe. Git l'ignore, il reste chez vous.

   ```
   DEVELOPMENT_TEAM = XXXXXXXXXX
   ```

3. Remplacez les identifiants du projet par les vôtres :
   - `app.ledcore.j89xfmxh`, dans les réglages des cibles, y compris `WKCompanionAppBundleIdentifier` pour la montre ;
   - `group.com.ledcore.shared`, dans les deux fichiers `.entitlements` et dans `ios-app/Shared/SharedLights.swift`.
4. Ouvrez `ios-app/LEDCore.xcodeproj`, choisissez votre iPhone, puis lancez le schéma `LEDCore`.

Sans iPhone, l'app tourne aussi dans le simulateur, avec des LED fictives.

## Premiers pas

1. Fermez l'app d'origine de vos LED : certains modèles n'acceptent qu'une connexion à la fois.
2. Dans l'onglet **Appareils**, touchez votre LED. LEDCore propose le pilote adapté.
3. Commandez-la dans l'onglet **Pilotage**.
4. Pour l'écran verrouillé, activez **Réglages > Live Activity & Dynamic Island**.

## Comment ça marche

```mermaid
flowchart LR
    A["App, widgets,<br>raccourcis"] --> B["Moteur LEDCore"]
    P["Pilotes<br>(JSON + JavaScript)"] --> B
    B --> C["Bluetooth LE"]
    C --> D["Barres et rubans LED"]
```

L'app ne contient **aucun protocole LED en dur**. Chaque famille d'appareils est décrite par un pilote : un fichier JSON avec l'identité de l'appareil, ses réglages Bluetooth et un peu de JavaScript qui traduit « rouge à 50 % » en octets.

- **Modifiable sur l'iPhone** : un pilote se crée, s'importe, s'exporte et se corrige sans recompiler l'app.
- **Isolé** : chaque pilote a son propre contexte JavaScript, sans accès au réseau ni aux fichiers.
- **Vérifié** : un pilote est essayé avant d'être enregistré. S'il échoue plus tard, l'app revient à une version précédente.

**Vie privée** : LEDCore n'a ni compte, ni publicité, ni suivi. Vos appareils, scènes et pilotes restent sur l'iPhone.

## Développement

| Dossier | Contenu |
|---|---|
| `ios-app/LEDCore` | App iPhone |
| `ios-app/LEDCoreWatch` | App Apple Watch |
| `ios-app/Common` | Moteur, Bluetooth et pilotes, communs aux deux apps |
| `ios-app/LEDCoreWidgets` | Widgets et Live Activity de l'iPhone |
| `ios-app/LEDCoreWatchWidgets` | Widgets de la montre |
| `ios-app/Shared` | Code commun aux apps et aux widgets |
| `ios-app/QuickJS` | Moteur JavaScript de la montre |
| `ios-app/CommonTests`, `LEDCoreTests`, `LEDCoreWatchTests` | Tests communs, de l'iPhone et de la montre |
| `led-drivers` | Pilotes intégrés et noyau JavaScript, écrits en TypeScript |

**Pilotes** (Node.js 24 ou plus récent) :

```bash
cd led-drivers
npm install
npm test
npm run build   # régénère les fichiers JavaScript et JSON embarqués dans l'app
```

**App** (adaptez le nom du simulateur) :

```bash
xcodebuild -project ios-app/LEDCore.xcodeproj -scheme LEDCore \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' test
xcodebuild -project ios-app/LEDCore.xcodeproj -scheme "LEDCore Watch App" \
  -destination 'platform=watchOS Simulator,name=Apple Watch SE 3 (44mm)' test
```

## Limites connues

- Les effets calculés par l'app et les scènes animées ont besoin que LEDCore soit à l'écran. Sinon, une couleur fixe les remplace.
- Les horaires de la barre Magic Light ne peuvent pas être relus, et restent à confirmer sur l'appareil.
- iOS arrête une Live Activity après 8 heures.
- Sur le cadran de la montre, une complication ouvre l'app. Le bouton marche/arrêt fonctionne dans la pile intelligente.
- Sans iPhone, la montre garde deux connexions Bluetooth au plus : un grand groupe réagit donc en plusieurs fois.

## Feuille de route

- [x] App autonome, sans serveur
- [x] Laboratoire et pilotes modifiables
- [x] Widgets, Live Activity et raccourcis
- [x] App Apple Watch
- [x] [Wiki Complet](https://github.com/h4469426pk-cpu/ledcore/wiki)

## Crédits et licence

Projet créé par [h4469426pk-cpu](https://github.com/h4469426pk-cpu).

LEDCore est distribué sous licence [GPL v3](LICENSE) : vous pouvez l'utiliser, le modifier et le partager. Si vous distribuez une version modifiée, publiez aussi son code sous la même licence.

Sur Apple Watch, les pilotes sont exécutés par [QuickJS-ng](https://github.com/quickjs-ng/quickjs), sous licence [MIT](ios-app/QuickJS/QuickJS-LICENSE.txt).

LEDCore est un projet indépendant, sans lien avec Geek Monkeys, Magic Light, ZENGGE ou Apple. Les marques citées appartiennent à leurs propriétaires.
