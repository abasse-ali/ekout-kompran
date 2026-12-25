# Mes Applis : Ekout Kompran + WebTrad

Une seule app iPhone (iOS 26+), donc **une seule place** sur les 3 qu'autorise un identifiant Apple gratuit, qui contient deux apps. Au démarrage, un menu demande laquelle lancer :

- **Ekout Kompran** : transcription en temps réel, en continu, avec résumé et rédaction par IA (détails ci-dessous).
- **WebTrad** : l'app iPhone de [WebTrad](https://github.com/abasse-ali/WebTrad), incluse dans sa **dernière version publiée** au moment de la compilation (même code natif, même code web, mises à jour automatiques du code web conservées).

**Revenir au menu** : appui long avec **3 doigts** n'importe où, bouton ⊞ dans Ekout Kompran, ou fermer puis rouvrir l'app.
Une seule app tourne à la fois. Un enregistrement Ekout continue quand on revient au menu, mais WebTrad ne s'ouvre pas pendant un enregistrement, car les deux se disputeraient le son de l'iPhone. Quitter WebTrad le ferme complètement ; ses chapitres restent enregistrés.

> Les données sont propres à cette app : une ancienne installation séparée de WebTrad garde les siennes. Pour les récupérer : Réglages › Stockage › Sauvegarder dans l'ancienne, puis Restaurer ici.

## Ekout Kompran

App de **transcription en temps réel, en continu**, avec **résumé et rédaction par IA**.

### Ce que fait Ekout Kompran

| Étape | Comment | Internet ? |
|---|---|---|
| **Transcription en direct** | Apple SpeechAnalyzer (iOS 26), sur l'iPhone, en continu, écran verrouillé compris. Bouton 🌐 pour passer du français à l'anglais. | Non |
| **Filet de sécurité** | L'audio est toujours enregistré en parallèle (fichier WAV réparable même si l'app est tuée). Si le direct rate un mot, la passe précise le rattrape. | Non |
| **Transcription précise** | À la fin, Parakeet (NVIDIA, via FluidAudio) retranscrit tout l'audio sur la puce neuronale : français, anglais et mélange des deux. Plusieurs dizaines de fois plus rapide que le temps réel. | Non (sauf téléchargement initial du modèle) |
| **Qui parle** | Séparation des voix (pyannote, sur l'iPhone) → « Intervenant 1, 2… », renommables. | Non |
| **IA** | Résumé + points clés, compte rendu structuré, fiche de révision, demandes toutes prêtes (tâches à faire, e-mail, quiz…) et questions libres. Le meilleur modèle gratuit de NVIDIA du moment, avec passage automatique au suivant quand l'un disparaît ou est surchargé. | Oui (texte seulement, jamais l'audio) |

Autres : repères ★ pendant l'enregistrement, recherche dans tous les enregistrements, lecture audio en touchant l'horodatage (vitesse 1× à 2×), export texte, accès aux fichiers audio depuis l'app Fichiers, compression automatique de l'audio après traitement, résumé automatique (au choix), alerte si le micro ne donne plus de son ou si le stockage est presque plein.

**Raccourcis** : « Dis Siri, enregistre avec Mes Applis ». Dans l'app Raccourcis, *Enregistrer*, *WebTrad* et *Ekout Kompran* peuvent aussi devenir des icônes sur l'écran d'accueil ou s'associer au bouton Action.

## Installer l'app sur l'iPhone (depuis Windows, gratuit)

1. **Récupérer l'IPA**, toujours à la même adresse : <https://github.com/abasse-ali/ekout-kompran/releases/latest/download/MesApplis.ipa>
2. **Installer Sideloadly** sur le PC : <https://sideloadly.io> (il faut aussi iTunes et iCloud pour Windows, versions du site d'Apple et non du Microsoft Store, comme indiqué par Sideloadly).
3. Brancher l'iPhone en USB, faire « Se fier à cet ordinateur ».
4. Dans Sideloadly : glisser `MesApplis.ipa`, saisir ton identifiant Apple, laisser **Automatic app refresh** coché, cliquer **Start**.
5. Sur l'iPhone :
   - **Réglages → Général → VPN et gestion de l'appareil** → faire confiance à ton identifiant Apple.
   - **Réglages → Confidentialité et sécurité → Mode développeur** → activer (redémarrage demandé).

