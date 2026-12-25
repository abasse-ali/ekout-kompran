# Mes Applis : Ekout Kompran + WebTrad

Une seule app iPhone (iOS 26+), donc **une seule place** sur les 3 qu'autorise un identifiant Apple gratuit, qui contient deux apps. Au démarrage, un menu demande laquelle lancer :

- **Ekout Kompran** : transcription en temps réel, en continu, avec résumé et rédaction par IA (détails ci-dessous).
- **WebTrad** : l'app iPhone de [WebTrad](https://github.com/abasse-ali/WebTrad), incluse dans sa **dernière version publiée** au moment de la compilation (même code natif, même code web, mises à jour automatiques du code web conservées).

**Revenir au menu** : appui long avec **3 doigts** n'importe où, bouton en haut à gauche dans Ekout Kompran, ou fermer puis rouvrir l'app.
Une seule app tourne à la fois. Un enregistrement Ekout continue quand on revient au menu, mais WebTrad ne s'ouvre pas pendant un enregistrement, car les deux se disputeraient le son de l'iPhone. Quitter WebTrad le ferme complètement ; ses chapitres restent enregistrés.

> Les données sont propres à cette app : une ancienne installation séparée de WebTrad garde les siennes. Pour les récupérer : Réglages › Stockage › Sauvegarder dans l'ancienne, puis Restaurer ici.

## Ekout Kompran

App de **transcription en temps réel, en continu**, avec **résumé et rédaction par IA**.

### Ce que fait Ekout Kompran

| Étape | Comment | Internet ? |
|---|---|---|
| **Transcription en direct** | Apple SpeechAnalyzer (iOS 26), sur l'iPhone, en continu, écran verrouillé compris. Un bouton passe du français à l'anglais. | Non |
| **Filet de sécurité** | L'audio est toujours enregistré en parallèle (fichier WAV réparable même si l'app est tuée). Si le direct rate un mot, la passe précise le rattrape. | Non |
| **Transcription précise** | À la fin, Parakeet (NVIDIA, via FluidAudio) retranscrit tout l'audio sur la puce neuronale : français, anglais et mélange des deux. Plusieurs dizaines de fois plus rapide que le temps réel. | Non (sauf téléchargement initial du modèle) |
| **Qui parle** | Séparation des voix (pyannote, sur l'iPhone) → « Intervenant 1, 2… », renommables. | Non |
| **IA** | Résumé + points clés, compte rendu structuré, fiche de révision, demandes toutes prêtes (tâches à faire, e-mail, quiz…) et questions libres. Le meilleur modèle gratuit de NVIDIA du moment, avec passage automatique au suivant quand l'un disparaît ou est surchargé. | Oui (texte seulement, jamais l'audio) |

Autres : repères pendant l'enregistrement, recherche dans tous les enregistrements, lecture audio en touchant un passage (vitesse 1× à 2×, le texte suit le son), export texte, accès aux fichiers audio depuis l'app Fichiers, compression automatique de l'audio après traitement, résumé automatique (au choix), alerte si le micro ne donne plus de son ou si le stockage est presque plein.

**Raccourcis** : « Dis Siri, enregistre avec Mes Applis ». Dans l'app Raccourcis, *Enregistrer*, *WebTrad* et *Ekout Kompran* peuvent aussi devenir des icônes sur l'écran d'accueil ou s'associer au bouton Action.

## Installer l'app sur l'iPhone (gratuit)

