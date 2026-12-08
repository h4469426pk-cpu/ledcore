# Partager un pilote

Un pilote est un petit fichier JSON. Il s'envoie par message, par AirDrop, sur GitHub ou sur un forum.

## Exporter

1. **Réglages > Gérer les pilotes**.
2. Appui long sur le pilote.
3. **Exporter en JSON** pour un fichier, ou **Copier le JSON** pour un texte à coller.

> [!TIP]
> Exportez vos pilotes personnels de temps en temps vers **Fichiers > iCloud Drive**. Si vous supprimez l'app ou changez d'iPhone sans sauvegarde, ce fichier est votre seule copie.

### Avant de publier

- [ ] Le pilote a été essayé sur une **vraie** LED, après un débranchement.
- [ ] Le **nom** contient la marque et le modèle.
- [ ] Les **mots-clés** ne contiennent pas le numéro propre à votre LED : `DEMOLED`, pas `DEMOLED-4F2A`.
- [ ] Le champ **Auteur** contient un pseudo, si vous ne voulez pas montrer votre nom.
- [ ] Le code ne contient plus de `host.log`, ni d'adresse Bluetooth, ni de note personnelle.
- [ ] Si vous avez repris le code de quelqu'un, sa licence le permet et il est cité.

> [!WARNING]
> Ne publiez pas sans les relire les **rapports** du fuzzer, du banc d'essai ou de la Console. Contrairement aux pilotes, ils contiennent les noms de vos appareils, leurs identifiants et parfois leur adresse Bluetooth.

## Importer

**Depuis un fichier :** **Gérer les pilotes > Importer un pilote (JSON)**.

**Depuis un texte :** copiez-le, puis touchez **Coller** à côté de **Depuis le presse-papiers**.

Le pilote s'ouvre dans l'éditeur. **Rien n'est installé** avant que vous touchiez **Enregistrer**.

Si le pilote est déjà dans votre base :

| Choix | Effet |
|---|---|
| **Remplacer** | Prend la place de l'ancien, et vos LED l'utilisent dès l'enregistrement |
| **Garder les deux** | Crée un double avec un nouvel identifiant. Vos LED gardent l'ancien. |

### Vérifier un pilote reçu

Un pilote ne peut ni lire vos données, ni aller sur Internet. Mais il décide de ce qui est envoyé à votre LED. Avant d'enregistrer :

1. Lisez le nom, l'auteur et les **mots-clés** : correspondent-ils à votre LED ?
2. Vérifiez le canal d'**écriture** dans **Laboratoire > Explorer**.
3. Touchez **Tester sans enregistrer** et parcourez les trames. Elles doivent se ressembler.
4. Regardez ce que fait `connect` : c'est envoyé tout seul, à chaque connexion.

> [!CAUTION]
> Méfiez-vous d'un pilote qui porte le nom d'un pilote intégré et vous propose **Remplacer**. Il prendrait la place du vôtre pour toutes vos LED de ce type. Choisissez **Garder les deux** pour l'essayer sans risque.

## Publier pour les autres

Ouvrez une [issue](https://github.com/h4469426pk-cpu/ledcore/issues) avec ce modèle :

````markdown
**LED :** marque, modèle, référence ou lien
**App d'origine :**
**Nom Bluetooth :** sans le numéro propre à votre appareil
**Ce qui marche :** marche, couleur, luminosité, blancs, effets…
**Ce qui ne marche pas :**
**Version de LEDCore et d'iOS :**

```json
(collez le pilote ici)
```
````

Pour proposer un pilote **intégré** à l'app, voir [Contribuer](Contribuer).
