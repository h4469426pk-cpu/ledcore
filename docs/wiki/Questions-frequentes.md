# Questions fréquentes

### Faut-il Internet ?

Non. LEDCore parle directement à vos LED en Bluetooth. Il n'y a ni compte, ni serveur, ni suivi.

### Puis-je commander mes LED hors de chez moi ?

Non. Le Bluetooth porte à quelques mètres, parfois quelques dizaines sans obstacle.

### Faut-il savoir programmer pour créer un pilote ?

Non. Si vous connaissez la trame de couleur de votre LED, les blocs suffisent : [Tutoriel : pilote sans code](Tutoriel-pilote-sans-code). Trouver cette trame est souvent le plus long.

### Puis-je abîmer ma LED ?

C'est peu probable avec des trames de couleur, mais possible avec des trames inconnues. Lisez les [règles de sécurité](Trouver-un-protocole#règles-de-sécurité).

### Puis-je abîmer mon iPhone avec un pilote ?

Non. Un pilote n'a accès ni à vos fichiers, ni au réseau. Au pire, il bloque l'app, et il est alors écarté au lancement suivant.

### LEDCore peut-il espionner l'app d'origine ?

Non, iOS l'interdit. Il faut un téléphone Android ou des outils de développement : [Trouver un protocole](Trouver-un-protocole#méthode-2--regarder-ce-quenvoie-lapp-dorigine).

### Puis-je utiliser LEDCore et l'app d'origine ensemble ?

Pas en même temps, sur la plupart des LED. Fermez l'une avant d'ouvrir l'autre.

### Pourquoi les effets synchronisés s'arrêtent-ils ?

L'iPhone les calcule image par image, et iOS met l'app en pause quand elle quitte l'écran. Utilisez un effet **de l'appareil** pour une animation permanente.

### Pourquoi mon blanc est-il bleuté ou rosé ?

La LED mélange trois couleurs. La teinte se corrige dans le pilote : [exemple 2](Modifier-un-pilote#exemple-2--corriger-la-teinte-du-blanc).

### LEDCore gère-t-il le Wi-Fi, le Zigbee ou Matter ?

Non, uniquement le Bluetooth Low Energy.

### Les rubans « pixel », où chaque LED a sa couleur, marchent-ils ?

Comme un ruban ordinaire : une couleur pour l'ensemble, et les effets intégrés au contrôleur. L'app ne dessine pas LED par LED.

### Y a-t-il une version Android, iPad ou Apple Watch ?

L'app est conçue pour l'iPhone. Elle a aussi une app Apple Watch, pour watchOS 27 : voir [Apple Watch](https://github.com/h4469426pk-cpu/ledcore#apple-watch). Il n'y a pas de version Android ni iPad.

### Que deviennent mes pilotes si je supprime l'app ?

Ils sont effacés avec elle. Exportez-les d'abord : [Partager un pilote](Partager-un-pilote#exporter).

### Puis-je utiliser un pilote dans un autre projet ?

Les pilotes intégrés et l'app sont sous licence GPL v3. Vous pouvez les réutiliser, à condition de garder cette licence si vous distribuez le résultat. Pour un pilote écrit par quelqu'un d'autre, demandez-lui.
