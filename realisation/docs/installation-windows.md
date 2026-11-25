# Guide d'installation · Windows + Docker

Projet CI2 · Sujet 13 · Surveillance et détection d'incidents

Ce guide monte la plateforme complète sur un poste Windows, à partir de rien.
Il répond au livrable 6 de l'énoncé : une installation reproductible, c'est-à-dire
qu'une personne extérieure au binôme doit pouvoir suivre ces étapes et obtenir
la même plateforme.

**Durée** : 45 à 60 minutes, dont 20 à 30 d'attente pendant les téléchargements.
**À prévoir** : 8 Go de RAM libre et 30 Go de disque.

---

## Vue d'ensemble

Il faut comprendre une chose avant de commencer, sinon la moitié des erreurs
sont incompréhensibles.

**Vos conteneurs ne tournent pas sur Windows.** Ils tournent dans une machine
virtuelle Linux que Docker Desktop démarre à côté, à travers WSL 2. Cela a trois
conséquences qui reviennent à chaque étape :

- Les réglages noyau, comme `vm.max_map_count`, se font **dans la VM**, pas dans
  Windows. Une commande `sysctl` tapée dans Git Bash ne lit rien d'utile.
- La mémoire allouée à cette VM est plafonnée indépendamment de la RAM du poste.
  Par défaut, le plafond est trop bas pour ce projet.
- Les fins de ligne comptent. Un script copié avec des fins de ligne Windows ne
  démarre pas dans un conteneur Linux.

---

## 1. Vérifier la virtualisation matérielle

Ouvrir le Gestionnaire des tâches, onglet **Performance**, section **Processeur**.
En bas à droite, la ligne **Virtualisation** doit indiquer **Activé**.

Si elle indique Désactivé, redémarrer et entrer dans le BIOS ou l'UEFI, puis
activer :

- sur processeur Intel : **Intel VT-x**, parfois nommé *Intel Virtualization Technology*
- sur processeur AMD : **AMD-V**, souvent nommé **SVM Mode**

Rien de ce qui suit ne fonctionne sans cela.

---

## 2. Activer les deux fonctionnalités Windows

Les deux, pas seulement WSL. C'est l'erreur la plus fréquente, parce que WSL
peut sembler installé alors que la plateforme de machine virtuelle ne l'est pas.

PowerShell **en administrateur** :

```powershell
dism /online /enable-feature /featurename:Microsoft-Windows-Subsystem-Linux /all /norestart
dism /online /enable-feature /featurename:VirtualMachinePlatform /all /norestart
```

Puis **redémarrer le poste**. Pas seulement fermer la fenêtre : la bascule de
ces fonctionnalités demande un vrai redémarrage.

---

## 3. Installer et mettre à jour WSL 2

```powershell
wsl --update
wsl --set-default-version 2
wsl --version
```

`wsl --version` doit afficher une version de noyau. Si la commande n'est pas
reconnue, l'étape 2 n'a pas abouti ou le redémarrage n'a pas eu lieu.

---

## 4. Installer Docker Desktop

Télécharger depuis <https://www.docker.com/products/docker-desktop/> et installer
en laissant **Use WSL 2 instead of Hyper-V** coché.

Au premier lancement, ouvrir **Settings** et vérifier deux points :

- **General** : *Use the WSL 2 based engine* est coché.
- **Resources** : allouer au moins **8 Go** de mémoire et **4** processeurs.

Le second point n'est pas optionnel. La pile de ce projet consomme 5 à 6,5 Go à
elle seule, et le plafond par défaut de la VM est plus bas que cela. Un indexeur
qui redémarre en boucle sans message clair vient presque toujours de là.

Vérifier ensuite, dans n'importe quel terminal :

```powershell
docker --version
docker compose version
docker run --rm hello-world
```

La troisième commande doit afficher un message de bienvenue. Tant qu'elle échoue,
inutile de continuer.

---

