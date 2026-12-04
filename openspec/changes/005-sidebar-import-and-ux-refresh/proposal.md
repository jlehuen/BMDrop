# Proposition — 005 : Barre latérale, import navigateurs et refonte de l'ergonomie

## Contexte
Plusieurs défauts d'usage gênaient le travail quotidien dans BMDrop :
- clics de sélection perdus dans la barre latérale ;
- glisser-déposer des collections inopérant ;
- titres reçus avec des « + » à la place des espaces ;
- tags ajoutés sans l'accord de l'utilisateur ;
- aperçu fixé à la fenêtre principale ;
- panneaux montant jusqu'en haut de la fenêtre.

L'utilisateur souhaitait aussi importer directement les favoris de ses navigateurs et disposer d'un manuel intégré.

## Objectifs
1. **Barre latérale fiable (`REQ-UI-05`)** : remplacer `List(selection:)` par une barre sur mesure.
   - Sélection immédiate au clic ; glisser-déposer des collections.
   - Chevrons à droite ; navigation au clavier.
   - Ordre : Tous, Non triés, Favoris, À regarder, Importés, Corbeille.
2. **Fenêtre (`REQ-UI-01`)** : barre d'outils pleine largeur délimitée par un trait fin, trois colonnes `HSplitView` dessous.
   - Bouton et raccourci `⌃⌘S` pour la barre latérale.
   - Panneau de détail instantané.
   - Défilement à la molette sans clic préalable.
3. **Tags sous contrôle de l'utilisateur (`REQ-ORG-03`)** : plus aucun tag automatique (IA `.webloc` comprise).
   - Tri alphabétique français ; liste repliable avec compteur.
   - Suppression de tous les tags.
4. **Filtre Chaînes (`REQ-ORG-05`)** : signets qui sont des pages de chaîne YouTube.
5. **Collection « Importés » (`REQ-ORG-06`)** : renommage de « Import », avec migration automatique.
6. **Import direct des navigateurs (`REQ-IO-03`)** : Safari, Chrome, Brave, Edge, Vivaldi, Chromium, Opera et Firefox, sans export préalable.
7. **Aperçu (`REQ-PRO-01`)** : fenêtre modale, déplaçable et redimensionnable, ouverte aussi par double-clic.
   - Lecteur au format de la vidéo (16:9, ou 9:16 pour les Shorts).
   - Barre de titre sans le nom de la vidéo.
8. **Capture (`REQ-SHARE-03/04`, `REQ-META-02/03`)** :
   - « + » lu comme espace et « + » littéral encodé `%2B` ;
   - titre mis à jour lors d'un nouvel envoi d'un lien existant ;
   - avatar des pages de chaîne YouTube récupéré malgré la page de consentement européenne.
9. **Éditeur de collection (`REQ-UI-06`)** : environ 150 icônes par thèmes.
10. **Manuel intégré (`REQ-UI-07`)** : *Aide > Manuel de BMDrop* (`⌘?`), illustré.