Avec un identifiant Apple gratuit, iOS bloque une app au bout de 7 jours (« n'est plus disponible ») si elle n'est pas renouvelée. Deux façons de l'installer et de la renouveler :

| | Avec AltStore | Avec Sideloadly |
|---|---|---|
| Il faut | iOS 27, un compte App Store de l'Union européenne | un PC Windows ou un Mac, un câble |
| Renouveler | sur l'iPhone, en Wi-Fi | le PC allumé, l'iPhone branché (ou en Wi-Fi) |
| Nouvelle version | un bouton dans AltStore | IPA à glisser dans Sideloadly |

**Si l'app est bloquée, ne la supprime pas** : ses enregistrements et ses chapitres sont dedans. Réinstalle-la par-dessus **avec le même identifiant Apple**, tout revient.

### Avec AltStore (sans PC)

AltStore, ce sont deux apps : **AltStore PAL**, la boutique, et **AltStore Classic**, qui installe les apps personnelles. À faire une seule fois, en Wi-Fi :

1. **AltStore PAL** : ouvrir <https://altstore.io/download> dans Safari et suivre les étapes affichées.
2. **AltStore Classic** : la prendre dans AltStore PAL, page *Browse*. Venue de là, elle n'expire pas et n'occupe aucune des 3 places.
3. **LocalDevVPN**, un VPN qui reste à l'intérieur de l'iPhone et dont AltStore Classic a besoin. Apple l'a retiré de l'App Store en décembre 2026 ; il reste une [copie pour AltStore PAL](https://api.altstore.io/source/localdevvpn-repo.surge.sh/repo.json?app=com.jkcoxson.LocalDevVPN), non officielle mais identique aux [fichiers de son co-auteur](https://github.com/se2crid/adp) (comparés le 25 décembre 2026).

La suite se passe dans **AltStore Classic** :

4. *Settings → Set up Remote AltServer → Begin Setup*. Autoriser l'accès au réseau local, puis aller dans *Réglages → Confidentialité et sécurité → Mode développeur* : sous « Autres appareils », toucher la ligne d'AltStore et taper le code de l'iPhone. Connecter ensuite LocalDevVPN.
5. *Sources → +*, coller cette adresse, ajouter la source, puis toucher *FREE* à côté de Mes Applis :

```
https://github.com/abasse-ali/ekout-kompran/releases/latest/download/altstore.json
```

6. Se connecter avec son identifiant Apple. Si l'app était déjà installée avec Sideloadly, prendre **le même identifiant** et ne pas la supprimer : elle est remplacée et garde ses données. Sur l'écran *Import Signing Certificate*, toucher *Skip* deux fois.

Ensuite, AltStore renouvelle l'app en arrière-plan quand il le peut. Pour le faire soi-même : *My Apps → Refresh All*, avec le Wi-Fi et LocalDevVPN connecté. Une automatisation quotidienne de l'app Raccourcis peut aussi enchaîner *Start LocalDevVPN* et *Refresh All Apps*.

En cas de blocage :
- Aucune ligne d'AltStore sous « Autres appareils » : activer AltStore dans *Réglages → Confidentialité et sécurité → Réseau local*, couper tout autre VPN, relancer *Set up Remote AltServer* et rester sur la page Mode développeur. Si rien ne vient, redémarrer l'iPhone.
- Erreur -29004, -22410 ou 503 à la connexion : dans *Settings*, sous *REMOTE ALTSERVER*, toucher *Server*, choisir un autre serveur, puis se reconnecter. Réessayer sans en changer ne sert à rien : c'est ce changement qui donne à AltStore une nouvelle identité. Depuis le 20 décembre 2026 environ, Apple en refuse à peu près une sur deux (-29004) : il faut souvent plusieurs essais. Éviter les serveurs *jkcoxson*, dont le profil est refusé (constaté le 25 décembre 2026).
- AltStore demande l'UDID de l'iPhone (25 caractères, tiret compris) : sur un PC, iTunes le donne, iPhone branché, page *Résumé*, en cliquant sur *Numéro de série* jusqu'à lire *UDID*. Le copier **avant** de se connecter : Apple ferme vite la session. Si l'erreur 1100 (« Your session has expired ») apparaît, se reconnecter avec le même serveur et le coller aussitôt.

À savoir :
- AltStore signe avec son propre certificat : les autres apps installées avec Sideloadly cesseront sans doute de s'ouvrir tant qu'elles n'auront pas été réinstallées ; leurs données restent.
- Un seul VPN à la fois sur l'iPhone : LocalDevVPN coupe les autres tant qu'il est connecté.

### Avec Sideloadly (depuis un PC)

1. **Récupérer l'IPA**, toujours à la même adresse : <https://github.com/abasse-ali/ekout-kompran/releases/latest/download/MesApplis.ipa>
2. **Installer Sideloadly** sur le PC : <https://sideloadly.io> (il faut aussi iTunes et iCloud pour Windows, versions du site d'Apple et non du Microsoft Store, comme indiqué par Sideloadly).
3. Brancher l'iPhone en USB, faire « Se fier à cet ordinateur ».
4. Dans Sideloadly : glisser `MesApplis.ipa`, saisir ton identifiant Apple, laisser **Automatic app refresh** coché, cliquer **Start**.
5. Sur l'iPhone :
   - **Réglages → Général → VPN et gestion de l'appareil** → faire confiance à ton identifiant Apple.
   - **Réglages → Confidentialité et sécurité → Mode développeur** → activer (redémarrage demandé).

Sideloadly la renouvelle ensuite tout seul si ces trois choses sont en place :

1. L'app a été installée avec **Automatic app refresh** coché (étape 4 ci-dessus).
2. **Sideloadly Daemon démarre avec Windows** : Gestionnaire des tâches → *Applications de démarrage* → *Sideloadly Daemon* → *Activer*.
3. Au moins une fois par semaine, l'iPhone est **branché au PC allumé**. Pour se passer du câble : iTunes → iPhone → *Résumé* → *Options* → « Synchroniser avec cet iPhone en Wi-Fi » → *Appliquer* ; il suffit alors du même Wi-Fi, écran allumé.

Le menu de l'app affiche la date de fin et prévient avant.

### Mises à jour

- **WebTrad** se met à jour tout seul.
- **L'IA d'Ekout Kompran** aussi : ses consignes, l'ordre des modèles et les demandes toutes prêtes sont relus chaque jour sur cette page.
- **Le reste de l'app** (menu, enregistrement, transcription) est du code natif : iOS ne l'accepte que signé. Le menu annonce « Nouvelle version prête » : un bouton l'installe avec AltStore ; avec Sideloadly, refaire les étapes 1 et 4.

## Premier lancement

Dans Ekout Kompran, les lignes « Pour bien démarrer » mènent aux bonnes pages des réglages :

1. **Transcription précise** → *Télécharger les modèles* (en Wi-Fi : ~630 Mo pour Parakeet Ultra, ~220 Mo pour Redux).
2. **Intelligence artificielle** : coller ta clé API NVIDIA (gratuite sur <https://build.nvidia.com>, commence par `nvapi-`), puis *Tester*. Laisse le modèle sur *Automatique*.
3. **Texte en direct** → *Installer le français et l'anglais* (modèles d'Apple, pour l'utiliser sans internet).

## Conseils pour ne rien rater

- Pose l'iPhone **près de la source** (bureau du prof, milieu de la table), micro dégagé.
- Laisse l'app tourner : verrouiller l'écran ne coupe pas l'enregistrement. Un appel téléphonique met en pause, et l'enregistrement reprend tout seul ; s'il ne reprend pas, une notification te prévient.
- Après l'arrêt, la transcription précise continue même écran verrouillé (iOS affiche sa progression).
- Sur un iPhone ancien, si l'app se ferme pendant la transcription précise : *Réglages → Transcription précise → Parakeet Redux*.

## Développement

- Projet généré par [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`project.yml`), compilé sans signature par GitHub Actions (`.github/workflows/build-ipa.yml`, Mac Intel par défaut car les Mac ARM gratuits font souvent attendre, Xcode 26.6). Chaque changement sur `main` publie une version `v<numéro>`, avec `MesApplis.ipa` et son catalogue AltStore (`tools/altstore.py`).
- Vérifications rapides de la logique : `Tests/main.swift`, lancées avant chaque compilation.
- Consignes de l'IA, ordre des modèles, demandes toutes prêtes : `EkoutKompran/AI/guide.json`. L'app relit ce fichier sur `main` deux fois par jour au plus : le modifier suffit, sans compilation ni installation. On peut y ajouter un champ, jamais en retirer un (les anciennes versions le lisent aussi).
- Dépendances : [FluidAudio](https://github.com/FluidInference/FluidAudio) 0.18.5 (Parakeet + diarisation CoreML) ; WebTrad via Capacitor 8 (le CI clone WebTrad à sa dernière release `ios-N`, récupère son `web.zip`, lance `npx cap sync ios`, puis intègre `public/`, `capacitor.config.json` et le paquet `CapApp-SPM`).
- Menu et hébergement de WebTrad : `EkoutKompran/Hub/`.
- Code dans `EkoutKompran/` : `Audio/` (micro, WAV, lecteur), `Transcription/` (direct, précise, arrière-plan), `AI/` (client NVIDIA, prompts), `Views/` (SwiftUI).