## 5. Régler vm.max_map_count

L'indexeur OpenSearch refuse de démarrer si ce paramètre noyau est inférieur à
262144. C'est la panne numéro un de la première heure, et elle n'a aucun rapport
avec la quantité de mémoire disponible.

Comme expliqué en introduction, le réglage se fait dans la VM.

### Méthode permanente, recommandée

Créer le fichier `C:\Users\<votre-nom>\.wslconfig` avec ce contenu :

```ini
[wsl2]
memory=8GB
processors=4
kernelCommandLine = "sysctl.vm.max_map_count=262144"
```

Attention à un détail qui fait perdre du temps : après `sysctl` c'est un **point**,
pas un espace.

Puis appliquer :

```powershell
wsl --shutdown
```

Relancer Docker Desktop, et vérifier :

```powershell
wsl -d docker-desktop sysctl vm.max_map_count
```

Doit répondre `vm.max_map_count = 262144`.

### Méthode temporaire

Si vous voulez juste tester tout de suite :

```powershell
wsl -d docker-desktop sysctl -w vm.max_map_count=262144
```

Ce réglage est **perdu au prochain redémarrage**. Le script `preparer.sh`
l'applique automatiquement de cette façon s'il détecte que la valeur est trop
basse, et vous prévient qu'elle n'est pas permanente.

Deux pièges connus. Docker Desktop écrit lui aussi dans `.wslconfig` quand on
bouge les curseurs de **Settings → Resources**, et peut écraser le fichier lors
d'une mise à jour : si la valeur retombe après une mise à jour de Docker
Desktop, c'est cela. Et `.wslconfig` n'est relu qu'au démarrage de la VM, donc
`wsl --shutdown` est obligatoire après chaque modification.

---

## 6. Installer Git et choisir un terminal

```powershell
winget install --id Git.Git -e
```

Les scripts du projet sont du bash. Deux terminaux conviennent :

- **Git Bash**, installé avec Git. Le plus simple.
- **Une distribution WSL** (`wsl --install -d Ubuntu`). Plus fidèle à un vrai
  poste Linux, et le choix à préférer si vous comptez travailler longtemps dessus.

PowerShell et `cmd` ne conviennent pas : ils n'exécutent pas les scripts `.sh`.

### Le réglage des fins de ligne, à faire avant de cloner

C'est la panne la plus déroutante du projet, parce que l'erreur ne ressemble pas
à sa cause :

```
./scripts/preparer.sh: /bin/bash^M: bad interpreter: No such file or directory
```

Git sous Windows convertit par défaut les fins de ligne en CRLF à l'extraction.
Un script ainsi converti ne démarre plus dans un conteneur Linux. Le dépôt
contient un `.gitattributes` qui force LF, mais le réglage global ne coûte rien :

```powershell
git config --global core.autocrlf input
```

Si vous avez déjà cloné avant ce réglage, le plus rapide est de recloner.

---

## 7. Récupérer le projet

```bash
git clone https://github.com/aymane-drif/cloud-computing-virtualization.git
cd cloud-computing-virtualization/realisation
```

Vérifier que les scripts sont exécutables et en LF :

```bash
file scripts/*.sh
```

La sortie doit mentionner `ASCII text executable`, **sans** `with CRLF line
terminators`. Si CRLF apparaît, reprendre la section 6.

---

## 8. Configurer les mots de passe

```bash
cp .env.example .env
```

Éditer `.env` et changer les trois mots de passe. Les garder en lettres, chiffres
et `!.*-` : ils traversent plusieurs couches de configuration et certains
caractères y sont mal interprétés.

`.env` est dans le `.gitignore` et ne doit jamais être commité. Le fichier
`.env.example`, lui, reste dans le dépôt avec des valeurs d'exemple.

---

## 9. Monter la plateforme

```bash
./scripts/preparer.sh 2>&1 | tee preparer.txt
./scripts/demarrer.sh 2>&1 | tee demarrer.txt
./scripts/verifier.sh 2>&1 | tee verifier.txt
```

