# LEDCore

**Pilotez vos barres et rubans LED Bluetooth depuis l'iPhone, sans compte, sans serveur et sans Internet.**

LEDCore remplace les applications fournies avec les éclairages LED bon marché. Une seule app commande des marques différentes, et vous pouvez lui apprendre à parler à de nouveaux appareils directement depuis l'iPhone.

![iOS 26+](https://img.shields.io/badge/iOS-26%2B-black)
![Swift 6](https://img.shields.io/badge/Swift-6-orange)
![Bluetooth LE](https://img.shields.io/badge/Bluetooth-LE-blue)
[![Licence GPL v3](https://img.shields.io/badge/licence-GPL%20v3-green)](LICENSE)

<!--
  CAPTURES D'ÉCRAN
  1. Déposez vos images dans docs/screenshots/
  2. Remplacez chaque « 📷 … » par la balise <img> en commentaire juste à côté.
-->

<table>
  <tr>
    <td align="center" width="33%"><br><br>📷 <em>Pilotage</em><br><br><br><!-- <img src="docs/screenshots/pilotage.png" width="240" alt="Onglet Pilotage"> --></td>
    <td align="center" width="33%"><br><br>📷 <em>Réglage d'une LED</em><br><br><br><!-- <img src="docs/screenshots/couleur.png" width="240" alt="Réglage de la couleur"> --></td>
    <td align="center" width="33%"><br><br>📷 <em>Écran verrouillé</em><br><br><br><!-- <img src="docs/screenshots/ecran-verrouille.png" width="240" alt="Live Activity sur l'écran verrouillé"> --></td>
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
    <td align="center" width="33%"><br><br>📷 <em>Effets</em><br><br><br><!-- <img src="docs/screenshots/effets.png" width="240" alt="Effets"> --></td>
    <td align="center" width="33%"><br><br>📷 <em>Scènes</em><br><br><br><!-- <img src="docs/screenshots/scenes.png" width="240" alt="Scènes"> --></td>
    <td align="center" width="33%"><br><br>📷 <em>Horaires</em><br><br><br><!-- <img src="docs/screenshots/horaires.png" width="240" alt="Horaires"> --></td>
  </tr>
</table>

### Commander sans ouvrir l'app

- **Widgets** petit, moyen et grand, avec boutons.
- **Live Activity et Dynamic Island** : marche, luminosité, couleurs et scènes depuis l'écran verrouillé.
- **Raccourcis et Siri** : allumer, changer la couleur ou la luminosité, lancer une scène, envoyer une trame brute.

<table>
  <tr>
    <td align="center" width="33%"><br><br>📷 <em>Widgets</em><br><br><br><!-- <img src="docs/screenshots/widgets.png" width="240" alt="Widgets"> --></td>
    <td align="center" width="33%"><br><br>📷 <em>Dynamic Island</em><br><br><br><!-- <img src="docs/screenshots/dynamic-island.png" width="240" alt="Dynamic Island"> --></td>
    <td align="center" width="33%"><br><br>📷 <em>Raccourcis</em><br><br><br><!-- <img src="docs/screenshots/raccourcis.png" width="240" alt="Raccourcis"> --></td>
  </tr>
</table>

### Personnaliser

- Interface Liquid Glass, avec quatre apparences, trois opacités de verre et quatre palettes.
- Mode **Caméléon** : l'app prend la couleur de vos LED.
- Mode **RGB Wave** : l'app fait défiler l'arc-en-ciel.
- Quatre icônes au choix.

<table>
  <tr>
    <td align="center" width="50%"><br><br>📷 <em>Apparence</em><br><br><br><!-- <img src="docs/screenshots/apparence.png" width="240" alt="Réglages d'apparence"> --></td>
    <td align="center" width="50%"><br><br>📷 <em>Réglages de la Live Activity</em><br><br><br><!-- <img src="docs/screenshots/live-activity.png" width="240" alt="Réglages de la Live Activity"> --></td>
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
    <td align="center" width="33%"><br><br>📷 <em>Explorer</em><br><br><br><!-- <img src="docs/screenshots/explorer.png" width="240" alt="Laboratoire, Explorer"> --></td>
    <td align="center" width="33%"><br><br>📷 <em>Construire</em><br><br><br><!-- <img src="docs/screenshots/construire.png" width="240" alt="Laboratoire, Construire"> --></td>
    <td align="center" width="33%"><br><br>📷 <em>Pilotes</em><br><br><br><!-- <img src="docs/screenshots/pilotes.png" width="240" alt="Liste des pilotes"> --></td>
  </tr>
</table>

## Matériel pris en charge

| Pilote intégré | App d'origine | Nom Bluetooth | Modèle de référence |
|---|---|---|---|
| Magic Light (barre LED) | Magic Light | `MELK…`, `ELK-…` | Barre LED Geek Monkeys, SKU 9279696 |
| Zengge / LEDnetWF (rubans LED) | ZENGGE | `LEDnetWF…` | Ruban RGB Gaming Geek Monkeys 5 m, SKU 9250707 |

D'autres appareils au nom semblable peuvent fonctionner, sans garantie. Pour les autres, créez un pilote dans le Laboratoire ou importez-en un.

## Installation

LEDCore n'est pas sur l'App Store : il faut compiler l'app soi-même.

**Il vous faut :**

- un Mac avec Xcode 27 ;
- un iPhone sous iOS 26 ou plus récent ;
- un compte développeur Apple, pour signer l'app.

**Étapes :**

1. Téléchargez ou clonez ce dépôt.
2. Créez le fichier `ios-app/Local.xcconfig` avec l'identifiant de votre équipe. Git l'ignore, il reste chez vous.

   ```
   DEVELOPMENT_TEAM = XXXXXXXXXX
   ```

3. Remplacez les identifiants du projet par les vôtres :
   - `app.ledcore.j89xfmxh`, dans les réglages des cibles ;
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
| `ios-app/LEDCore` | App iPhone : interface, moteur, Bluetooth |
| `ios-app/LEDCoreWidgets` | Widgets et Live Activity |
| `ios-app/Shared` | Code commun à l'app et aux widgets |
| `ios-app/LEDCoreTests` | Tests de l'app |
| `led-drivers` | Pilotes intégrés et noyau JavaScript, écrits en TypeScript |
| `reference` | Notes et scripts ayant servi à comprendre les protocoles |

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
```

## Limites connues

- Les effets calculés par l'app et les scènes animées ont besoin que LEDCore soit à l'écran. Sinon, une couleur fixe les remplace.
- Les horaires de la barre Magic Light ne peuvent pas être relus, et restent à confirmer sur l'appareil.
- iOS arrête une Live Activity après 8 heures.

## Feuille de route

- [x] App autonome, sans serveur
- [x] Laboratoire et pilotes modifiables
- [x] Widgets, Live Activity et raccourcis
- [ ] App Apple Watch
- [ ] Wiki complet

## Crédits et licence

Projet créé par [h4469426pk-cpu](https://github.com/h4469426pk-cpu).

Le protocole LEDnetWF a été compris grâce au travail d'Alexander Demin, dont les fichiers sont dans `reference/bouvens-lednetwf-46cc`, sous licence GPL v3. Ils servent de documentation et ne sont pas inclus dans l'app.

LEDCore est distribué sous licence [GPL v3](LICENSE) : vous pouvez l'utiliser, le modifier et le partager. Si vous distribuez une version modifiée, publiez aussi son code sous la même licence.

LEDCore est un projet indépendant, sans lien avec Geek Monkeys, Magic Light, ZENGGE ou Apple. Les marques citées appartiennent à leurs propriétaires.
