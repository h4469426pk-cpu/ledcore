# Wiki de LEDCore

LEDCore pilote des barres et rubans LED Bluetooth depuis l'iPhone, sans compte, sans serveur et sans Internet. Ce wiki explique comment l'utiliser et, surtout, **comment lui apprendre à parler à une nouvelle LED**.

<p align="center">
  <img src="https://raw.githubusercontent.com/h4469426pk-cpu/ledcore/main/docs/screenshot/pilotage.png" width="230" alt="Onglet Pilotage">
  <img src="https://raw.githubusercontent.com/h4469426pk-cpu/ledcore/main/docs/screenshot/construct.png" width="230" alt="Laboratoire, étape Construire">
  <img src="https://raw.githubusercontent.com/h4469426pk-cpu/ledcore/main/docs/screenshot/pilotes.png" width="230" alt="Liste des pilotes Bluetooth">
</p>

## Par où commencer ?

| Vous voulez… | Lisez |
|---|---|
| Installer l'app | [Installation](Installation) |
| Connecter votre première LED | [Premiers pas](Premiers-pas) |
| Utiliser couleurs, scènes, groupes et horaires | [Piloter ses LED](Piloter-ses-LED) |
| Commander sans ouvrir l'app | [Widgets et raccourcis](Widgets-et-raccourcis) |
| **Créer un pilote sans écrire de code** | [Tutoriel : pilote sans code](Tutoriel-pilote-sans-code) |
| **Créer un pilote en JavaScript** | [Tutoriel : pilote en JavaScript](Tutoriel-pilote-en-JavaScript) |
| **Modifier un pilote existant** | [Modifier un pilote](Modifier-un-pilote) |
| Régler un problème | [Aide et pannes](Aide-et-pannes) |

## Ma LED n'est pas reconnue : que faire ?

```mermaid
flowchart TD
    A["Ma LED n'est pas reconnue"] --> B{"Un pilote existant<br>la fait-il clignoter ?"}
    B -- Oui --> C["C'est fini.<br>Gardez ce pilote."]
    B -- Presque --> D["Modifier un pilote"]
    B -- Non --> E{"Quelqu'un a-t-il partagé<br>un pilote pour elle ?"}
    E -- Oui --> F["Partager un pilote<br>(partie Importer)"]
    E -- Non --> G{"Connaissez-vous<br>ses trames ?"}
    G -- Non --> H["Trouver un protocole"]
    H --> I
    G -- Oui --> I{"A-t-elle besoin d'une initialisation,<br>d'une horloge ou d'un calcul spécial ?"}
    I -- "Non, ou je ne sais pas" --> J["Tutoriel :<br>pilote sans code"]
    I -- Oui --> K["Tutoriel :<br>pilote en JavaScript"]
```

> [!TIP]
> Essayez toujours les 25 pilotes intégrés en premier : voir [Appareils compatibles](Appareils-compatibles). Beaucoup de LED vendues sous des marques différentes utilisent la même puce et le même protocole. La marche à suivre est dans [Premiers pas](Premiers-pas#ma-led-napparaît-pas-ou-nest-pas-reconnue).

## Parcours conseillé pour créer un pilote

1. [Comprendre les pilotes](Comprendre-les-pilotes) : octets, trames, UUID et checksum, expliqués simplement.
2. [Tutoriel : pilote sans code](Tutoriel-pilote-sans-code) : votre premier pilote, de bout en bout.
3. [Trouver un protocole](Trouver-un-protocole) : quand vous ne connaissez pas encore les trames.
4. [Tutoriel : pilote en JavaScript](Tutoriel-pilote-en-JavaScript) : quand les blocs ne suffisent plus.
5. [Recettes de pilotes](Recettes-de-pilotes) : des morceaux prêts à copier.

Gardez sous la main les pages de référence : [Laboratoire](Laboratoire), [Format du fichier pilote](Format-du-fichier-pilote) et [API JavaScript](API-JavaScript).

> [!WARNING]
> N'explorez que **vos propres appareils**. Une trame inconnue peut changer leurs réglages, et commander la LED d'un voisin sans son accord n'est pas permis.
