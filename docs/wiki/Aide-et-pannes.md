# Aide et pannes

## Les cinq réflexes

1. Fermez l'app d'origine de la LED, sur **tous** vos appareils.
2. Débranchez la LED dix secondes, puis rebranchez-la.
3. Désactivez puis réactivez le Bluetooth de l'iPhone.
4. Rapprochez-vous à moins de deux mètres.
5. Ouvrez **Réglages > Console de débogage** et lisez les lignes **ERR**.

## Connexion

| Problème ou message | Cause probable | Solution |
|---|---|---|
| La LED n'apparaît pas | Déjà connectée ailleurs | Réflexes 1 et 2, puis [cette liste](Premiers-pas#ma-led-napparaît-pas-ou-nest-pas-reconnue) |
| « Nouvel essai (…) » sans fin | LED trop loin, éteinte ou prise par une autre app | Réflexes 1, 2 et 4 |
| « Canal … introuvable : ce pilote ne correspond pas à l'appareil » | Mauvais pilote, ou mauvais UUID d'écriture | Essayez un autre pilote, ou relevez l'UUID dans **Explorer** |
| « Pas de réponse à l'abonnement …, on continue sans » | La LED n'accepte pas la notification | Sans gravité. Videz le champ **Notification** si elle ne sert pas. |
| « Aucune réponse » | La LED ne confirme pas les écritures | Passez **Mode d'écriture** sur **Sans réponse** |
| « Bluetooth non autorisé pour LEDCore » | Autorisation refusée | **Réglages iOS > Apps > LEDCore**, activez Bluetooth |

## La LED est connectée mais ne réagit pas

1. Dans la Console, une ligne **TX** apparaît-elle quand vous touchez un bouton ?
   - **Non :** la commande n'est pas dans `commands`, ou le pilote l'a refusée. Cherchez une ligne **ERR**.
   - **Oui :** la trame part. Continuez.
2. La trame est-elle **exactement** celle attendue ? Vérifiez l'ordre des octets et le checksum.
3. La LED marche-t-elle juste après l'app d'origine ? Il manque sans doute une [initialisation](Recettes-de-pilotes#trames-du-laboratoire-et-initialisation).
4. Le canal d'écriture est-il le bon ? Essayez-en un autre dans **Explorer**, hors canaux de mise à jour.

## Réactions étranges

| Symptôme | Solution |
|---|---|
| Couleurs inversées | [Ordre des couleurs différent](Recettes-de-pilotes#ordre-des-couleurs-différent) |
| La LED suit le curseur avec du retard | Ajoutez `coalesce`, voir [l'étape 3 du tutoriel](Tutoriel-pilote-en-JavaScript#étape-3--la-couleur) |
| Des ordres sont ignorés | [Augmentez l'intervalle](Modifier-un-pilote#exemple-4--une-led-qui-saute-des-ordres) |
| La couleur s'assombrit à chaque réglage | La couleur assombrie est gardée dans l'état : [recette](Recettes-de-pilotes#luminosité-sans-commande-dédiée) |
| La vitesse marche à l'envers | [Vitesse inversée](Recettes-de-pilotes#vitesse-inversée) |
| La luminosité n'agit plus au-dessus de 40 % | La LED attend 0 à 100 : prenez **Lum 0-100** |
| La luminosité reste faible à 100 % | La LED attend 0 à 255 : prenez **Lum 0-255** |
| L'affichage ne correspond pas à la LED | Elle a été changée par la télécommande, et le pilote ne lit pas son état |
| Un horaire se déclenche à la mauvaise heure | Fiche de l'appareil, **Synchroniser l'horloge maintenant** |

## Messages de l'éditeur de pilotes

| Message | Ce qu'il faut faire |
|---|---|
| « Donnez un nom au pilote. » | Remplissez **Nom** |
| « Indiquez la caractéristique d'écriture. » | Remplissez **Écriture** |
| « … n'est pas un UUID (FFF3, ou 36 caractères). » | Retirez `0x` et les espaces, vérifiez les tirets |
| « Le code doit définir « const driver = { commands, encode, … } » » | `driver` manque, ou son nom est différent |
| « « commands » doit être une liste contenant au moins « power » » | Ajoutez `'power'` |
| « Il manque les trames ON et OFF, ou une formule de couleur » | Ajoutez **setColor**, ou ON **et** OFF |
| « Commande inconnue dans « commands » : … » | Faute de frappe : comparez avec la [liste](API-JavaScript#commandes) |
| « Commande « … » non prise en charge » | Déclarée dans `commands`, mais absente du `switch` |
| « … : encode doit renvoyer { state, writes } » | Un `return` manque ou est incomplet |
| « … : une trame doit contenir des octets de 0 à 255 » | Nombre à virgule, trop grand ou absent : utilisez `kit.byte` |
| « Nombre attendu, reçu : undefined » | Un champ facultatif est absent : ajoutez `?? valeur` |
| « Trame hexadécimale invalide » | Il faut deux caractères par octet, de `0` à `f` |
| « Pilote inutilisable : le code ne répond pas » | Boucle sans fin. Corrigez, puis **fermez et rouvrez l'app**. |
| Erreur de syntaxe | Souvent une virgule, une accolade ou des guillemets « courbes » |

Pour une faute de code, le message indique souvent la **ligne**.

> [!TIP]
> Erreur introuvable ? Revenez à la dernière version qui passait le test, puis ajoutez vos changements **un par un**.

## Messages à l'import

| Message | Cause |
|---|---|
| « Ce n'est pas un pilote LEDCore. » | JSON mal écrit, `0x…` dans le JSON, ou champ `name` ou `ble.write` absent |
| « Identifiant de pilote invalide. » | `id` avec des majuscules, des espaces ou des accents |
| « Pilote créé par une version plus récente de LEDCore. » | Mettez l'app à jour |
| « Fichier trop gros pour un pilote. » | Plus de 512 Ko |

## Un pilote est « En erreur »

Ouvrez sa fiche : la raison est écrite en rouge, en haut.

- **« Cette version avait bloqué l'app : elle est désactivée. »** Corrigez le code, puis enregistrez.
- **Autre message :** corrigez, ou réimportez votre copie avec **Remplacer**.
- **Pilote intégré :** touchez **Rétablir la version d'origine**.

## La LED est déréglée après des essais

1. Renvoyez la **trame de base** depuis le fuzzer.
2. Coupez le courant dix secondes.
3. Utilisez la télécommande ou l'app d'origine pour rétablir les réglages.
4. Suivez la procédure de réinitialisation du fabricant, si elle existe.

## Demander de l'aide

Ouvrez une [issue](https://github.com/h4469426pk-cpu/ledcore/issues) avec le modèle de la LED, les versions d'iOS et de LEDCore, ce que vous attendiez, ce qui se passe, et les lignes **ERR** et **TX** utiles.

> [!WARNING]
> Un export complet de la Console contient les noms et identifiants de vos appareils. Copiez plutôt les quelques lignes utiles, ou relisez le fichier avant de le publier.
