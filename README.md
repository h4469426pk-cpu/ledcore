# LEDCore

**Pilotez vos rubans, barres, ampoules et panneaux LED Bluetooth depuis l'iPhone, sans compte, sans serveur et sans Internet.**

LEDCore remplace les applications fournies avec les éclairages LED bon marché. Une seule app commande des marques différentes grâce à ses **25 pilotes intégrés** ([matériel pris en charge](#matériel-pris-en-charge)), et vous pouvez lui apprendre à parler à de nouveaux appareils directement depuis l'iPhone.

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
- [Apple Watch](#apple-watch)
- [Premiers pas](#premiers-pas)
- [Comment ça marche](#comment-ça-marche)
- [Développement](#développement)
- [Limites connues](#limites-connues)
- [Wiki](#wiki)
- [Crédits et licence](#crédits-et-licence)

**Le guide complet est dans le [wiki](../../wiki)**, avec les tutoriels pour créer un pilote.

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

LEDCore contient 25 pilotes. Deux sont mis au point sur de vrais appareils, les autres (*) attendent vos retours.

| Pilote intégré | App d'origine | Nom Bluetooth | Modèle de référence |
|---|---|---|---|
| Magic Light (barre LED) | Magic Light | `MELK…`, `ELK-…` | Barre LED Geek Monkeys, SKU 9279696 |
| Zengge / LEDnetWF (rubans LED) | ZENGGE | `LEDnetWF…` | Ruban RGB Gaming Geek Monkeys 5 m, SKU 9250707 |
| ELK-BLEDOM (rubans) * | Lotus Lantern, duoCo Strip, auraLED | `ELK-BLE…`, `ELK-BTC…` | ELK-BLEDOM, BLEDOB, BLEDDM |
| ELK-BULB (ampoules et lampes) * | Lotus Lantern | `ELK-BULB…`, `ELK-LAMPL…` | ELK-BULB, ELK-LAMPL |
| LED LAMP (rubans) * | LED LAMP | `LEDBLE…` | Contrôleurs LEDBLE |
| JACKYLED (ruban USB) * | LEDBLE | `LED-…`, `JACKYLED…` | Contrôleur USB JACKYLED |
| Triones * | Triones, HappyLighting | `Triones…`, `QHM-…` | Ampoules et rubans Triones |
| Dream (rubans adressables) * | – | `Dream~…`, `Dream-…` | Contrôleurs Dream |
| Magic Blue (ampoules) * | Magic Blue | `LEDBlue…`, `LEDBLE…` | Magic Blue, LEDBlue |
| BJ_LED (rubans) * | MohuanLED | `BJ_LED…` | Rubans USB MohuanLED |
| SP110E (rubans adressables) * | LED Hue | `SP110E…` | Contrôleur SP110E |
| L7161 (rubans), sans les effets * | Hi Lighting | `L7161` | Contrôleur L7161 |
| Govee H6001 (ampoule) * | Govee Home | `…H6001…` | Ampoule Govee ou Minger H6001 |
| Govee rubans * | Govee Home | `…H6127…` | H6113, H6127, H6159 |
| Govee ampoules et lampes * | Govee Home | `…H6004…` | H6004, H6005, H6052, H6058, H613B, H613D |
| Govee RGBIC, une couleur à la fois * | Govee Home | `…H6199…` | H6053, H6072, H6102, H6199, H617A, H617E |
| Philips Hue Bluetooth, sans pont * | Philips Hue | `Hue…` | Lampes Hue Bluetooth, à mettre d'abord en mode association |
| Neewer RGB (panneaux vidéo) * | Neewer | `…RGB660…` | RGB176, 18, 190, 450, 480, 530, 650, 660, 960, P200, P280, SL70, SL80 |
| Neewer bicolore (panneaux vidéo) * | Neewer | `…SNL660…` | SNL480 à SNL1920, NL140, SRP16, SRP18, WRP18, ZRP16 |
| Neewer Home (néons et panneaux) * | Neewer | `NH-PD…` | Série NH-PD |
| MiPow Playbulb, sans les effets * | Playbulb X | `PLAYBULB…` | Séries BTL2xx à BTL5xx |
| X Rocker (fauteuils de jeu) * | X Rocker | `XROCKER…` | Fauteuils X Rocker RGB |
| DMRRBA (lampes) * | – | `DMRRBA…` | DMRRBA-007 |

\* Écrit d'après la documentation d'autres projets, pas encore essayé avec LEDCore sur un vrai appareil. Un retour, bon ou mauvais, est bienvenu. Les Govee récents (échanges chiffrés) et les Neewer « Infinity » (adresse MAC exigée, qu'iOS ne donne pas) ne sont pas pris en charge.

Plusieurs pilotes proposés, lampe Hue, modèle Govee inconnu : voir [Appareils compatibles](../../wiki/Appareils-compatibles). D'autres appareils au nom semblable peuvent fonctionner, sans garantie. Pour les autres, créez un pilote dans le Laboratoire ou importez-en un.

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
- Vous voulez l'app Apple Watch ? Lisez d'abord [son avertissement](#installer-lapp-sur-la-montre).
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

## Apple Watch

LEDCore a une app pour Apple Watch. Elle commande vos LED avec l'iPhone ou sans lui.

### Compatibilité

| Élément | Nécessaire |
|---|---|
| Montre | Apple Watch sous **watchOS 27** ou plus récent |
| iPhone | Jumelé à la montre, avec LEDCore installé |
| LED | Les mêmes que sur l'iPhone, avec les mêmes pilotes |

L'app Apple Watch est récente : elle a surtout été essayée en simulateur.

### Installer l'app sur la montre

> [!WARNING]
> Les outils de sideloading iOS (comme AltStore ou SideStore) gèrent généralement mal ou pas du tout les extensions `watchkitapp` avec un compte gratuit.

Pour avoir l'app sur la montre, préférez donc Xcode :

1. Suivez les étapes de [Compiler avec Xcode](#compiler-avec-xcode) et lancez le schéma `LEDCore` sur l'iPhone.
2. Choisissez le schéma `LEDCore Watch App` et votre montre, puis lancez-le. Si la montre le demande, activez son mode développeur.
3. Ouvrez LEDCore sur l'iPhone, puis sur la montre : vos LED, groupes, scènes, pilotes et thème y arrivent tout seuls.

### Ce que fait la montre

| Fonction | Sur la montre |
|---|---|
| Allumer, éteindre, « Tout contrôler » et groupes | Oui |
| Luminosité | Oui, avec la couronne |
| Couleurs, blancs, scènes et effets | Oui |
| Mise à l'heure de l'horloge de la LED | Oui, selon le modèle |
| Widget | Oui, avec un bouton marche/arrêt dans la pile intelligente |
| Complication | Oui, elle ouvre l'app |
| Siri | Oui, par exemple « Allume les LED avec LEDCore » |
| Ajouter une LED, créer un groupe, modifier un pilote | Non, sur l'iPhone seulement |

### Avec ou sans iPhone

- **iPhone joignable** : la montre lui envoie l'ordre, et il commande la LED. Il n'y a rien à régler.
- **iPhone absent** : la montre commande la LED elle-même, en Bluetooth. Il faut d'abord associer chaque LED, une seule fois :
  1. Fermez LEDCore sur l'iPhone, pour libérer la LED.
  2. Sur la montre, touchez **Sans iPhone** en bas de la liste.
  3. Choisissez votre LED, puis l'appareil Bluetooth qui lui correspond. Les plus proches sont en haut.
  4. Si la bonne LED a clignoté, touchez **Oui, associer**.

### Limites sur la montre

- Sans iPhone, la montre garde deux connexions Bluetooth au plus : un grand groupe réagit en plusieurs fois.
- Les effets synchronisés ont besoin que LEDCore reste ouvert, sur l'iPhone ou sur la montre selon l'appareil qui commande.
- Le widget et Siri peuvent ne pas joindre l'iPhone quand l'app de la montre est fermée. Associer vos LED limite ce problème.

## Premiers pas

1. Fermez l'app d'origine de vos LED : certains modèles n'acceptent qu'une connexion à la fois.
2. Dans l'onglet **Appareils**, touchez votre LED. LEDCore propose le pilote adapté, puis la fait clignoter. Si rien ne clignote, essayez un autre protocole.
3. Commandez-la dans l'onglet **Pilotage**.
4. Pour l'écran verrouillé, activez **Réglages > Live Activity & Dynamic Island**.

## Comment ça marche

```mermaid
flowchart LR
    A["App, widgets,<br>raccourcis"] --> B["Moteur LEDCore"]
    P["Pilotes<br>(JSON + JavaScript)"] --> B
    B --> C["Bluetooth LE"]
    C --> D["Rubans, barres,<br>ampoules, panneaux"]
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
- La plupart des pilotes intégrés n'ont pas encore été essayés sur un vrai appareil : ils sont marqués * dans le [tableau](#matériel-pris-en-charge).
- Les horaires ne sont gérés que par les pilotes Magic Light et Zengge.
- Les horaires de la barre Magic Light ne peuvent pas être relus, et restent à confirmer sur l'appareil.
- iOS arrête une Live Activity après 8 heures.
- L'app Apple Watch a [ses propres limites](#limites-sur-la-montre).

## Wiki

> [!IMPORTANT]
> Ce README donne seulement une vue d'ensemble. **Le mode d'emploi complet est dans le [wiki](../../wiki).** Lisez-le avant de créer ou de modifier un pilote : une trame inconnue peut changer les réglages d'une LED.

| Vous voulez… | Pages du wiki |
|---|---|
| Installer l'app et connecter une première LED | [Installation](../../wiki/Installation), [Premiers pas](../../wiki/Premiers-pas) |
| Utiliser les couleurs, scènes, groupes et horaires | [Piloter ses LED](../../wiki/Piloter-ses-LED) |
| Commander sans ouvrir l'app | [Widgets et raccourcis](../../wiki/Widgets-et-raccourcis) |
| Savoir si ma LED est compatible | [Appareils compatibles](../../wiki/Appareils-compatibles) |
| Comprendre ce qu'est un pilote | [Comprendre les pilotes](../../wiki/Comprendre-les-pilotes) |
| **Créer un pilote sans écrire de code** | [Tutoriel : pilote sans code](../../wiki/Tutoriel-pilote-sans-code) |
| **Créer un pilote en JavaScript** | [Tutoriel : pilote en JavaScript](../../wiki/Tutoriel-pilote-en-JavaScript), [Recettes](../../wiki/Recettes-de-pilotes) |
| Trouver les trames d'une LED inconnue | [Trouver un protocole](../../wiki/Trouver-un-protocole), [Laboratoire](../../wiki/Laboratoire) |
| Corriger, importer ou partager un pilote | [Modifier un pilote](../../wiki/Modifier-un-pilote), [Partager un pilote](../../wiki/Partager-un-pilote) |
| Consulter la référence technique | [Format du fichier pilote](../../wiki/Format-du-fichier-pilote), [API JavaScript](../../wiki/API-JavaScript) |
| Régler un problème | [Aide et pannes](../../wiki/Aide-et-pannes), [Questions fréquentes](../../wiki/Questions-frequentes) |
| Participer au projet | [Contribuer](../../wiki/Contribuer) |

**Votre LED n'est pas reconnue ?** Essayez d'abord les pilotes intégrés, puis suivez le [tutoriel sans code](../../wiki/Tutoriel-pilote-sans-code).

## Crédits et licence

Projet créé par [h4469426pk-cpu](https://github.com/h4469426pk-cpu).

LEDCore est distribué sous licence [GPL v3](LICENSE) : vous pouvez l'utiliser, le modifier et le partager. Si vous distribuez une version modifiée, publiez aussi son code sous la même licence.

Sur Apple Watch, les pilotes sont exécutés par [QuickJS-ng](https://github.com/quickjs-ng/quickjs), sous licence [MIT](ios-app/QuickJS/QuickJS-LICENSE.txt).

Les pilotes marqués * s'appuient sur les protocoles documentés par [govee_btled](https://github.com/chvolkmann/govee_btled), [Govee-Reverse-Engineering](https://github.com/egold555/Govee-Reverse-Engineering), [homebridge-govee](https://github.com/bwp91/homebridge-govee), [Govee-H6127-Reverse-Engineering](https://github.com/BeauJBurroughs/Govee-H6127-Reverse-Engineering), [govee-h6159-light-strip-reverse-engineer](https://github.com/jurassic-marc/govee-h6159-light-strip-reverse-engineer), [L7161-rgb-led-strip-ble-controller](https://github.com/jukkas/L7161-rgb-led-strip-ble-controller), [JACKYLED-BLE-RGB-LED-Strip-controller](https://github.com/kquinsland01/JACKYLED-BLE-RGB-LED-Strip-controller), [elkbledom](https://github.com/dave-code-ruiz/elkbledom), [saberlight](https://github.com/madhead/saberlight), [ha-triones](https://github.com/sysofwan/ha-triones), [magicblue](https://github.com/Betree/magicblue), [led-ble](https://github.com/Bluetooth-Devices/led-ble), [bj_led](https://github.com/8none1/bj_led), [SP110E](https://github.com/roslovets/SP110E), [HueBLE](https://github.com/flip-dots/HueBLE), [NeewerLite](https://github.com/keefo/NeewerLite), [NeewerLite-Python](https://github.com/taburineagle/NeewerLite-Python) et [Mipow-Playbulb-BTL201](https://github.com/Heckie75/Mipow-Playbulb-BTL201).

LEDCore est un projet indépendant, sans lien avec Geek Monkeys, Magic Light, ZENGGE, Apple ou une autre marque citée. Les marques citées appartiennent à leurs propriétaires.
