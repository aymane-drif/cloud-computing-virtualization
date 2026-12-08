# Index des captures

Une ligne par image, remplie **au moment de la capture**, pas à la fin.

La colonne « ce qu'on y lit » devient la légende de la figure dans le rapport.
Écrite sur le moment, elle vous évite de redécouvrir deux semaines plus tard ce
qu'une image était censée montrer.

| Fichier | Preuve | Prise le | Ce qu'on y lit |
| --- | --- | --- | --- |
| `01-agents-actifs.png` | 1 | | Console Wazuh, Agents : hote-a, hote-b et hote-c en statut Active, enrôlés avec le mot de passe d'enrôlement. |
| `02-canal-chiffre.png` | 2 | | `filebeat test output` répond « talk to server... OK » : le gestionnaire parle à l'indexeur en TLS, certificat signé par notre autorité. |
| `03-cloisonnement-refus.png` | 3 | | Depuis hote-a, `curl https://wazuh-indexer:9200` échoue (code 6, nom introuvable) : net-soc est `internal=true`, le parc n'a aucune route vers l'indexeur. |
| `04-agent-lecture-seule.png` | 4 | | Le compte operateur ne peut ni lire `client.keys` ni écrire dans `ossec.conf` : « Permission denied », code de sortie 1. |
| `05-bruteforce-alerte.png` | 5 | | Règle 5763, niveau 10, « sshd: brute force trying to get access to the system. Authentication failed. » sur hote-a, compte existant operateur. |
| `06-escalade-alerte.png` | 6 | | Règle 5405 « Unauthorized user attempted to use sudo » pour le compte sans droits, puis 5403/5402 pour l'usage légitime d'operateur. |
| `07a-binaire-avant.png` | 7 | | **irréversible, avant altération.** Empreinte du binaire avant modification, reprise dans le transcrit 07. |
| `07b-integrite-alerte.png` | 7 | | Règle 550 « Integrity checksum changed » sur hote-a, anciennes et nouvelles empreintes côte à côte. |
| `08-scan-alerte.png` | 8 | | Règle 100181, niveau 10, « sshd : balayage de ports probable depuis 172.19.0.3 », MITRE T1046. Écrite par nous : le jeu livré classait chaque sonde en 5722, niveau 0. |
| `09a-silence-attaque.png` | 9 | | **irréversible.** L'énumération tourne (40 refus en 13 s) alors que nos règles sont neutralisées et que hote-c est reconnecté. |
| `09b-silence-console.png` | 9 | | **irréversible, filtre visible.** Filtre `rule.id:100120` sur la fenêtre de l'attaque : aucune alerte. |
| `09c-silence-evenements.png` | 9 | | **irréversible, les données arrivent.** Sans règle, aucun événement n'atteint `wazuh-alerts-*` (archives désactivées) : la preuve de l'arrivée est le transcrit 09, `access.json` de hote-c. |
| `10-enumeration-alerte.png` | 10 | | Règle 100120, niveau 10, « Dossiers : enumeration probable, m.bennani depuis 172.19.0.3 », MITRE T1087. |
| `11-json-natif.png` | 11 | | Événement de l'application en JSON : `app`, `user`, `src_ip`, `dossier_id`, `status` deviennent des champs sans aucun décodeur écrit. |
| `12-decodeur-logtest.png` | 12 | | `wazuh-logtest` : la ligne texte du mode dégradé est prise par notre décodeur `dossiers` (dstuser, srcip, dossier_id, status), règle 100160. |
| `13-regle-base-logtest.png` | 13 | | `wazuh-logtest` : un refus JSON (status 403) déclenche la règle de base 100110, niveau 3. |
| `14-correlation-logtest.png` | 14 | | `wazuh-logtest` : 26 refus, même utilisateur et même source ; le 26e déclenche 100120, niveau 10, MITRE T1087. |
| `15-grafana-dashboard.png` | 15 | | Tableau de bord Grafana alimenté par l'indexeur : alertes par niveau et par agent sur la fenêtre de la campagne. |
| `16-recepteur-notification.png` | 16 | | Le récepteur reçoit de Grafana « [FIRING:1] Alerte de securite niveau 10 ou plus (SOC haute) », valeur 1, environ 10 s après l'alerte 5763, puis « [RESOLVED] » une minute plus tard. Aucune erreur de requête. |
| `17a-journal-vide.png` | 17 | | **irréversible.** `auth.log` de hote-a vidé par l'attaquant, à prendre pendant l'attaque : il se remplit de nouveau ensuite. |
| `17b-alerte-survit.png` | 17 | | L'alerte 5763 est toujours dans la console après l'effacement : elle a quitté l'hôte avant que la trace locale ne disparaisse. |
| `18-faux-positif-silence.png` | 18 | | Filtre `rule.level >= 10`, fenêtre calée sur le début du faux positif (heure dans le transcrit 18) : vide. Trois mots de passe erronés et quatre refus isolés ne réveillent personne. |
| `19-contournement-lent.png` | 19 | | Énumération lente sous le seuil de 25 refus en 30 s : des 100110 de niveau 3, aucune 100120. Angle mort assumé. |
