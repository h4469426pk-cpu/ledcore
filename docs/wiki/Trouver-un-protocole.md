# Trouver un protocole

Votre LED n'est reconnue par aucun pilote et vous ne connaissez pas ses trames. Cette page donne les méthodes, **de la plus simple à la plus longue**.

## Règles de sécurité

> [!CAUTION]
> **Effets stroboscopiques.** Essayer des trames au hasard peut déclencher des clignotements rapides. N'utilisez pas le fuzzer en présence d'une personne photosensible ou épileptique, et ne fixez pas la LED.

> [!CAUTION]
> **Risque pour l'appareil.** Une trame inconnue peut changer durablement un réglage (nombre de LED, ordre des couleurs, nom, mot de passe), voire rendre l'appareil inutilisable. N'essayez que sur une LED que vous acceptez de perdre.

- Travaillez uniquement sur **vos** appareils.
- N'écrivez jamais dans un canal de **mise à jour du micrologiciel** ([lesquels ?](Tutoriel-pilote-sans-code#étape-2--choisir-le-canal-décriture)).
- Restez à côté de la LED pendant les essais. Arrêtez et débranchez si elle chauffe ou se comporte étrangement.
- Notez l'état de départ : couleur, effet, réglages de l'app d'origine.
- Cherchez d'abord comment réinitialiser la LED : télécommande, bouton, ou plusieurs coupures de courant.

## Méthode 1 : chercher qui l'a déjà fait

Cinq minutes de recherche évitent souvent des heures d'essais.

1. Relevez le **nom Bluetooth** et les **UUID** dans **Laboratoire > Explorer**.
2. Cherchez sur le web et sur GitHub : `"nom bluetooth" ble protocol`, `"app d'origine" bluetooth led`, ou les UUID avec `led`.
3. Comparez avec les familles ci-dessous.

| Famille | Écriture | Allumer | Couleur | État dans LEDCore |
|---|:-:|---|---|---|
| ELK, MELK | `FFF3` | `7e 04 04 f0 00 01 ff 00 ef` | `7e 00 05 03 R G B 00 ef` | Pilotes intégrés |
| LEDnetWF (ZENGGE) | `FF01` | Trame avec compteur et checksum | idem | Pilote intégré |
| Triones, HappyLighting | `FFD9` | `cc 23 33` | `56 R G B 00 f0 aa` | Pilote intégré, à tester |
| Magic Blue, LEDBlue | `FFE9` | `cc 23 33` | `56 R G B 00 f0 aa` | Pilote intégré, à tester |
| LED LAMP | `FFE1` | `7e ff 04 01 ff ff ff ff ef` | `7e ff 05 03 R G B ff ef` | Pilote intégré, à tester |
| BJ_LED (MohuanLED) | `EE01` | `69 96 02 01 01` | `69 96 05 02 R G B` | Pilote intégré, à tester |
| SP110E | `FFE1` | `00 00 00 aa` | `R G B 1e` | Pilote intégré, à tester |
| L7161 (Hi Lighting) | `6E400002-…` | `55 01 02 01` | `55 07 01 R G B` | Pilote intégré, à tester |
| Govee | `…0D2B11` | `33 01 01`, zéros, XOR | `33 05` + `02`, `0d` ou `15 01` selon le modèle | Pilotes intégrés, à tester |

La liste complète est dans [Appareils compatibles](Appareils-compatibles).

> [!WARNING]
> Une trame trouvée sur Internet peut viser un autre modèle. Commencez toujours par **la couleur** : c'est la moins risquée, et son effet se voit tout de suite.

> [!NOTE]
> Comprendre un format de trame et copier du code sont deux choses différentes. Si vous reprenez du code, respectez sa licence et citez l'auteur.

## Méthode 2 : regarder ce qu'envoie l'app d'origine

> [!IMPORTANT]
> LEDCore **ne peut pas** voir les trames envoyées par une autre app : iOS l'interdit. La capture d'Explorer montre seulement les échanges entre LEDCore et la LED. Pour espionner l'app d'origine, il faut un téléphone Android ou les outils d'Apple pour développeurs.

