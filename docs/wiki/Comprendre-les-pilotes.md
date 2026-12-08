# Comprendre les pilotes

Cette page explique les mots utilisés dans tout le wiki. Aucune connaissance n'est nécessaire. Comptez dix minutes.

## À quoi sert un pilote ?

Une LED Bluetooth ne comprend pas « rouge à 50 % ». Elle comprend une suite de nombres, différente selon le fabricant. Le **pilote** est le traducteur.

```mermaid
flowchart LR
    A["Vous touchez<br>« rouge »"] --> B["LEDCore demande<br>color r=255 g=0 b=0"]
    B --> C["Le pilote traduit :<br>7e 00 05 03 ff 00 00 00 ef"]
    C --> D["Bluetooth"]
    D --> E["La LED<br>devient rouge"]
```

Un pilote est un simple fichier qui contient :

- son **identité** : nom, marque, auteur, icône ;
- de quoi **reconnaître** la LED : des mots-clés cherchés dans son nom Bluetooth ;
- les **réglages Bluetooth** : où écrire, et à quel rythme ;
- la **traduction** : des trames composées avec des blocs, du code JavaScript, ou les deux.

## Les octets et l'hexadécimal

Un **octet** est un nombre de 0 à 255. On l'écrit souvent en **hexadécimal**, avec deux caractères de `00` à `ff` :

| Décimal | Hexadécimal | Souvent utilisé pour |
|---:|:---:|---|
| 0 | `00` | Éteint, rien |
| 1 | `01` | Allumé, premier numéro |
| 100 | `64` | 100 % |
| 126 | `7e` | Début de trame de certaines LED |
| 239 | `ef` | Fin de trame de certaines LED |
| 255 | `ff` | Maximum |

En JavaScript, on ajoute `0x` devant : `0x7e` et `126` sont le même nombre.

> [!TIP]
> La calculatrice du Mac convertit les deux écritures en mode **Programmeur**. Retenez surtout `64` = 100 et `ff` = 255 : un octet qui s'arrête à `64` est sans doute un pourcentage.

## La trame

Une **trame** est une suite d'octets envoyée d'un coup. Voici celle qui met une LED de type ELK en rouge :

| Position | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 |
|---|:-:|:-:|:-:|:-:|:-:|:-:|:-:|:-:|:-:|
| Octet | `7e` | `00` | `05` | `03` | `ff` | `00` | `00` | `00` | `ef` |
| Rôle | Début | | Commande | Type | **Rouge** | **Vert** | **Bleu** | | Fin |

Pour du vert, seuls les octets 4 et 5 changent : `7e 00 05 03 00 ff 00 00 ef`. Créer un pilote, c'est surtout trouver **quels octets changent** et les remplacer par des variables.

> [!IMPORTANT]
> Dans LEDCore, les positions commencent à **0**. « Octet 4 » désigne donc le cinquième.

## Le checksum

Certaines LED vérifient que la trame n'a pas été abîmée. Elles attendent un octet calculé à partir des autres : le **checksum**, ou somme de contrôle. S'il est faux, la LED ignore la trame, **sans aucun message**.

Le plus courant est la somme des octets, dont on garde les deux derniers caractères hexadécimaux :

```
a5 + 02 + 03 + ff + 00 + 00 = 1a9   →   a9
```

La trame complète est `a5 02 03 ff 00 00 a9`.

LEDCore sait calculer :

| Type | Principe |
|---|---|
| **Somme 8 bits** | Addition des octets |
| **XOR** | « Ou exclusif » entre les octets |
| **CRC-8** | Calcul plus solide, avec un polynôme et des options |
| **JS personnalisé** | Votre propre formule |

Pour reconnaître lequel est utilisé, voir [Trouver un protocole](Trouver-un-protocole#reconnaître-le-checksum).

## Services, caractéristiques et UUID

Un appareil Bluetooth est rangé comme un immeuble :

- un **service** est un étage ;
- une **caractéristique** est une porte de cet étage ;
- un **UUID** est le numéro écrit dessus, comme `FFF3` ou un texte de 36 caractères.

| Porte | Rôle | Obligatoire |
|---|---|---|
| **Écriture** | LEDCore y dépose les trames | Oui |
| **Notification** | La LED y renvoie son état | Non |

Une écriture peut être **avec réponse** (la LED confirme chaque trame) ou **sans réponse** (plus rapide, mais sans confirmation).

> [!NOTE]
> « Avec réponse » confirme seulement que la trame est **arrivée**. La LED peut l'avoir reçue et l'ignorer, parce que son contenu ne lui convient pas.

## Le nom Bluetooth et les mots-clés

Une LED allumée annonce son nom, par exemple `LEDnetWF0200`. Un pilote qui a le mot-clé `LEDnet` la reconnaît.

- Les majuscules ne comptent pas.
- Le mot-clé doit être **au début d'un mot** : `ELK-` reconnaît `ELK-BLEDOM`, mais pas `BELK-1`.
- Si plusieurs pilotes correspondent, le mot-clé le plus long l'emporte.

## Blocs ou JavaScript ?

| | Blocs (sans code) | JavaScript |
|---|---|---|
| Où | [Laboratoire](Laboratoire) | Éditeur de pilote |
| Marche, couleur, luminosité, effets | Oui | Oui |
| Checksum et compteur | Oui | Oui |
| Blancs | Déduits de la couleur | Au choix |
| Trame d'initialisation à la connexion | Non | Oui |
| Mise à l'heure et horaires | Non | Oui |
| Vitesse inversée, valeurs bornées | Non | Oui |
| Lire l'état renvoyé par la LED | Non | Oui |

> [!TIP]
> Commencez par les blocs. Vous pourrez ajouter un peu de code **à côté** plus tard, sans rien refaire : les trames du Laboratoire et le code vivent dans le même pilote. Voir la recette [Trames du Laboratoire et initialisation](Recettes-de-pilotes#trames-du-laboratoire-et-initialisation).

## Ce qui vous protège

- Chaque pilote tourne **à part** : il n'a accès ni au réseau, ni aux fichiers, ni au Bluetooth. Il calcule des octets, et l'app les envoie.
- Avant d'enregistrer, LEDCore **exécute toutes les commandes** du pilote sans rien envoyer.
- Un pilote qui tombe en panne plus tard est remplacé par sa version précédente, si elle existe.

> [!CAUTION]
> Ces protections concernent **l'iPhone**, pas la LED. LEDCore ne peut pas savoir si une trame correcte va dérégler votre appareil. Lisez [les règles de sécurité](Trouver-un-protocole#règles-de-sécurité) avant d'essayer des trames inconnues.

Ensuite : [Tutoriel : pilote sans code](Tutoriel-pilote-sans-code).