### Garder l'app plus de 7 jours, sans y penser

Avec un identifiant Apple gratuit, iOS bloque l'app au bout de 7 jours (« n'est plus disponible »). Sideloadly la renouvelle tout seul si ces trois choses sont en place :

1. L'app a été installée avec **Automatic app refresh** coché (étape 4 ci-dessus).
2. **Sideloadly Daemon démarre avec Windows** : Gestionnaire des tâches → *Applications de démarrage* → *Sideloadly Daemon* → *Activer*.
3. Au moins une fois par semaine, l'iPhone est **branché au PC allumé**. Pour se passer du câble : iTunes → iPhone → *Résumé* → *Options* → « Synchroniser avec cet iPhone en Wi-Fi » → *Appliquer* ; il suffit alors du même Wi-Fi, écran allumé.

Le menu de l'app affiche la date de fin et prévient deux jours, un jour et trois heures avant. **Si l'app est bloquée, ne la supprime pas** : ses enregistrements et ses chapitres sont dedans. Réinstalle-la par-dessus avec le même identifiant Apple, tout revient.

### Mises à jour

- **WebTrad** se met à jour tout seul, sans PC.
- **L'IA d'Ekout Kompran** aussi : ses consignes, l'ordre des modèles et les demandes toutes prêtes sont relus chaque jour sur cette page.
- **Le reste de l'app** (menu, enregistrement, transcription) est du code natif : iOS ne l'accepte que signé. Le menu annonce « Nouvelle version prête », et il suffit de refaire les étapes 1 et 4 ci-dessus. Le renouvellement automatique reprend ensuite cette nouvelle version.

## Premier lancement

1. **⚙︎ Réglages** → *Télécharger les modèles* (en Wi-Fi : ~630 Mo pour Parakeet Ultra, ~220 Mo pour Redux).
2. *Installer le français et l'anglais hors ligne* (modèles de la transcription en direct d'Apple).
3. Coller ta **clé API NVIDIA** (gratuite sur <https://build.nvidia.com>, commence par `nvapi-`), puis *Tester le modèle*. Laisse le modèle sur *Automatique*.

## Conseils pour ne rien rater

- Pose l'iPhone **près de la source** (bureau du prof, milieu de la table), micro dégagé.
- Laisse l'app tourner : verrouiller l'écran ne coupe pas l'enregistrement. Un appel téléphonique met en pause, et l'enregistrement reprend tout seul ; s'il ne reprend pas, une notification te prévient.
- Après l'arrêt, la transcription précise continue même écran verrouillé (iOS affiche sa progression).
- Sur un iPhone ancien, si l'app se ferme pendant la transcription précise : *Réglages → Modèle → Parakeet Redux*.

## Développement

- Projet généré par [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`project.yml`), compilé sans signature par GitHub Actions (`.github/workflows/build-ipa.yml`, Mac Intel par défaut car les Mac ARM gratuits font souvent attendre, Xcode 26.6). Chaque changement sur `main` publie une version `v<numéro>`.
- Vérifications rapides de la logique : `Tests/main.swift`, lancées avant chaque compilation.
- Consignes de l'IA, ordre des modèles, demandes toutes prêtes : `EkoutKompran/AI/guide.json`. L'app relit ce fichier sur `main` deux fois par jour au plus : le modifier suffit, sans compilation ni installation. On peut y ajouter un champ, jamais en retirer un (les anciennes versions le lisent aussi).
- Dépendances : [FluidAudio](https://github.com/FluidInference/FluidAudio) 0.18.5 (Parakeet + diarisation CoreML) ; WebTrad via Capacitor 8 (le CI clone WebTrad à sa dernière release `ios-N`, récupère son `web.zip`, lance `npx cap sync ios`, puis intègre `public/`, `capacitor.config.json` et le paquet `CapApp-SPM`).
- Menu et hébergement de WebTrad : `EkoutKompran/Hub/`.
- Code dans `EkoutKompran/` : `Audio/` (micro, WAV, lecteur), `Transcription/` (direct, précise, arrière-plan), `AI/` (client NVIDIA, prompts), `Views/` (SwiftUI).