### Avec un téléphone Android

1. Installez l'app d'origine de la LED.
2. Activez les **options pour les développeurs**, puis **Journal de surveillance HCI Bluetooth** (le nom varie selon la marque).
3. Désactivez puis réactivez le Bluetooth.
4. Dans l'app d'origine, faites **une action à la fois**, en notant l'heure :
   1. allumer, attendre 5 secondes ;
   2. éteindre, attendre 5 secondes ;
   3. rouge pur, puis vert pur, puis bleu pur ;
   4. luminosité au minimum, puis au maximum ;
   5. effet 1, puis effet 2 ; vitesse minimale, puis maximale.
5. Créez un **rapport de bug** depuis les options pour les développeurs. Le journal, souvent nommé `btsnoop_hci.log`, se trouve dedans.
6. Ouvrez-le avec [Wireshark](https://www.wireshark.org) et filtrez les écritures :

   ```
   btatt.opcode == 0x12 || btatt.opcode == 0x52
   ```

7. Pour chaque ligne, notez le champ **Value** : c'est la trame.

> [!TIP]
> Utilisez des couleurs **pures**. Le rouge pur donne `ff 00 00`, très facile à repérer. Un orange donnerait trois octets quelconques.

> [!WARNING]
> Ce journal contient **tout** le trafic Bluetooth du téléphone : montre, écouteurs, clavier. Désactivez-le ensuite, et ne publiez jamais le fichier entier.

### Comparer les trames

Mettez-les l'une sous l'autre et repérez les colonnes qui changent :

```
position  0  1  2  3  4  5  6
rouge     a5 02 03 ff 00 00 a9
vert      a5 02 03 00 ff 00 a9
bleu      a5 02 03 00 00 ff a9
orange    a5 02 03 ff 80 00 29
                   └──┴──┘  └─ change avec le total : checksum
                   R  V  B
```

Rouge, vert et bleu purs ont ici le **même** checksum, car leur somme est la même. C'est le signe d'une addition ou d'un XOR ; l'orange aide à trancher.

## Méthode 3 : écouter ce que dit la LED

Certaines LED annoncent chaque changement, même fait à la **télécommande**.

1. Dans **Explorer**, connectez la LED, puis touchez **Tout écouter**.
2. Choisissez le filtre **RX reçues**.
3. Appuyez sur un bouton de la télécommande : une trame apparaît peut-être.
4. Touchez 2 ou 3 trames : les octets différents sont surlignés.
5. **Comparer** les aligne, et **Ouvrir dans le constructeur** en reprend une.

> [!NOTE]
> Une trame **reçue** n'a pas toujours la même forme qu'une trame à **envoyer**. Elle renseigne surtout sur l'ordre des couleurs et le type de checksum.

## Méthode 4 : le fuzzer

Le **fuzzer** envoie de nombreuses variantes d'une trame. Vous regardez la LED et vous marquez ce qui se passe.

> [!IMPORTANT]
> Il faut partir d'une trame **qui marche déjà**, ou d'une famille très proche. Sans aucune trame connue, il y a trop de possibilités : une trame de 9 octets en compte plus de mille milliards de milliards.

<p align="center"><img src="https://raw.githubusercontent.com/h4469426pk-cpu/ledcore/main/docs/screenshot/fuzzer.png" width="240" alt="Étape Fuzzer"></p>

### Exemple : trouver les effets

Vous savez que `7e 05 03 01 06 ff ff 00 ef` lance un effet. Vous cherchez les autres.

1. Dans **Construire**, ouvrez cette trame, puis touchez **Chercher d'autres valeurs au fuzzer**.
2. Touchez l'octet **3** (valeur `01`).
3. Sous **Valeurs**, choisissez **Plages** et tapez `00-20`.
4. Réglez le **délai** sur 1500 ms, pour avoir le temps de voir l'animation.
5. Touchez **Lancer**.
6. À chaque nouvel effet, touchez **Marquer une réaction !** Le fuzzer se met en pause.
7. Choisissez **Effet**, notez ce que vous voyez, cochez la trame responsable, puis **Continuer**.

> [!TIP]
> On réagit toujours avec un peu de retard. La fiche de réaction garde les **8 dernières trames** : touchez l'avion en papier à côté de chacune pour la renvoyer et trouver la vraie responsable.

### Choisir les valeurs

| Mode | Essais par octet | Quand l'utiliser |
|---|---:|---|
| **Plages** | À vous de voir | Vous avez une idée : `00-0f 7f 80 f0-ff` |
| **Balayage** | 256 au plus | Vous voulez tout voir |
| **Bit à bit** | 8 | Premier tour rapide, ou octet d'options |

**Combiner 2 octets** essaie toutes les paires, par exemple commande et sous-commande. La limite est de 20 000 combinaisons.

| Essais | À 400 ms | À 1500 ms |
|---:|---:|---:|
| 32 | 13 s | 48 s |
| 256 | 1 min 42 s | 6 min 24 s |
| 4 096 (16 × 256) | 27 min | 1 h 42 min |

### Stratégie conseillée

1. **Les octets de données d'abord** (couleur, luminosité, vitesse) : peu risqués, très visibles.
2. **Puis le numéro d'effet.**
3. **L'octet de commande en dernier**, et par petites plages : c'est lui qui peut toucher aux réglages.
4. Ne faites pas varier les octets de début et de fin : la LED ignorerait tout.

> [!WARNING]
> Si la trame a un checksum, réglez-le **avant** de lancer. Sinon, la LED rejettera toutes les variantes et vous croirez à tort qu'aucune ne marche.

> [!TIP]
> L'**Arrêt d'urgence** stoppe tout, puis renvoie la trame de base. Quitter l'écran fait la même chose. Choisissez donc une trame de base sans danger, comme une couleur fixe.

Si la LED se déconnecte, le fuzzer s'arrête et note la dernière trame. C'est une information : évitez cette valeur.

## Reconnaître le checksum

Prenez une trame connue et testez dans cet ordre, dans le constructeur :

1. **Le dernier octet ne change jamais** (`ef`, `aa`, `33`…) : ce n'est pas un checksum, mais une marque de fin. L'avant-dernier en est peut-être un.
2. **Somme 8 bits à partir de l'octet 0.**
3. **Somme 8 bits à partir du premier octet de données**, ou de l'octet 1 : beaucoup de LED ne comptent pas l'en-tête.
4. **XOR**, avec les mêmes départs.
5. **CRC-8**, polynôme `07`, puis `31` avec et sans **Bits inversés**.
6. **JS personnalisé** pour une variante, par exemple une somme à laquelle on ajoute une constante :

   ```
   return bytes.reduce((a, b) => a + b, 0) + 0x55
   ```

> [!IMPORTANT]
> Vérifiez sur **au moins trois trames différentes**. Un mauvais calcul peut tomber juste une fois par hasard.

## Reconnaître les autres octets

| Comportement | C'est sans doute… |
|---|---|
| Augmente de 1 à chaque envoi | Un compteur : bloc **Compteur** |
| Égal au nombre d'octets qui suivent | Une longueur : laissez-la fixe si la trame garde la même taille |
| Va de `00` à `64` | Un pourcentage |
| Change entre deux jours ou deux minutes | L'heure : il faut du [JavaScript](Recettes-de-pilotes#mise-à-lheure-à-la-connexion) |
| Plus la valeur monte, plus l'effet ralentit | Une vitesse inversée : il faut du [JavaScript](Recettes-de-pilotes#vitesse-inversée) |

## Quand s'arrêter

Certaines LED chiffrent leurs échanges ou exigent une clé. Signes typiques : la même action donne à chaque fois des octets totalement différents, ou toutes les trames ont 16 octets d'apparence aléatoire. Les blocs ne suffiront pas, et l'effort dépasse souvent le prix d'une autre LED.

Ensuite : [Tutoriel : pilote sans code](Tutoriel-pilote-sans-code) avec les trames trouvées.
