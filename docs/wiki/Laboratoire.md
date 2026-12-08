# Laboratoire

Référence des quatre étapes du Laboratoire (**Réglages > Laboratoire**). Pour apprendre à s'en servir, suivez plutôt le [tutoriel](Tutoriel-pilote-sans-code).

> [!WARNING]
> Une trame envoyée depuis le Laboratoire part **réellement** vers la LED. Lisez d'abord les [règles de sécurité](Trouver-un-protocole#règles-de-sécurité).

## Explorer

<img src="https://raw.githubusercontent.com/h4469426pk-cpu/ledcore/main/docs/screenshot/explorer.png" width="220" align="right" alt="Étape Explorer">

| Section | Contenu |
|---|---|
| **Appareil étudié** | Vos LED appairées, ou une recherche des autres appareils |
| **Identité** | Nom, signal, MTU, services annoncés, données constructeur |
| **Services et caractéristiques** | Canaux de la LED, avec **Écrire ici**, **Lire** et **Écouter** |
| **Capture en direct** | Trames envoyées (**TX**) et reçues (**RX**) |

- Le **MTU** indique la taille maximale d'un envoi. Une trame plus longue que sa valeur « utile » risque d'être refusée ou coupée.
- Une LED connectée ne s'annonce plus. Pour lire son annonce, déconnectez-la, puis lancez une recherche.
- **Vider** efface la liste à l'écran, pas la Console.
- Un appui long sur une trame permet de la copier ou de l'ouvrir dans le constructeur.

> [!NOTE]
> La capture montre les échanges de **LEDCore** seulement, jamais ceux d'une autre app.

<br clear="right">

## Construire

<img src="https://raw.githubusercontent.com/h4469426pk-cpu/ledcore/main/docs/screenshot/construct.png" width="220" align="right" alt="Étape Construire">

| Bloc | Valeur envoyée |
|---|---|
| **Octet** | Fixe, en hexadécimal |
| **R**, **G**, **B** | 0 à 255 |
| **Lum 0-100** | 1 à 100 |
| **Lum 0-255** | 3 à 255, proportionnelle au pourcentage |
| **Vitesse 0-100**, **Vitesse 0-255** | Idem, 100 % étant le plus rapide |
| **Effet** | Numéro, de 0 à 255 |
| **Compteur** | Augmente de 1 à chaque envoi, revient à 0 après 255 |
| **Checksum** | Calculé sur les blocs qui le précèdent |

- Un nouveau bloc se place **après** celui qui est choisi, ou à la fin.
- Un curseur grisé n'a pas de bloc dans la trame.
- **Envoyer en direct** n'envoie que lorsque vous bougez un curseur. Modifier les blocs n'envoie rien.
- **Bibliothèque** : trames épinglées, saisie hexadécimale, et formules déjà présentes dans vos pilotes.

> [!TIP]
> **Reprendre une formule d'un pilote** ouvre une trame existante. C'est le moyen le plus rapide d'en créer une variante.

<br clear="right">

## Fuzzer

<img src="https://raw.githubusercontent.com/h4469426pk-cpu/ledcore/main/docs/screenshot/fuzzer.png" width="220" align="right" alt="Étape Fuzzer">

| Réglage | Rôle |
|---|---|
| **Trame d'initialisation** | Envoyée une fois avant les essais. Une trame par ligne. |
| **Trame de base** | Point de départ, renvoyé après chaque octet essayé et à la fin |
| **Combiner 2 octets** | Essaie toutes les paires, 20 000 au plus |
| **Checksum** | Recalculé pour chaque essai |
| **Plages** | Valeurs et intervalles : `00 10-1f a0-af` |
| **Balayage** | Toutes les valeurs entre deux bornes |
| **Bit à bit** | Inverse chacun des 8 bits, un par un |
| **Délai** | De 20 à 3000 ms entre deux trames |

Par défaut, le checksum est **ajouté** à la fin de la trame. Si votre trame de base en contient déjà un, activez **Remplacer un octet existant**.

Pendant les essais :

- **Marquer une réaction !** met en pause et garde les 8 dernières trames ;
- **Arrêt d'urgence** stoppe, puis renvoie la trame de base ;
- quitter l'écran arrête aussi les essais ;
- l'écran de l'iPhone reste allumé.

Les réactions se classent en ON, OFF, Couleur, Luminosité, Effet ou Horloge. La session s'enregistre d'elle-même dès la première, et se retrouve sous **Sessions enregistrées**.

> [!NOTE]
> Classer une réaction **Effet** ou **Luminosité** transforme l'octet essayé en variable. Pour **Couleur**, il faut placer les blocs R, G et B vous-même : touchez **Compléter dans le constructeur** au moment d'exporter.

<br clear="right">

## Exporter

| Fonction | Blocs exigés |
|---|---|
| **setPower · ON**, **setPower · OFF** | Aucun |
| **setColor** | R, G et B |
| **setBrightness** | Un bloc Luminosité |
| **setEffect** | Le bloc Effet |

Il faut au minimum **setColor**, ou bien **ON et OFF**. Une seule trame par fonction : plusieurs effets partagent la même formule, seul leur numéro change.

Pour un nouveau pilote, LEDCore remplit la fiche avec ce que la LED a montré : canaux, services annoncés, et début du nom comme mot-clé.

## Banc d'essai

**Laboratoire > Exporter > Banc d'essai de l'appareil**, une fois une LED **appairée** choisie dans Explorer.

Il envoie chaque commande une par une, et vous cochez ce que fait vraiment la LED. Un **?** après le nom signale une commande que l'auteur du pilote n'a pas encore confirmée. **Exporter le rapport** produit un fichier utile pour demander de l'aide.

## Console de débogage

**Réglages > Console de débogage** montre le journal de tous les appareils.

| Ligne | Sens |
|---|---|
| **TX** | Trame envoyée |
| **RX** | Trame reçue |
| **ERR** | Erreur de liaison ou de pilote |
| **INFO** | Connexion, message de `host.log` |

**Santé Bluetooth** donne pour chaque LED le signal, la latence, les erreurs et les coupures. Le journal se filtre, se met en pause et s'exporte. Il garde environ les 2 000 dernières lignes.
