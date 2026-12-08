# Piloter ses LED

## L'onglet Pilotage

Chaque tuile est une LED ou un groupe.

| Geste | Effet |
|---|---|
| Toucher une tuile | Ouvre ses réglages |
| Appui long | Couleurs rapides, luminosité 100, 50 ou 20 %, connexion et déconnexion |
| **Éditer** | Déplacer et redimensionner les tuiles ; toucher une tuile ouvre sa fiche |
| **+** | Crée un groupe |

Dans un groupe, l'option **Tous, y compris les prochains** ajoute d'elle-même les LED que vous appairerez plus tard.

## Les cinq réglages d'une LED

<p align="center">
  <img src="https://raw.githubusercontent.com/h4469426pk-cpu/ledcore/main/docs/screenshot/reglage-led.png" width="200" alt="Roue des couleurs et luminosité">
  <img src="https://raw.githubusercontent.com/h4469426pk-cpu/ledcore/main/docs/screenshot/effets.png" width="200" alt="Effets synchronisés et effets de l'appareil">
  <img src="https://raw.githubusercontent.com/h4469426pk-cpu/ledcore/main/docs/screenshot/scenes.png" width="200" alt="Scènes">
  <img src="https://raw.githubusercontent.com/h4469426pk-cpu/ledcore/main/docs/screenshot/alarme.png" width="200" alt="Horaires">
</p>

### Couleur

Choisissez une teinte, puis touchez l'étoile pour l'ajouter aux favoris. Vos favoris reviennent dans l'appui long, la Live Activity et les raccourcis.

### Blancs

De 1800 K (chaud, orangé) à 7000 K (froid, bleuté).

> [!NOTE]
> Une LED RVB n'a souvent pas de vraie diode blanche : le blanc est un mélange de rouge, vert et bleu. Deux modèles peuvent donc donner deux blancs différents pour la même valeur. Vous pouvez corriger la teinte dans le pilote : [Modifier un pilote](Modifier-un-pilote#exemple-2--corriger-la-teinte-du-blanc).

### Effets

| | Effets synchronisés | Effets de l'appareil |
|---|---|---|
| Calculés par | L'iPhone | La LED |
| Identiques sur tous les modèles | Oui | Non |
| Continuent app fermée | **Non** | Oui |

Si un pilote connaît mal ses effets, un compteur **Effet n° …** permet de les parcourir un par un.

### Scènes

Utilisez les scènes fournies, ou réglez vos LED puis touchez **Enregistrer l'état actuel**. Un appui long sur une de vos scènes la supprime.

### Horaires

Les horaires sont écrits **dans la mémoire de la LED**. Ils se déclenchent donc sans l'iPhone.

> [!IMPORTANT]
> Les horaires dépendent de l'horloge interne de la LED. LEDCore la met à l'heure à chaque connexion, si le pilote sait le faire. Après une coupure de courant, ouvrez l'app une fois pour la remettre à l'heure.

> [!WARNING]
> **Tout effacer** supprime aussi les horaires créés avec l'app d'origine ou la télécommande. Dissocier une LED, au contraire, **ne** les efface **pas** : ils continuent de se déclencher.

Sur la barre Magic Light, les horaires ne peuvent pas être relus et restent à confirmer sur l'appareil.

## Changer l'apparence

**Réglages > Changer l'apparence de l'application** propose quatre apparences, trois opacités de verre, quatre palettes, quatre icônes et deux modes dynamiques : **Caméléon** suit la couleur de vos LED, **RGB Wave** fait défiler l'arc-en-ciel.

Ensuite : [Widgets et raccourcis](Widgets-et-raccourcis).
