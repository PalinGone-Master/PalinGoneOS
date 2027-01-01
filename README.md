<p align="center">
  <img src="docs/readme/banniere.png" alt="PalinGoneOS — le système de la famille et des amis" width="100%">
</p>

<p align="center">
  <a href="https://github.com/PalinGone-Master/PalinGoneOS/tags"><img src="https://img.shields.io/github/v/tag/PalinGone-Master/PalinGoneOS?sort=semver&label=version&color=7A007A&style=flat-square" alt="Version"></a>
  <img src="https://img.shields.io/badge/bas%C3%A9%20sur-NixOS-0B0A0E?style=flat-square&logo=nixos&logoColor=white" alt="Basé sur NixOS">
  <img src="https://img.shields.io/badge/bureau-COSMIC-B24AB2?style=flat-square" alt="Bureau COSMIC">
  <img src="https://img.shields.io/badge/fait%20pour-la%20famille%20%26%20les%20amis-E3A9E3?style=flat-square" alt="Fait pour la famille et les amis">
</p>

<p align="center">
  <b>Un ordinateur qui marche, tout simplement.</b><br>
  PalinGoneOS s'installe en quelques questions, se met à jour en un clic<br>
  et reste toujours dans le même état, machine après machine.
</p>

<br>

<p align="center">
  <img src="docs/readme/parcours.png" alt="1. Créer la clé · 2. Démarrer sur la clé · 3. Installer · 4. Profiter" width="100%">
</p>

---

## 🟣 Avant de commencer

| | Ce qu'il faut |
| :---: | --- |
| 💻 | **L'ordinateur à installer** : un PC (processeur Intel ou AMD 64 bits), avec **4 Go de mémoire** ou plus |
| 💽 | **Un disque d'au moins 64 Go** — ⚠️ **il sera entièrement effacé** |
| 🔑 | **Une clé USB de 4 Go ou plus** — elle aussi sera effacée |
| 🌐 | **Internet** pendant l'installation (câble ou Wi-Fi) |
| 🔌 | L'ordinateur **branché sur secteur**, et **30 minutes à une heure** devant vous |

> [!WARNING]
> **Sauvegardez vos photos, documents et fichiers importants avant de commencer.**
> L'installation efface tout le disque choisi, et la création de la clé efface toute la clé.

---

## 1 · Créer la clé d'installation

Sur **n'importe quel ordinateur** (celui à installer ou un autre), téléchargez l'outil qui correspond à son système :

<p align="center">
  <a href="https://github.com/PalinGone-Master/PalinGoneOS/releases/download/installateur/PalinGoneOS-Cle-Windows.exe"><img src="https://img.shields.io/badge/Windows-T%C3%A9l%C3%A9charger-7A007A?style=for-the-badge&logo=windows&logoColor=white" alt="Télécharger pour Windows"></a>
  &nbsp;
  <a href="https://github.com/PalinGone-Master/PalinGoneOS/releases/download/installateur/PalinGoneOS-Cle-macOS"><img src="https://img.shields.io/badge/macOS-T%C3%A9l%C3%A9charger-7A007A?style=for-the-badge&logo=apple&logoColor=white" alt="Télécharger pour macOS"></a>
  &nbsp;
  <a href="https://github.com/PalinGone-Master/PalinGoneOS/releases/download/installateur/PalinGoneOS-Cle-Linux"><img src="https://img.shields.io/badge/Linux-T%C3%A9l%C3%A9charger-7A007A?style=for-the-badge&logo=linux&logoColor=white" alt="Télécharger pour Linux"></a>
</p>

Branchez la clé USB, puis lancez l'outil :

- **Windows** — double-cliquez sur `PalinGoneOS-Cle-Windows.exe`.
  Si Windows affiche *« Windows a protégé votre ordinateur »*, cliquez sur **Informations complémentaires**, puis **Exécuter quand même**. Répondez **Oui** quand il demande l'autorisation administrateur.
- **macOS** (Mac à puce Apple) — ouvrez le **Terminal** dans le dossier Téléchargements et tapez :
  ```sh
  xattr -d com.apple.quarantine PalinGoneOS-Cle-macOS
  chmod +x PalinGoneOS-Cle-macOS
  ./PalinGoneOS-Cle-macOS
  ```