`preparer.sh` détecte le moteur, vérifie `vm.max_map_count` dans la VM et
l'applique si besoin, écrit le mot de passe d'enrôlement, puis génère les
certificats.

`demarrer.sh` démarre **dans l'ordre** : l'indexeur seul, puis le gestionnaire,
puis les interfaces, puis le parc. Cet ordre n'est pas cosmétique. Un
`docker compose up -d` global fait échouer le gestionnaire, qui tente d'écrire
dans un indexeur pas encore prêt, et on perd une heure à chercher une mauvaise
cause.

Le premier démarrage télécharge 3 à 4 Go d'images. L'indexeur met 60 à 180
secondes à répondre à froid, et le script affiche des points pendant l'attente.

---

## 10. Vérifier que tout fonctionne

`verifier.sh` doit montrer :

- **trois agents actifs** dans la liste du gestionnaire
- la ligne de cloisonnement affichant `OK : connexion refusee ou expiree`

Ce second point est une **réussite** : il prouve que le parc n'a aucune route
vers l'indexeur, ce qui est la décision d'architecture centrale du projet. Si la
connexion aboutissait, ce serait l'échec.

Les agents mettent jusqu'à deux minutes à s'enrôler après le démarrage du parc.
S'ils apparaissent en `Never connected`, attendre et relancer `verifier.sh`
avant de chercher une panne.

Interfaces :

| Service | Adresse | Identifiants |
| --- | --- | --- |
| Console Wazuh | <https://localhost:8443> | `admin` / voir `.env` |
| Grafana | <http://localhost:3000> | `admin` / voir `.env` |
| Indexeur | **volontairement injoignable** | — |

La console présente un certificat auto-signé : accepter l'avertissement du
navigateur est normal ici.

---

## 11. Premier test de bout en bout

```bash
docker compose exec attaquant /attaques/01-bruteforce-ssh.sh
```

Attendu : une alerte **règle 5712, niveau 10** dans la console sous une trentaine
de secondes.

Si celle-ci passe, toute la chaîne est prouvée : collecte, transport chiffré,
décodage, règles, indexation, affichage. Le reste du projet n'est plus que du
contenu.

---

## En cas de problème

```bash
./scripts/diagnostic.sh > diagnostic.txt 2>&1
```

Une seule commande qui collecte le moteur, `vm.max_map_count`, les limites, l'état
des conteneurs, les deux réseaux avec leur indicateur `internal`, les certificats,
et la fin des journaux de l'indexeur, du gestionnaire et de `hote-a`.

| Symptôme | Cause la plus probable | Correctif |
| --- | --- | --- |
| `bad interpreter: /bin/bash^M` | Fins de ligne CRLF | Section 6, puis recloner |
| L'indexeur s'arrête après quelques secondes | `vm.max_map_count` | Section 5 |
| Conteneurs qui redémarrent en boucle | Mémoire de la VM trop basse | Section 4, Resources |
| `docker: command not found` dans Git Bash | Docker Desktop arrêté | Le lancer et attendre l'icône verte |
| Le gestionnaire échoue au démarrage | Indexeur pas encore prêt | Utiliser `demarrer.sh`, pas `up -d` |
| Un agent reste `Never connected` | Enrôlement en cours | Attendre 2 min, relancer `verifier.sh` |
| La valeur `max_map_count` est retombée | Mise à jour de Docker Desktop | Recréer `.wslconfig`, section 5 |

---

## Arrêt et remise à zéro

Arrêter sans rien perdre :

```bash
docker compose stop
```

Tout supprimer, y compris les alertes déjà indexées :

```bash
docker compose down -v
rm -rf config/wazuh_indexer_ssl_certs
```

La seconde commande oblige à repasser par `preparer.sh`, qui régénère les
certificats. À n'utiliser que pour repartir d'une base propre.
