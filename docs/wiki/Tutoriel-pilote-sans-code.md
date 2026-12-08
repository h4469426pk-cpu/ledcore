# Tutoriel : pilote sans code

Vous allez créer un pilote complet depuis l'iPhone, sans écrire une ligne de code.

**Durée :** 20 à 40 minutes. **Il vous faut :** votre LED branchée, son app d'origine fermée, et si possible une trame de couleur connue.

> [!NOTE]
> L'exemple utilise la trame des LED de type ELK, `7e 00 05 03 R G B 00 ef`, déjà présente dans le constructeur à l'ouverture. Remplacez-la par celle de **votre** LED. Vous n'en avez pas ? Commencez par [Trouver un protocole](Trouver-un-protocole), puis revenez ici.

## Vue d'ensemble

```mermaid
flowchart LR
    A["1. Explorer<br>choisir la LED<br>et le canal"] --> B["2. Construire<br>la trame de couleur"]
    B --> C["3. Essayer<br>avec les curseurs"]
    C --> D["4. Ajouter<br>ON, OFF, luminosité, effets"]
    D --> E["5. Exporter<br>vers un pilote"]
    E --> F["6. Vérifier<br>au banc d'essai"]
```

## Étape 1 : choisir la LED

1. Ouvrez **Réglages > Laboratoire**. Vous êtes sur **Explorer**.
2. Touchez **Rechercher un autre appareil**, puis votre LED.
3. Attendez que l'état passe à connecté, sous le titre « Laboratoire ».

<p align="center"><img src="https://raw.githubusercontent.com/h4469426pk-cpu/ledcore/main/docs/screenshot/explorer.png" width="240" alt="Étape Explorer"></p>

La section **Identité** montre le nom Bluetooth. Notez-le : il servira à reconnaître la LED.

> [!TIP]
> Si la LED est déjà appairée avec un pilote qui ne marche pas, **dissociez-la d'abord** (onglet Appareils, votre LED, **Dissocier l'appareil**). L'export pourra ainsi l'ajouter à Pilotage avec le nouveau pilote.

## Étape 2 : choisir le canal d'écriture

1. Descendez à **Services et caractéristiques**.
2. Dépliez les services et cherchez une caractéristique marquée **écriture** ou **écriture sans réponse**.
3. Touchez **Écrire ici**. Le bouton devient **Canal choisi**.
4. Si une caractéristique du même service est marquée **notification**, touchez **Écouter**.

| Indice | Sans doute… |
|---|---|
| Une caractéristique d'écriture et une de notification dans le même service | Le bon service |
| UUID courts `FFF3`, `FFD9`, `FF01`, `FFE1` | Le bon canal : ils sont très courants sur les LED |
| Services `1800`, `1801`, `180A`, `180F` | Services standard (identité, batterie) : pas pour la couleur |

> [!CAUTION]
> N'écrivez **jamais** dans un canal de mise à jour du micrologiciel. Une seule mauvaise écriture peut rendre la LED inutilisable. Évitez en particulier le service `FE59` et les UUID qui commencent par `00001530-1212-EFDE`, `F000FFC0` ou `00010203-0405-0607-0809-0A0B0C0D1912`. Dans le doute, n'y touchez pas.

## Étape 3 : composer la trame de couleur

Ouvrez **Construire**. Chaque bloc coloré est un octet.

<p align="center"><img src="https://raw.githubusercontent.com/h4469426pk-cpu/ledcore/main/docs/screenshot/construct.png" width="240" alt="Étape Construire"></p>

**Vous partez d'une trame connue** (par exemple `7e 00 05 03 ff 00 00 00 ef`, du rouge) :

1. Sous **Bibliothèque**, touchez **Partir d'une trame hexadécimale**, collez-la, puis **Remplacer**.
2. Touchez le bloc du **rouge** (position 4 ici, valeur `FF`) et supprimez-le avec la corbeille.
3. Touchez le bloc **juste avant** (position 3), puis **+ R** : le nouveau bloc se place après celui qui est choisi.
4. Faites de même pour **G** et **B**.

Résultat attendu :

| 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 |
|:-:|:-:|:-:|:-:|:-:|:-:|:-:|:-:|:-:|
| `7E` | `00` | `05` | `03` | **R** | **G** | **B** | `00` | `EF` |

**La trame a un checksum ?** Remplacez son octet par le bloc **Checksum**, choisissez le type, puis réglez **À partir de l'octet** sur le premier octet compté.

> [!WARNING]
> Un bloc **Checksum** ne couvre que les blocs placés **avant lui**. Si un octet de fin suit le checksum (comme `EF`), laissez-le après : il ne sera pas compté.

> [!TIP]
> Vérifiez le checksum avant d'envoyer quoi que ce soit : réglez les curseurs sur la couleur de la trame connue. Les octets affichés doivent être **exactement** ceux de la trame d'origine. Sinon, le type de checksum ou son départ est faux.

## Étape 4 : essayer

1. Dans **Essai sur la LED**, mettez Rouge à 255, Vert et Bleu à 0.
2. Touchez **Envoyer une fois**. La LED doit devenir rouge.
3. Essayez le vert seul, puis le bleu seul.
4. Activez **Envoyer en direct** et bougez les curseurs : la LED doit suivre.

