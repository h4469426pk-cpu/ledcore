# Appareils compatibles

LEDCore contient 25 pilotes. **La liste des marques, des modèles et des noms Bluetooth est dans le [README](https://github.com/h4469426pk-cpu/ledcore#matériel-pris-en-charge).** Cette page aide à choisir le bon pilote et dit ce qui ne marchera pas.

## Testé, ou à tester ?

| Pilotes | État |
|---|---|
| Magic Light, Zengge / LEDnetWF | Mis au point sur de vrais appareils |
| Tous les autres (marqués * dans le README) | Écrits d'après des projets publics, **pas encore essayés** avec LEDCore |

> [!IMPORTANT]
> Un pilote « à tester » peut marcher du premier coup, se tromper de couleur ou ne rien faire. Dites ce qu'il en est dans une [issue](https://github.com/h4469426pk-cpu/ledcore/issues), avec le modèle exact et le nom Bluetooth : c'est ainsi qu'il passera en « testé ».

## Plusieurs pilotes sont proposés

Certains noms Bluetooth servent à des protocoles différents. Essayez les pilotes dans cet ordre, et gardez celui qui fait clignoter la LED.

| Nom Bluetooth | Essayez d'abord | Puis |
|---|---|---|
| `ELK-BLE…`, `ELK-BTC…` | ELK-BLEDOM | Magic Light |
| `ELK-BULB…`, `ELK-LAMPL…` | ELK-BULB | Magic Light |
| `LEDBLE…` | LED LAMP | Magic Blue |
| `Govee_H…`, `ihoment_H…` ou `Minger_H…`, modèle absent de la liste | Govee H6001 | Govee Ampoules et lampes, Govee RGBIC |

> [!TIP]
> Vous utilisiez déjà une LED `ELK-BLEDOM` avec le pilote Magic Light ? Rien ne change pour elle. Si ses effets ne correspondent pas à leur nom, appairez-la de nouveau avec le pilote ELK-BLEDOM.

## Cas particuliers

### Philips Hue

Seules les lampes Hue **Bluetooth** sont concernées, sans pont.

1. Mettez la lampe en mode association : lampe neuve ou réinitialisée, ou réglage pour assistant vocal dans l'app Hue.
2. Dans LEDCore, appairez-la avec le pilote **Philips Hue (Bluetooth)**.
3. Acceptez la demande de jumelage d'iOS.

Certaines lampes anciennes n'ont pas le canal utilisé par ce pilote : LEDCore indique alors que le pilote ne correspond pas.

### Govee RGBIC et rubans adressables

Toute la lampe prend la même couleur : LEDCore ne commande pas les segments un par un.

### SP110E

Réglez d'abord le type de puce et le nombre de LED dans l'app d'origine. LEDCore n'y touche jamais.

### JACKYLED

Les sources ne sont pas d'accord sur l'ordre des couleurs. Si le vert et le bleu sont inversés, suivez la recette [Ordre des couleurs différent](Recettes-de-pilotes#ordre-des-couleurs-différent), et signalez-le.

### MiPow Playbulb et L7161

Couleur, blancs et luminosité seulement : les effets de ces appareils ne sont pas repris.

## Ce qui n'est pas pris en charge

| Appareil | Raison |
|---|---|
| Govee récents, comme H600B, H61F6, H6870 ou H6871 | Échanges chiffrés |
| Neewer « Infinity », comme RGB1, RGB1200, SL90 ou CB60 | Chaque trame doit contenir l'adresse MAC, qu'iOS ne donne pas |
| iDeal LED (`ISP-…`, `IDL-…`) | Échanges chiffrés |
| LED Wi-Fi, Zigbee ou Matter sans Bluetooth | LEDCore ne parle que Bluetooth Low Energy |
| Périphériques RGB de PC : claviers, souris, cartes mères | Commandés par USB ou par la carte mère |

Votre LED n'est dans aucun tableau ? Suivez [Ma LED n'apparaît pas ou n'est pas reconnue](Premiers-pas#ma-led-napparaît-pas-ou-nest-pas-reconnue), puis le [tutoriel sans code](Tutoriel-pilote-sans-code).