- **Linux** — dans un terminal, dans le dossier Téléchargements :
  ```sh
  chmod +x PalinGoneOS-Cle-Linux
  ./PalinGoneOS-Cle-Linux
  ```
- **Déjà sous PalinGoneOS ?** Une seule commande :
  ```sh
  nix run github:PalinGone-Master/PalinGoneOS#cle
  ```

L'outil s'occupe de tout : il **télécharge** la dernière version, **vérifie** qu'elle est intacte, vous laisse **choisir la clé**, l'**écrit**, la **relit** entièrement, puis l'**éjecte**.

<p align="center">
  <img src="docs/readme/outil-cle.png" alt="L'outil de création de la clé : choix de la clé USB" width="85%">
</p>

> [!TIP]
> Un téléchargement coupé reprend là où il s'était arrêté. Seules les clés USB sont proposées : vérifiez quand même le nom et la taille, car un disque dur USB apparaîtrait aussi.

<details>
<summary><b>Je préfère faire la clé moi-même</b></summary>

<br>

1. Téléchargez l'image : [`PalinGoneOS-installateur.iso`](https://github.com/PalinGone-Master/PalinGoneOS/releases/download/installateur/PalinGoneOS-installateur.iso) (environ 1,4 Go) et son empreinte [`.sha256`](https://github.com/PalinGone-Master/PalinGoneOS/releases/download/installateur/PalinGoneOS-installateur.iso.sha256).
2. Écrivez-la sur la clé avec **GNOME Disques** (« Restaurer l'image disque »), **Rufus** (Windows, mode « DD ») ou **balenaEtcher**.

</details>

---

## 2 · Démarrer l'ordinateur sur la clé

1. Branchez la clé sur l'ordinateur à installer, **éteint**.
2. Allumez-le et **appuyez aussitôt, plusieurs fois,** sur la touche du **menu de démarrage** (voir le tableau).
3. Dans la liste, choisissez la clé dont le nom **commence par « UEFI »**.
4. Au menu de PalinGoneOS, gardez la première entrée (**« Installer PalinGoneOS »**) et appuyez sur **Entrée**.

| Marque | Touche | | Marque | Touche |
| --- | :---: | --- | --- | :---: |
| **Acer** | `F12` | | **HP** | `F9` *(ou `Échap` puis `F9`)* |
| **Asus** | `F8` ou `Échap` | | **Lenovo** | `F12` *(ou `Fn` + `F12`)* |
| **Dell** | `F12` | | **MSI** | `F11` |
| **Gigabyte** | `F12` | | **Toshiba** | `F12` |

<details>
<summary><b>La clé n'apparaît pas, ou l'ordinateur refuse de démarrer dessus</b></summary>

<br>

- **« Secure Boot violation » ou retour direct à l'ancien système** : entrez dans le BIOS (souvent `F2` ou `Suppr` au démarrage), désactivez **Secure Boot**, enregistrez (`F10`) et recommencez.
- **Pas d'entrée « UEFI »** : dans le BIOS, activez le mode **UEFI** (et désactivez « Legacy » ou « CSM »). PalinGoneOS ne s'installe qu'en mode UEFI.
- **Sur certains Lenovo IdeaPad** : ordinateur éteint, appuyez sur le petit bouton **Novo** (un trou à côté de la prise ou du bouton d'alimentation) et choisissez *Boot Menu*.
- Essayez une **autre prise USB**, de préférence directement sur l'ordinateur.

</details>

---

## 3 · Installer PalinGoneOS

L'installateur démarre tout seul. Il vous guide en **9 étapes**, toujours au même endroit : le logo en haut, **l'heure et les étapes** à droite, les questions au milieu et **la barre de progression** en bas.

<table>
  <tr>
    <td width="50%"><img src="docs/readme/installateur-accueil.png" alt="Accueil de l'installateur"></td>
    <td width="50%"><img src="docs/readme/installateur-disque.png" alt="Choix du disque"></td>
  </tr>
  <tr>
    <td align="center"><b>Bienvenue</b> · vérifiez les trois points, puis <i>Commencer</i></td>
    <td align="center"><b>Choix du disque</b> · la clé USB n'apparaît jamais</td>
  </tr>
  <tr>
    <td><img src="docs/readme/installateur-compte.png" alt="Création du compte"></td>
    <td><img src="docs/readme/installateur-progression.png" alt="Installation en cours"></td>
  </tr>
  <tr>
    <td align="center"><b>Votre compte</b> · nom, identifiant, mot de passe</td>
    <td align="center"><b>Installation</b> · tout se fait tout seul</td>
  </tr>
</table>

**Ce que l'on vous demande :**

1. **Bienvenue** — un rappel de ce qu'il faut avant de commencer.
2. **Connexion à Internet** — avec un câble, rien à faire. Sinon, choisissez votre **Wi-Fi** et tapez son mot de passe.
3. **Choix du disque** — choisissez le disque, puis tapez **`EFFACER`** en majuscules pour confirmer. *Tant que le mot n'est pas tapé, rien n'est effacé.*
4. **Votre compte** — votre **nom** (affiché à la connexion), votre **identifiant** (proposé automatiquement), le **nom de la machine**, et votre **mot de passe** deux fois.

**Ensuite, tout se fait tout seul :** préparation du disque, détection du matériel, téléchargement, installation et finalisation. Laissez l'ordinateur **allumé et branché** : c'est le moment d'aller prendre un café ☕.

À la fin : **retirez la clé USB**, cliquez sur **Redémarrer**, puis choisissez votre nom à l'écran de connexion. **Bienvenue dans PalinGoneOS !** 🎉

<details>
<summary><b>Un souci pendant l'installation ?</b></summary>

<br>

- **Un message d'erreur** : lisez-le, puis cliquez sur **Réessayer**. Si le problème revient, redémarrez sur la clé et recommencez l'installation.
- **Écran trop petit** : l'installateur passe tout seul en **mode texte simple**, qui pose les mêmes questions.
- **Plus rien à l'écran** : l'installateur est sur `Ctrl` + `Alt` + `F7`, le mode texte sur `Ctrl` + `Alt` + `F1`.
- **Le relancer à la main** : `sudo palingoneos-install` (ou `sudo palingoneos-install --texte` pour le mode texte).
- **Se connecter au Wi-Fi à la main** : `nmtui`.

</details>

---

## 4 · Profiter

- 🔄 **Les mises à jour** : une notification (avec son petit *ding-dong*) vous prévient quand une nouvelle version est prête. Ouvrez le **Centre de maintenance** : il vous raconte ce qui change, puis cliquez sur **Lancer la mise à jour**. Rien ne s'installe jamais sans vous.
- 🧰 **Déjà installé** : le bureau **COSMIC**, Firefox et Google Chrome, Thunderbird, VLC, Kdenlive, KeePassXC, Steam, Discord, la sauvegarde **Déjà Dup**, GNOME Disques, l'impression et la numérisation…
- 🛟 **Un souci ?** Appelez Dylan 😉

---

<details>
<summary><b>🛠️ Pour les curieux : fabriquer soi-même</b></summary>

<br>

| Pour… | Commande |
| --- | --- |
| Fabriquer l'image d'installation | `nix build .#iso` → `result/iso/PalinGoneOS-installateur.iso` |
| Lancer l'outil de la clé depuis le dépôt | `nix run .#cle` |
| Essayer l'outil sans rien écrire | `PGOS_SIMULATION=1 python3 outils/cle/palingoneos_cle.py` |
| Tester la construction du système | `sudo nixos-rebuild build --impure --flake .#palingoneos` |

L'image et les trois outils sont refabriqués automatiquement par GitHub à chaque changement de `installer/` ou de `outils/cle/`, puis déposés dans la publication [**installateur**](https://github.com/PalinGone-Master/PalinGoneOS/releases/tag/installateur) (toujours la même adresse de téléchargement). Détails de l'outil : [`outils/cle/LISEZMOI.md`](outils/cle/LISEZMOI.md).

</details>

<br>

<p align="center">
  <img src="docs/readme/icone.png" alt="" width="56"><br>
  <sub><b>PalinGoneOS</b> · fait avec ❤️ pour la famille et les amis, sur une base <a href="https://nixos.org">NixOS</a></sub>
</p>
