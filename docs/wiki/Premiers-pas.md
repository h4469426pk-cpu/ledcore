# Premiers pas

## Connecter une LED

1. **Fermez complètement l'app d'origine** de la LED, sur tous vos téléphones et tablettes.
2. Branchez la LED et restez à moins de deux mètres.
3. Dans LEDCore, ouvrez l'onglet **Appareils**. La mesure des signaux prend environ deux secondes.
4. Touchez votre LED sous **Nouveaux appareils détectés**.
5. L'écran **Choisir le protocole** s'ouvre. Gardez le pilote marqué **Recommandé**.
6. Touchez **Appairer et faire clignoter**. La LED doit clignoter deux fois.
7. Donnez-lui un nom et une icône, puis touchez **Terminer**.

Votre LED est maintenant dans l'onglet **Pilotage**.

> [!IMPORTANT]
> Beaucoup de LED n'acceptent **qu'une connexion à la fois**. Tant que l'app d'origine est connectée, LEDCore ne voit pas la LED. C'est la cause de panne la plus fréquente.

> [!TIP]
> Le clignotement sert de preuve : il confirme que vous avez choisi la bonne LED **et** le bon protocole. Plusieurs LED identiques ? Appairez-les une par une, en les nommant tout de suite.

## Que veut dire le badge du protocole ?

| Badge | Signification |
|---|---|
| **Recommandé** | Le nom Bluetooth correspond à un mot-clé du pilote, ou le pilote a reconnu l'annonce. |
| **Possible** | Seul un service Bluetooth ou la marque correspond. Beaucoup d'appareils sans rapport partagent les mêmes services : à vérifier par le clignotement. |
| Aucun | Rien ne relie ce pilote à l'appareil. Vous pouvez quand même l'essayer. |

## Ma LED n'apparaît pas ou n'est pas reconnue

**Elle n'apparaît pas du tout :**

1. Activez **Afficher les appareils non reconnus**, en bas de la liste.
2. Touchez **Actualiser** : l'ordre de la liste ne change jamais tout seul.
3. Débranchez la LED dix secondes, rebranchez-la, puis actualisez.
4. Rapprochez l'iPhone : le signal le plus fort est en haut. Plus la valeur est proche de 0, plus l'appareil est près (−45 dBm est plus proche que −80 dBm).

**Elle apparaît comme « Non reconnu » :**

1. Touchez-la quand même.
2. Sous **Tous les protocoles**, choisissez un pilote, puis **Appairer et faire clignoter**.
3. Si rien ne clignote, touchez **Essayer un autre protocole** et recommencez avec le suivant.
4. Si aucun ne marche, créez le vôtre : [Tutoriel : pilote sans code](Tutoriel-pilote-sans-code).

Plusieurs pilotes proposés, ou une lampe Hue ? Voir [Appareils compatibles](Appareils-compatibles).

> [!WARNING]
> Choisissez bien **votre** appareil. La liste complète peut montrer les écouteurs, la montre ou la télévision d'un voisin. Vérifiez le nom et le signal avant d'essayer un protocole au hasard.

> [!TIP]
> Pour trouver une LED sans nom, notez la liste, débranchez la LED, puis actualisez : celle qui a disparu est la vôtre.

Ensuite : [Piloter ses LED](Piloter-ses-LED).