| Ce que vous voyez | Cause probable | Solution |
|---|---|---|
| Rien du tout | LED éteinte, mauvais canal ou checksum faux | Allumez-la avec sa télécommande, puis revoyez l'étape 2 |
| Rouge et vert inversés | L'ordre des couleurs est différent | Échangez les blocs avec les flèches |
| Bonne couleur, mais un éclat blanc en plus | Un octet commande une diode blanche | Essayez `00` dans les octets voisins |
| Marche une fois, puis plus rien | La LED attend un numéro qui change | Remplacez l'octet qui augmente par le bloc **Compteur** |
| Marche seulement après l'app d'origine | Une trame d'initialisation manque | Voir [cette recette](Recettes-de-pilotes#trames-du-laboratoire-et-initialisation) |

Quand la couleur marche, touchez **Épingler cette trame** et nommez-la « Couleur ».

> [!TIP]
> **Épinglez chaque trame qui marche, tout de suite.** Le constructeur ne garde qu'une trame à la fois, mais la bibliothèque reste enregistrée.

## Étape 5 : ajouter les autres fonctions

**La couleur suffit** pour un pilote complet. LEDCore en déduit le reste :

| Fonction | Sans trame dédiée | Avec sa trame |
|---|---|---|
| Éteindre | Envoie du noir | La LED s'éteint vraiment |
| Allumer | Renvoie la dernière couleur | La LED reprend son propre état |
| Luminosité | Assombrit la couleur envoyée | Plus fine, agit aussi sur les effets |
| Blancs | Mélange rouge, vert et bleu | Pas de bloc : demande du JavaScript |
| Effets | Aucun effet de l'appareil | Effets joués par la LED |

Pour chaque trame connue, recommencez l'étape 3, essayez, puis épinglez :

| Fonction | Blocs nécessaires | Exemple (LED de type ELK) |
|---|---|---|
| ON | Aucun bloc spécial | `7e 04 04 f0 00 01 ff 00 ef` |
| OFF | Aucun bloc spécial | `7e 04 04 00 00 00 ff 00 ef` |
| Luminosité | **Lum 0-100** ou **Lum 0-255** | `7e 04 01` **Lum 0-100** `01 ff ff 00 ef` |
| Effet | **Effet**, et **Vitesse** si la trame en a une | `7e 05 03` **Effet** `06 ff ff 00 ef` |

> [!IMPORTANT]
> **Lum 0-100 ou Lum 0-255 ?** Envoyez la valeur `64` (100), puis `ff` (255). Si la LED éclaire pareil, l'échelle s'arrête à 100. Si `64` est nettement plus sombre, elle va jusqu'à 255.

> [!WARNING]
> Donnez ON **et** OFF, ou aucun des deux. Avec OFF seul, la LED peut rester éteinte quand LEDCore lui renvoie une couleur pour la rallumer.

## Étape 6 : exporter

1. Ouvrez **Exporter**.
2. Touchez **Ajouter une trame**, puis choisissez chaque trame épinglée.
3. Vérifiez la **Fonction** de chacune. ON et OFF sont à choisir à la main : rien ne les distingue pour l'app.

   | Trame | Fonction |
   |---|---|
   | Allumer | **setPower · ON** |
   | Éteindre | **setPower · OFF** |
   | Couleur | **setColor** |
   | Luminosité | **setBrightness** |
   | Effet | **setEffect**, avec un numéro et un nom facultatif |

4. Sous **Destination**, gardez **Nouveau pilote** et donnez-lui un nom clair : marque, modèle, type.
5. Contrôlez **Service**, **Écriture**, **Notification** et **Reconnu par**.
6. Laissez **Ajouter l'appareil à Pilotage** activé, puis touchez **Enregistrer le pilote**.

LEDCore exécute toutes les commandes à part. En cas de refus, le message indique quoi corriger.

> [!CAUTION]
> Vérifiez la **destination** avant d'enregistrer. Si un pilote existant y est choisi, ses fonctions seront **remplacées** par vos trames. L'écran l'annonce sur la ligne **Remplacé**.

## Étape 7 : vérifier

1. Toujours dans **Exporter**, ouvrez **Banc d'essai de l'appareil**. Ce lien n'apparaît que si la LED étudiée est appairée.
2. Touchez chaque essai **dans l'ordre**, regardez la LED, puis cochez ✓ ou ✗.
3. Fermez l'app, débranchez la LED, rebranchez-la, rouvrez l'app : tout doit encore marcher.

> [!IMPORTANT]
> Ne sautez pas le test après **débranchement**. Une LED garde parfois une initialisation en mémoire jusqu'à la coupure du courant. Un pilote incomplet semble alors marcher, jusqu'au lendemain.

## Étape 8 : soigner la fiche

Touchez **Ouvrir la fiche du pilote** pour compléter :

- **Marque**, **Auteur** et **Icône** ;
- **Mots-clés** : gardez la partie du nom commune à tous les appareils du même modèle. Pour `DEMOLED-4F2A`, mettez `DEMOLED`, pas `DEMOLED-4F2A` ;
- **Services annoncés** : retirez `FFF0`, `FFE0` et les autres services très courants si des appareils sans rapport sont proposés.

> [!WARNING]
> Un mot-clé trop court, comme `LED`, reconnaîtra des dizaines d'appareils qui n'ont rien à voir.

## Et maintenant ?

- **Exportez le fichier** pour avoir une copie de secours : [Partager un pilote](Partager-un-pilote#exporter).
- Nommez les effets : [Modifier un pilote](Modifier-un-pilote#exemple-3--nommer-les-effets).
- Ajoutez une initialisation ou une horloge : [Recettes de pilotes](Recettes-de-pilotes).
