# Installation

LEDCore n'est pas sur l'App Store. Il faut un iPhone sous **iOS 26 ou plus récent**, et l'une de ces deux méthodes :

| | Installer l'IPA | Compiler avec Xcode |
|---|---|---|
| Matériel | Ordinateur pour préparer l'outil d'installation | Mac avec Xcode 27 |
| Difficulté | Facile | Moyenne |
| Widgets | Peuvent rester vides | Fiables |

## Installer l'IPA

L'IPA publié n'est **pas signé** : iOS le refuse tel quel. Un outil le signe avec votre compte Apple, puis l'installe.

1. Installez [AltStore Classic](https://faq.altstore.io), [SideStore](https://sidestore.io) ou [Sideloadly](https://sideloadly.io) en suivant son guide officiel.
2. Téléchargez `LEDCore-x.y.z.ipa` depuis la page [Releases](https://github.com/h4469426pk-cpu/ledcore/releases).
3. Installez le fichier :
   - **AltStore Classic ou SideStore** : sur l'iPhone, onglet **My Apps**, touchez **+**, puis choisissez l'IPA.
   - **Sideloadly** : branchez l'iPhone à l'ordinateur, glissez l'IPA dans la fenêtre, puis lancez l'installation.
4. Si iOS le demande, activez **Réglages > Confidentialité et sécurité > Mode développeur**, puis faites confiance à votre compte dans **Réglages > Général > VPN et gestion de l'appareil**.
5. Ouvrez LEDCore et autorisez le Bluetooth.

> [!WARNING]
> Téléchargez l'IPA **uniquement depuis ce dépôt**. Un IPA trouvé ailleurs a pu être modifié.

> [!IMPORTANT]
> Avec un compte Apple gratuit, l'app expire après **7 jours**. Renouvelez-la depuis l'outil avant cette date. Ne supprimez pas l'app pour la réinstaller : vous perdriez vos appareils, vos scènes et vos pilotes.

> [!NOTE]
> Si l'outil propose de retirer les extensions, refusez : elles contiennent les widgets et la Live Activity. Certains outils renomment l'espace partagé entre l'app et ses widgets, qui restent alors vides. L'app elle-même n'est pas concernée.

AltStore PAL, la version européenne, n'accepte que les apps validées par Apple. Utilisez AltStore Classic.

## Compiler avec Xcode

1. Clonez le dépôt :

   ```bash
   git clone https://github.com/h4469426pk-cpu/ledcore.git
   ```

2. Créez le fichier `ios-app/Local.xcconfig` avec l'identifiant de votre équipe Apple. Git l'ignore, il reste chez vous.

   ```
   DEVELOPMENT_TEAM = XXXXXXXXXX
   ```

3. Remplacez les identifiants du projet par les vôtres :
   - `app.ledcore.j89xfmxh`, dans les réglages des cibles ;
   - `group.com.ledcore.shared`, dans les deux fichiers `.entitlements` et dans `ios-app/Shared/SharedLights.swift`.
4. Ouvrez `ios-app/LEDCore.xcodeproj`, choisissez votre iPhone, puis lancez le schéma `LEDCore`.

> [!TIP]
> Pas d'iPhone sous la main ? L'app tourne dans le simulateur avec une barre et deux rubans fictifs. C'est pratique pour découvrir l'interface et écrire un pilote sans risque, mais rien n'y est envoyé en Bluetooth.

## Avant une mise à jour

Exportez vos pilotes personnels (voir [Partager un pilote](Partager-un-pilote#exporter)). Une mise à jour normale garde vos données ; une suppression de l'app les efface.

Ensuite : [Premiers pas](Premiers-pas).
