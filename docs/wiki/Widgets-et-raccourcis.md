# Widgets et raccourcis

<p align="center">
  <img src="https://raw.githubusercontent.com/h4469426pk-cpu/ledcore/main/docs/screenshot/widgets.png" width="210" alt="Widgets LEDCore">
  <img src="https://raw.githubusercontent.com/h4469426pk-cpu/ledcore/main/docs/screenshot/screen-lock.png" width="210" alt="Live Activity">
  <img src="https://raw.githubusercontent.com/h4469426pk-cpu/ledcore/main/docs/screenshot/raccourci.png" width="210" alt="Actions dans l'app Raccourcis">
</p>

## Widgets

1. Appui long sur l'écran d'accueil, puis **Modifier > Ajouter un widget**.
2. Cherchez **LEDCore** et choisissez la taille petite, moyenne ou grande.
3. Appui long sur le widget, puis **Modifier le widget**, pour choisir les LED et les groupes.

> [!NOTE]
> Un widget vide après une installation par IPA vient souvent de l'outil de signature. Voir [Installation](Installation#installer-lipa).

## Live Activity et Dynamic Island

Activez-la dans **Réglages > Live Activity & Dynamic Island**. L'aperçu en haut de l'écran montre chaque changement.

- **Démarrage automatique** : elle paraît quand LEDCore, un widget ou un raccourci allume une LED, et se ferme quand toutes sont éteintes.
- **Densité** : Compacte (marche et arrêt), Standard (avec la luminosité) ou Complète (avec les pastilles).
- **Afficher maintenant** la fait revenir si vous l'avez balayée.

> [!NOTE]
> iOS arrête toute Live Activity après 8 heures, et n'active ses boutons qu'une fois l'iPhone déverrouillé, par exemple par Face ID.

## Raccourcis et Siri

| Action | Ce qu'elle fait |
|---|---|
| **Allumer ou éteindre les LED** | Sans appareil choisi, agit sur toutes |
| **Changer la couleur des LED** | Couleur de la liste, ou code comme `#FF8800` tapé dans la recherche |
| **Régler la luminosité des LED** | De 1 à 100 % |
| **Activer une scène ou un effet LED** | Scènes de LEDCore et effets des appareils |
| **Envoyer une trame BLE** | Envoie des octets bruts à un appareil |

Exemples de phrases : « Allume les LED avec LEDCore », « Mets LEDCore en rouge ».

> [!TIP]
> **Envoyer une trame BLE** donne accès à une fonction que le pilote ne connaît pas encore. Pratique pour utiliser une trame découverte au [Laboratoire](Laboratoire) avant de l'ajouter au pilote.

> [!WARNING]
> Cette action envoie les octets **tels quels**. Le checksum n'est pas calculé : il doit déjà être dans la trame. N'envoyez que des trames que vous avez testées.

Un raccourci échoue avec « fuzzer en cours » si le Laboratoire est en train d'essayer des trames sur la même LED : arrêtez d'abord le fuzzer.

Les scènes animées demandent que LEDCore soit à l'écran. Sinon, une couleur fixe les remplace.
