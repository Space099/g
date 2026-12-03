# Session Darner : résumé

Date : 2026-12-02. Branche de travail : `ccr-16a81403-xp0yum` (dépôt `space099/g`).

## 1. De quoi s'agit-il

- **Darner** : émulateur Xbox Series X|S pour Windows, en Rust, GPL-3.0. Il exécute le code du jeu nativement et émule le système et le GPU. Un seul jeu fonctionne, d'après le README.
- Première archive : `Darner-v2026.12.01.02.zip` (529 fichiers, commit `a7d321b1…`). Deuxième archive, plus récente : `Darner-main.zip` (542 fichiers, commit `6ff7e83a…`). Ce sont des **sources**, sans `darner.exe`. **Le dossier `darner/` de la branche contient maintenant la deuxième (la plus récente).**
- Le hash `58f8193e…3c29` que tu as donné ne correspond à aucun fichier de l'archive. **Je n'ai pas pu identifier ce `darner.exe`.**
- Dépôt officiel : la première archive pointe vers `codeberg.org/TrustNo1-Coder/Darner`, la plus récente vers `codefloe.com/TrustNo1/Darner`. **Je n'ai pu télécharger ni l'un ni l'autre** (hôtes bloqués pour la session). Je n'ai donc pas pu vérifier que les archives sont identiques à l'original.

## 2. Relecture de sécurité (code source, sans exécution)

Rien de malveillant trouvé. Relecture ciblée, pas ligne par ligne.

| Point | Constat |
|---|---|
| Dépendances | 91 crates, toutes sur crates.io |
| `build.rs` | Bénins, pas de réseau |
| Réseau du jeu | Coupé : connexions hors loopback refusées (`net.rs`) |
| Réseau du programme | Aucun client HTTP. Les scripts PowerShell téléchargent des DLL NVIDIA, AMD, Microsoft après un « [Y/n] », vérifiées par hash et signature |
| Télémétrie | Rien trouvé (recherche par mots-clés) |
| Mises à jour | **Absentes de la 1re archive. Dans la plus récente** : à chaque démarrage, `curl.exe` interroge `codefloe.com` (5 s max), activé par défaut. Désactivable avec `DARNER_UPDATE_CHECK=0` (le lanceur le fait). Le message indique de télécharger la nouvelle version sur un lien d'invitation `fluxer.gg/tvbi7U5D` (plateforme de discussion) : ne pas y prendre un exécutable sans vérification. |
| Persistance, injection | Aucune clé `Run`, aucune tâche planifiée |
| Modifications du jeu | Hooks par build, correctifs (visages, véhicules, ombres…), réécriture d'instructions propres à la console |
| Licence du jeu | `xstore.rs` répond « licence valide » pour le paquet du jeu installé |
| Tiers | Mod **MFG Unlocker** (non testé par le projet), téléchargé seulement si tu l'actives |
| Lanceurs | `-ExecutionPolicy Bypass` (courant, mais un contournement) |

## 3. Matériel

Déclaré par le projet : Windows 10/11, 32 Go de RAM ou plus, SSD, carte NVIDIA RTX (RTX 20 minimum), pilote récent.

Ta configuration : RTX 4080 ou 4060, Ryzen 5 5600X, 64 Go de RAM à 3000 MHz, Windows 11 sur **HDD**, SSD SATA Verbatim 256 Go libre.

- **RTX 4080 (16 Go)** : Series X, 1440p, DLSS Quality, frame generation 2x.
- **RTX 4060 (8 Go)** : Series S, VRAM bridée, frame generation à essayer ensuite.
- **Disque** : dump de 209 Go sur un SSD de 256 Go = environ 25 Gio de marge. Mettre jeu et caches sur le SSD (`DARNER_HOME`), surveiller l'espace libre.
- **À faire de ton côté** : XMP/DOCP dans le BIOS, plan d'alimentation non « Économie d'énergie », planification GPU matérielle activée (nécessaire à la frame generation DLSS), fichier d'échange de préférence sur le SSD.

## 4. Ce qui a été ajouté au dépôt GitHub

Sur la branche `ccr-16a81403-xp0yum` :

