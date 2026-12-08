# Modifier un pilote

Tous les pilotes se modifient sur l'iPhone, y compris les pilotes intégrés.

## Avant de commencer

> [!CAUTION]
> **Faites une copie avant chaque modification.** Pour un pilote personnel, il n'y a **pas de bouton « Annuler »** une fois l'enregistrement fait. LEDCore garde la version précédente, mais ne l'utilise que si la nouvelle tombe en panne.

1. Ouvrez **Réglages > Gérer les pilotes**.
2. Appui long sur le pilote, puis **Exporter en JSON** et **Enregistrer dans Fichiers**.

Ensuite, choisissez votre méthode :

| | Modifier sur place | Travailler sur un double |
|---|---|---|
| Vos LED utilisent la nouvelle version | Tout de suite | Après un nouvel appairage |
| Risque | Une erreur touche vos LED actuelles | Aucun |
| Mises à jour d'un pilote intégré | **Arrêtées** | Continuent |
| Conseillé pour | Une petite retouche | Un gros changement |

> [!IMPORTANT]
> Un pilote intégré que vous modifiez porte le badge **Intégré, modifié** et **ne suit plus les mises à jour de l'app**. Pour en profiter de nouveau, touchez **Rétablir la version d'origine** dans sa fiche.

### Faire un double

1. Appui long sur le pilote, puis **Copier le JSON**.
2. Sur le même écran, à **Depuis le presse-papiers**, touchez **Coller**.
3. LEDCore signale que le pilote est déjà dans la base : choisissez **Garder les deux**.
4. Le double s'ouvre avec « (copie) » à la fin de son nom. Changez le nom si besoin, puis **Enregistrer**.

Le double a les mêmes mots-clés que l'original : à l'appairage, vérifiez lequel est coché.

### Faire utiliser un autre pilote à une LED

Une LED garde le pilote choisi à l'appairage. Pour en changer :

1. onglet **Appareils**, votre LED, **Dissocier l'appareil** ;
2. appairez-la de nouveau et cochez le nouveau pilote.

> [!WARNING]
> Dissocier une LED la retire de ses groupes. Ses widgets, scènes et raccourcis peuvent aussi être à revoir. Pour une LED déjà bien installée, modifiez plutôt le pilote sur place.

## Modifier, pas à pas

<p align="center"><img src="https://raw.githubusercontent.com/h4469426pk-cpu/ledcore/main/docs/screenshot/pilotes.png" width="240" alt="Liste des pilotes"></p>

