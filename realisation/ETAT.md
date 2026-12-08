# État au 8 décembre 2026, 02h45

Note de reprise pour une session qui démarre sans historique. Factuel, pas de
contexte à devinier : tout ce qui suit est vérifiable sur le disque.

## Ce qui tourne déjà

La pile est **montée et démarrée**. Les neuf conteneurs ont démarré avec succès :

```
wazuh-indexer  wazuh-manager  wazuh-dashboard  grafana  recepteur
hote-a  hote-b  hote-c  attaquant
```

Vérifier d'abord, car la pile a peut-être été arrêtée depuis :

```bash
docker compose ps
```

Si les conteneurs tournent encore, **ne relancez pas le démarrage**. Les images
représentent plusieurs Go déjà téléchargés.

## Ce qu'il reste à faire

1. **Les 19 preuves.** Aucune n'a encore été produite : `captures/texte/` est
   vide et `captures/INDEX.md` a ses 23 lignes vides.

   ```bash
   ./scripts/campagne.sh preuves    # sur pile déjà démarrée
   ./scripts/campagne.sh            # tout, si la pile est arrêtée
   ./scripts/campagne.sh 9          # une seule preuve
   ```

   Chaque preuve écrit un transcrit texte dans `captures/texte/`. Les captures
   d'écran de la console Wazuh et de Grafana restent à prendre à la main :
   `campagne.sh` affiche `CAPTURE NAVIGATEUR` à chaque fois, avec le filtre à
   appliquer et le nom de fichier attendu.

2. **Les légendes de `captures/INDEX.md`**, une ligne par image, à remplir au
   moment de la capture.

3. **Le dépouillement des latences.** `campagne.sh` exporte
   `mesures/alertes.json` et `mesures/notifications.log`, puis lance
   `mesures/depouiller.py` **si un python fonctionnel existe**. Sous Git Bash,
   `python3` n'est souvent que l'alias Windows qui n'exécute rien ; dans ce cas
   les exports sont faits et le dépouillement se relance à part.

4. **Le rapport, section scénario 4.** Le rapport décrit encore une détection
   par les journaux du pare-feu. L'implémentation détecte via sshd (règle 5701),
   parce que dans un conteneur `iptables -j LOG` écrit dans le journal noyau de
   l'hôte, auquel le conteneur n'a pas accès. **Le code est juste, le rapport
   ne l'est pas.** Voir la section « Note honnête sur le scénario 4 » du README.

5. **Commit et push.** Dix fichiers sont modifiés ou nouveaux, voir plus bas.

## Trois pannes rencontrées et corrigées, à ne pas rouvrir

| Panne | Cause réelle | Correctif en place |
| --- | --- | --- |
| `The tool to create the certificates does not exist in any bucket` | L'image `wazuh-certs-generator:0.0.2` ne contient pas l'outil, elle le télécharge au lancement depuis un bucket Wazuh qui ne répond pas toujours | `scripts/certificats.sh` génère tout hors ligne avec openssl. L'image n'est plus utilisée. |
| Tous les conteneurs sains, zéro alerte indexée, 401 côté filebeat | `INDEXER_PASSWORD` personnalisé dans `.env`, alors que l'indexeur ne connaît que le hash du mot de passe par défaut | `scripts/utilisateurs.sh` génère `internal_users.yml` avec le bon hash bcrypt, monté dans l'indexeur |
| `/bin/bash^M: bad interpreter` sur les scénarios | 13 scripts étaient en CRLF. Git Bash les tolère sur l'hôte, mais `attaques/` est monté dans un conteneur Linux où le `\r` du shebang est fatal | Tous convertis en LF, et `.gitattributes` force `eol=lf` sur tout le dépôt sauf `*.bat` |

Deux contraintes à ne pas casser dans `certificats.sh` :

- les DN doivent correspondre **exactement** à `admin_dn` et `nodes_dn` de
  `config/wazuh/indexer/opensearch.yml`, au format RFC2253 ;
- les clés doivent être en **PKCS#8** (`BEGIN PRIVATE KEY`). Le plugin security
  ne lit pas le PKCS#1 traditionnel.

Les deux sont vérifiées : l'indexeur a passé la sonde HTTPS de `demarrer.sh`,
donc les certificats sont acceptés par OpenSearch.

## Fichiers générés, jamais commités

Régénérés par `scripts/preparer.sh`, rien à copier d'une machine à l'autre :

```
.env                                        (depuis .env.example)
config/wazuh/manager/authd.pass             (depuis .env)
config/wazuh/indexer/internal_users.yml     (depuis .env, hashs bcrypt)
config/wazuh_indexer_ssl_certs/*            (openssl, hors ligne)
```

## État git

Nouveaux (7) : `.gitattributes`, `ETAT.md`, `lancer-campagne.bat`,
`lancer-preuves.bat`, `scripts/campagne.sh`, `scripts/certificats.sh`,
`scripts/utilisateurs.sh`

Modifiés par un changement de contenu (4) : `.gitignore`, `README.md`,
`docker-compose.yml`, `scripts/preparer.sh`

Modifiés par la seule conversion CRLF vers LF (13), aucun changement de code :
les 8 fichiers de `attaques/`, plus `scripts/demarrer.sh`, `diagnostic.sh`,
`moteur.sh`, `verifier.sh`. Un `git diff` les montre entièrement réécrits ;
c'est normal, chaque ligne a perdu son `\r`. Utilisez
`git diff --ignore-cr-at-eol` pour voir qu'il n'y a rien d'autre.

Contrôle avant tout push, le dépôt est public :

```bash
git ls-files | grep -iE '\.env$|\.pem$|\.key$|authd\.pass|internal_users'
# doit ne rien renvoyer
```

## Piège à connaître

Ne modifiez aucun script pendant qu'il tourne. Bash lit un script par décalage
d'octets : réécrire le fichier en cours d'exécution décale tout et provoque une
erreur de syntaxe sur une ligne parfaitement valide. C'est arrivé une fois ce
soir sur `demarrer.sh`, après la conversion CRLF vers LF.