| Commit | Contenu |
|---|---|
| `e214d8b` | Sources de l'archive dans `darner/` (non modifiées) + `Play-MyPC.cmd` et `scripts/play-mypc.ps1` |
| `df1844b` | Lanceur : profils pour cartes 8 et 16 Go, avertissements (RAM, alimentation, `darner.exe` déjà lancé), `-Preload` |
| `7c1fde5` | Option `-LowRam` (`DARNER_KEEP_FREED=0`, 4 threads de shaders) |
| `bbee585` | Ce fichier de résumé |
| (suivant) | `darner/` remplacé par l'instantané `6ff7e83a…` ; le lanceur désactive le contrôle de mises à jour (`DARNER_UPDATE_CHECK=0`) |

**Le lanceur n'a jamais été exécuté** (pas de PowerShell ici). Lance d'abord `Play-MyPC.cmd -Check`.

Ce que fait `Play-MyPC.cmd` : lit le GPU, la RAM, Windows, l'espace libre ; fixe `DARNER_HOME` sur le dossier choisi ; coupe le contrôle de mises à jour ; choisit Series X ou S ; lance `darner.exe play`. Il ne télécharge rien et ne modifie aucun réglage Windows. Avec les sources récentes, j'ai seulement vérifié que les options et variables utilisées existent toujours, pas leur comportement.

## 5. Optimisation des shaders / de la RAM

- **Pas de modification du code Rust.** Je n'ai trouvé aucune économie de RAM sûre dans les shaders (traductions déjà sur disque, bibliothèque de pipelines déjà libérée). Sans pouvoir lancer le jeu, une modification aurait été à l'aveugle, et elle vide le cache de shaders.
- Le seul levier réel trouvé est `DARNER_KEEP_FREED=0` : mémoire libérée après quelques secondes au lieu de 5 minutes. Compromis : plus de CPU, saccades possibles. **Non mesuré.**
- Le projet a un audit détaillé (`docs/unified-memory-audit.md`) : le goulot est un thread CPU unique, et la mémoire engagée est de 30 à 46 Go.

## 6. Radicle

- Radicle **1.10.3** installé dans WSL (signature ED25519 vérifiée). Premier essai de téléchargement raté : redirection 307 non suivie (il faut `curl -L`).
- `rad auth` fait. Dépôt **privé** `gtest` créé dans `~/darner` (branche `main`).
- `rad sync` : « no candidate seeds » : normal, aucun pair autorisé. **Le dépôt n'existe que sur ton disque** : fais des sauvegardes de `~/darner` et de `~/.radicle/keys`.
- Le dépôt Radicle (`~/darner`) contient la **première** archive, **pas** le dépôt officiel ni son historique, et pas l'instantané récent.

## 7. Bloqué ou non fait

- `codeberg.org`, `codefloe.com` et `radicle.xyz` bloqués pour la session (tu as refusé l'ajout d'un environnement réseau).
- Accès à ton PC : `list_computer_folders` ne propose que deux dossiers (`SML`, `SwordMasterLegacy`), tous deux « non disponibles ». Aucun dossier Darner partagé. Pistes : mettre à jour l'app Claude de bureau, partager un dossier simple comme `C:\Darner`.
- Non vérifié : le `darner.exe` de hash `58f8193e…`, l'identité de l'archive avec Codeberg, le lanceur, tout gain de performance.

## 8. Prochaines étapes

1. `Play-MyPC.cmd -Check`, puis coller la sortie.
2. Cloner le dépôt officiel toi-même (`codefloe.com/TrustNo1/Darner`, ou Codeberg selon le README que tu suis) et comparer à tes archives (`diff -rq`).
3. Calculer le hash de ton `darner.exe` (`Get-FileHash`) et le comparer à la release officielle.
4. Compiler sous Windows : Rust + Visual Studio Build Tools, `cargo build --release --locked -p darner`.
5. Lancer le jeu, relever F3 (RAM, VRAM, CPU) et F2 (ce qui limite les fps), avec et sans `-LowRam`.
6. Vérifier si le dépôt GitHub `space099/g` est public : il contient le dossier `darner/`.
