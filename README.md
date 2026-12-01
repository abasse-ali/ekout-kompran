# Mes Applis : Ekout Kompran + WebTrad

Une seule app iPhone (iOS 26+), donc **une seule place** sur les 3 qu'autorise un identifiant Apple gratuit, qui contient deux apps. Au démarrage, un menu demande laquelle lancer :

- **Ekout Kompran** : transcription en temps réel, en continu, avec résumé et rédaction par IA (détails ci-dessous).
- **WebTrad** : l'app iPhone de [WebTrad](https://github.com/abasse-ali/WebTrad), incluse dans sa **dernière version publiée** au moment de la compilation (même code natif, même code web, mises à jour automatiques du code web conservées).

**Revenir au menu** : appui long avec **3 doigts** n'importe où, bouton ⊞ dans Ekout Kompran, ou fermer puis rouvrir l'app.
Une seule app tourne à la fois. Un enregistrement Ekout continue quand on revient au menu, mais WebTrad ne s'ouvre pas pendant un enregistrement, car les deux se disputeraient le son de l'iPhone. Quitter WebTrad le ferme complètement ; ses chapitres restent enregistrés.

> Les données sont propres à cette app : une ancienne installation séparée de WebTrad garde les siennes. Pour les récupérer, utilise la sauvegarde de WebTrad (Réglages → exporter, puis importer ici).

## Ekout Kompran

App de **transcription en temps réel, en continu**, avec **résumé et rédaction par IA**.

### Ce que fait Ekout Kompran

| Étape | Comment | Internet ? |
|---|---|---|
| **Transcription en direct** | Apple SpeechAnalyzer (iOS 26), sur l'iPhone, en continu, écran verrouillé compris. Bouton 🌐 pour passer du français à l'anglais. | Non |
| **Filet de sécurité** | L'audio est toujours enregistré en parallèle (fichier WAV réparable même si l'app est tuée). Si le direct rate un mot, la passe précise le rattrape. | Non |
| **Transcription précise** | À la fin, Parakeet (NVIDIA, via FluidAudio) retranscrit tout l'audio sur la puce neuronale : français, anglais et mélange des deux. Plusieurs dizaines de fois plus rapide que le temps réel. | Non (sauf téléchargement initial du modèle) |
| **Qui parle** | Séparation des voix (pyannote, sur l'iPhone) → « Intervenant 1, 2… », renommables. | Non |
| **IA** | Résumé + points clés, compte rendu structuré, fiche de révision, questions libres (e-mail, article…). Modèle gratuit de l'API NVIDIA (Mistral Large par défaut). | Oui (texte seulement, jamais l'audio) |

Autres : repères ★ pendant l'enregistrement, recherche dans la transcription, lecture audio en touchant l'horodatage (vitesse 1× à 2×), export texte, accès aux fichiers audio depuis l'app Fichiers, compression automatique de l'audio après traitement.

## Installer l'app sur l'iPhone (depuis Windows, gratuit)

1. **Récupérer l'IPA** : onglet *Actions* du dépôt GitHub → dernier build réussi → artefact `EkoutKompran-ipa` (zip contenant `EkoutKompran.ipa`).
2. **Installer Sideloadly** sur le PC : <https://sideloadly.io> (il faut aussi iTunes et iCloud pour Windows, versions du site d'Apple et non du Microsoft Store, comme indiqué par Sideloadly).
3. Brancher l'iPhone en USB, faire « Se fier à cet ordinateur ».
4. Dans Sideloadly : glisser `EkoutKompran.ipa`, saisir ton identifiant Apple, cliquer **Start**.
5. Sur l'iPhone :
   - **Réglages → Général → VPN et gestion de l'appareil** → faire confiance à ton identifiant Apple.
   - **Réglages → Confidentialité et sécurité → Mode développeur** → activer (redémarrage demandé).
6. Avec un identifiant Apple gratuit, l'app **expire au bout de 7 jours** : rebrancher l'iPhone et relancer Sideloadly (les enregistrements sont conservés). Sideloadly peut aussi le refaire automatiquement en Wi-Fi.

## Premier lancement

1. **⚙︎ Réglages** → *Télécharger les modèles* (en Wi-Fi : ~630 Mo pour Parakeet Ultra, ~220 Mo pour Redux).
2. *Installer le français et l'anglais hors ligne* (modèles de la transcription en direct d'Apple).
3. Coller ta **clé API NVIDIA** (gratuite sur <https://build.nvidia.com>, commence par `nvapi-`), puis *Tester le modèle*.

## Conseils pour ne rien rater

- Pose l'iPhone **près de la source** (bureau du prof, milieu de la table), micro dégagé.
- Laisse l'app tourner : verrouiller l'écran ne coupe pas l'enregistrement. Un appel téléphonique met en pause, et l'enregistrement reprend tout seul.
- Après l'arrêt, la transcription précise continue même écran verrouillé (iOS affiche sa progression).
- Sur un iPhone ancien, si l'app se ferme pendant la transcription précise : *Réglages → Modèle → Parakeet Redux*.

## Développement

- Projet généré par [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`project.yml`), compilé sans signature par GitHub Actions (`.github/workflows/build-ipa.yml`, runner macOS 26 / Xcode 26.6).
- Dépendances : [FluidAudio](https://github.com/FluidInference/FluidAudio) 0.18.5 (Parakeet + diarisation CoreML) ; WebTrad via Capacitor 8 (le CI clone WebTrad à sa dernière release `ios-N`, récupère son `web.zip`, lance `npx cap sync ios`, puis intègre `public/`, `capacitor.config.json` et le paquet `CapApp-SPM`).
- Menu et hébergement de WebTrad : `EkoutKompran/Hub/`.
- Code dans `EkoutKompran/` : `Audio/` (micro, WAV, lecteur), `Transcription/` (direct, précise, arrière-plan), `AI/` (client NVIDIA, prompts), `Views/` (SwiftUI).