1. Dans **Gérer les pilotes**, touchez le pilote.
2. Changez **une seule chose à la fois**.
3. Touchez **Tester sans enregistrer** et dépliez le résultat pour relire les trames.
4. Augmentez la **Version** (de `1.0` à `1.1`) : vous saurez laquelle est installée.
5. Touchez **Enregistrer**. Les LED concernées utilisent aussitôt la nouvelle version.
6. Vérifiez sur la LED, de préférence avec le [banc d'essai](Laboratoire#banc-dessai).

Si l'app affiche **Pilote refusé**, rien n'a été enregistré. Lisez le message, corrigez, recommencez.

## Exemple 1 : reconnaître un nouveau modèle

Votre barre s'appelle `XLIGHT-22` et fonctionne avec le pilote Magic Light, mais elle n'est pas reconnue.

1. Ouvrez le pilote Magic Light.
2. Sous **Mots-clés de détection**, tapez `XLIGHT`, puis **+**.
3. **Enregistrer**.

> [!TIP]
> Pour une seule LED, inutile de modifier le pilote. Activez **Afficher les appareils non reconnus**, touchez la LED et choisissez le pilote à la main : le choix est mémorisé.

## Exemple 2 : corriger la teinte du blanc

Le blanc froid de votre barre Magic Light paraît trop bleu, ou trop jaune.

1. Ouvrez le pilote Magic Light, puis **Code JavaScript**.
2. Cherchez cette ligne :

   ```js
   const COLD_TARGET = { r: 195, g: 225, b: 255 };
   ```

3. Ajustez par petits pas de 10 :

   | Le blanc froid est… | Changez |
   |---|---|
   | Trop bleu | Augmentez `r` et `g` |
   | Trop jaune | Baissez `r`, et un peu `g` |
   | Trop vert | Baissez `g` |
   | Trop rose | Augmentez `g` |

4. **Enregistrer**, puis essayez le blanc à 7000 K, à 4500 K et à 2000 K.

> [!TIP]
> Jugez les blancs le soir, contre un mur blanc, après une minute d'adaptation. Comparez avec une lampe dont la température est écrite sur l'emballage.

## Exemple 3 : nommer les effets

Dans **Effets**, le compteur **Effet n° …** permet de parcourir les effets de la barre.

1. Faites défiler les numéros et notez ceux qui vous plaisent.
2. Dans le code, cherchez `effects` :

   ```js
     effects: [{ id: 1, name: 'Effet 1' }],
   ```

3. Complétez la liste avec **vos** observations :

   ```js
     effects: [
       { id: 1, name: 'Arc-en-ciel' },
       { id: 5, name: 'Respiration rouge' },
       { id: 12, name: 'Poursuite bleue' },
     ],
   ```

> [!WARNING]
> Attention aux virgules entre les lignes, et aux apostrophes dans les noms : `'Feu d'artifice'` casse le code. Écrivez `"Feu d'artifice"` avec des guillemets droits.

**Sans code :** au Laboratoire, ajoutez la trame d'effet dans **Exporter** avec la fonction **setEffect**, donnez un numéro et un nom, puis choisissez le pilote dans **Destination**.

## Exemple 4 : une LED qui saute des ordres

Les couleurs s'arrêtent en route, ou la LED se déconnecte quand vous bougez un curseur.

1. Dans la fiche, montez **Intervalle (ms)** de 40 à 80, puis 120 si besoin.
2. Si rien ne change, passez **Mode d'écriture** sur **Avec réponse** : chaque trame attend la confirmation de la précédente.

| Intervalle | Trames par seconde, au plus | Pour |
|---:|---:|---|
| 20 ms | 50 | LED rapides seulement |
| 40 ms | 25 | Réglage de départ |
| 100 ms | 10 | LED lentes |

> [!NOTE]
> Si la LED ne permet pas le mode demandé, LEDCore prend automatiquement l'autre. La Console indique le mode réellement utilisé : « Prêt, écriture avec réponse » ou « sans réponse ».

## Exemple 5 : remplacer une seule fonction

La couleur marche, mais pas la luminosité, et vous avez trouvé la bonne trame.

1. Composez-la dans **Laboratoire > Construire**, avec un bloc **Lum**.
2. Touchez **Enregistrer dans un pilote**.
3. Vérifiez que la fonction est **setBrightness**.
4. Dans **Destination**, choisissez le pilote à corriger.
5. Contrôlez la ligne **Remplacé** : elle doit indiquer **setBrightness** seulement.
6. **Enregistrer le pilote**.

Le code du pilote n'est pas touché : la trame du Laboratoire passe simplement **avant** lui. Pour revenir en arrière, ouvrez la fiche du pilote et balayez la ligne sous **Trames du Laboratoire**.

> [!WARNING]
> Vous modifiez le code et rien ne change ? Regardez s'il y a des **Trames du Laboratoire** dans la fiche. Elles ont priorité sur les fonctions du code.

## Revenir en arrière

| Situation | Solution |
|---|---|
| Pilote intégré modifié | Sa fiche, puis **Rétablir la version d'origine** |
| Tous les pilotes intégrés | **Réinitialiser les pilotes par défaut**, en bas de la liste. Vos pilotes personnels ne changent pas. |
| Pilote personnel | **Importer un pilote (JSON)**, choisissez votre copie, puis **Remplacer** |
| Une trame du Laboratoire | Balayez-la dans la fiche du pilote |
| Modification pas encore enregistrée | **Fermer**, puis **Abandonner** |

## Supprimer un pilote

Balayez un pilote personnel vers la gauche, puis **Supprimer**. Un pilote intégré ne se supprime pas.

> [!CAUTION]
> Les LED qui utilisent ce pilote ne pourront plus être commandées. LEDCore indique leur nombre avant de confirmer.
