#!/bin/bash
# Campagne de preuves : enchaine les preuves 1 a 24 (20 = depouillement des latences),
# et ecrit un transcrit texte de chacune dans captures/texte/.
#
# POURQUOI UN TRANSCRIT ET PAS SEULEMENT DES CAPTURES D'ECRAN
# Une capture d'ecran de terminal est une image de texte : illisible une fois
# reduite dans le rapport, et impossible a relire si on a oublie ce qu'elle
# montrait. Le transcrit, lui, se cite. Les captures d'ecran restent utiles
# pour la console Wazuh et Grafana, ou l'interface EST la preuve.
#
# EFFET DE BORD UTILE : les preuves dites irreversibles (7a, 9, 17a) ne le sont
# plus pour la partie terminal, puisque le transcrit est garde. Seules les vues
# navigateur restent a prendre sur le moment, et encore, en elargissant la
# fenetre de temps de la console on les retrouve.
#
# ORDRE OBLIGATOIRE autour des preuves 9 et 10 : la preuve 9 montre qu'AUCUNE
# alerte ne sort sans nos regles. Elle exige donc de tourner avec un
# local_rules.xml neutralise. Le script s'en occupe et remet l'original apres.
#
# Usage :
#   ./scripts/campagne.sh              toute la campagne
#   ./scripts/campagne.sh preuves      saute le demarrage, enchaine les preuves
#   ./scripts/campagne.sh 5            une seule preuve (numero du dossier)
set -u
cd "$(dirname "$0")/.."
source scripts/moteur.sh

CIBLE_ETAPE="${1:-tout}"
TEXTE="captures/texte"
JOURNAL="captures/campagne.log"
REGLES="config/wazuh/manager/rules/local_rules.xml"
mkdir -p "$TEXTE"

detecter_moteur
echo "[campagne] demarree $(date -u +%Y-%m-%dT%H:%M:%SZ)" | tee -a "$JOURNAL"

# ---------------------------------------------------------------- utilitaires

titre() {
  echo
  echo "=============================================================="
  echo "  $*"
  echo "=============================================================="
}

# preuve <numero> <nom-fichier> <titre> -- puis la commande sur stdin
preuve() {
  local num="$1" fichier="$2"; shift 2
  local titre_txt="$*"
  titre "PREUVE ${num} : ${titre_txt}"
  {
    echo "# Preuve ${num} : ${titre_txt}"
    echo "# ${CE} / $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo
  } > "${TEXTE}/${fichier}.txt"
  # la commande arrive par la fonction appelante via "$@" dans executer
}

executer() {
  local fichier="$1"; shift
  "$@" 2>&1 | tee -a "${TEXTE}/${fichier}.txt"
}

a_capturer() {
  echo
  echo "  >>> CAPTURE NAVIGATEUR : $*"
  echo "  >>> le transcrit ci-dessus couvre la partie terminal."
}

attaque() {
  local script="$1"; shift
  $CE exec -T attaquant "/attaques/${script}" "$@" </dev/null
}

# Apres un redemarrage du gestionnaire, un sleep fixe ne suffit pas : l'agent
# met les evenements en file tant qu'il n'est pas reconnecte, et ils sont
# analyses plus tard, avec d'autres regles. On attend que remoted tourne,
# puis que l'agent recoive un nouvel accuse (last_ack change toutes les 10 s).
redemarrer_gestionnaire() {
  local hote="$1" base i
  $CE restart wazuh-manager >/dev/null 2>&1
  for i in $(seq 1 36); do
    $CE exec -T wazuh-manager /var/ossec/bin/wazuh-control status 2>/dev/null \
      | grep -q 'wazuh-remoted is running' && break
    sleep 5
  done
  base="$($CE exec -T "$hote" grep last_ack /var/ossec/var/run/wazuh-agentd.state)"
  for i in $(seq 1 24); do
    sleep 5
    if [ "$($CE exec -T "$hote" grep last_ack /var/ossec/var/run/wazuh-agentd.state)" != "$base" ]; then
      echo "  ${hote} reconnecte au gestionnaire"
      return 0
    fi
  done
  echo "  ATTENTION : ${hote} toujours deconnecte, ne pas utiliser cette preuve"
  return 1
}

# ------------------------------------------------------------------ demarrage

if [ "$CIBLE_ETAPE" = "tout" ]; then
  titre "Preparation"
  ./scripts/preparer.sh || { echo "preparer.sh a echoue, on s'arrete."; exit 1; }
  titre "Demarrage"
  ./scripts/demarrer.sh || { echo "demarrer.sh a echoue, on s'arrete."; exit 1; }
  echo
  echo "Les agents mettent jusqu'a deux minutes a s'enroler. Attente 120 s."
  sleep 120
fi

if [ "$CIBLE_ETAPE" = "tout" ] || [ "$CIBLE_ETAPE" = "preuves" ]; then
  TOUTES=oui
else
  TOUTES=non
fi
veut() { [ "$TOUTES" = "oui" ] || [ "$CIBLE_ETAPE" = "$1" ]; }

# ------------------------------------------------------- preuves 1 a 4 : socle

if veut 1; then
  preuve 1 01-agents-actifs "les trois agents sont enroles et actifs"
  executer 01-agents-actifs $CE exec -T wazuh-manager /var/ossec/bin/agent_control -l
  a_capturer "console Wazuh > Agents, les trois en Active -> 01-agents-actifs.png"
fi

if veut 2; then
  preuve 2 02-canal-chiffre "le canal manager vers indexeur est chiffre"
  executer 02-canal-chiffre $CE exec -T wazuh-manager filebeat test output
  echo >> "${TEXTE}/02-canal-chiffre.txt"
  executer 02-canal-chiffre $CE exec -T wazuh-manager \
    sh -c 'echo | openssl s_client -connect wazuh-indexer:9200 2>&1 | sed -n "1,20p"'
fi

if veut 3; then
  preuve 3 03-cloisonnement-refus "le parc ne joint PAS l'indexeur"
  echo "  (une reussite ici serait un echec du projet)"
  if $CE exec -T hote-a curl -sk -m 5 https://wazuh-indexer:9200 >/dev/null 2>&1; then
    echo "ECHEC : hote-a atteint l'indexeur. Verifiez internal: true sur net-soc." \
      | tee -a "${TEXTE}/03-cloisonnement-refus.txt"
  else
    echo "OK : connexion refusee ou expiree depuis hote-a vers wazuh-indexer:9200" \
      | tee -a "${TEXTE}/03-cloisonnement-refus.txt"
  fi
  executer 03-cloisonnement-refus $CE exec -T hote-a \
    sh -c 'curl -sk -m 5 https://wazuh-indexer:9200 ; echo "code de sortie curl : $?"'
  if [ "$MOTEUR" = "podman" ]; then
    executer 03-cloisonnement-refus podman network inspect soc-sujet13_net-soc --format '{{.Name}} internal={{.Internal}}'
  else
    executer 03-cloisonnement-refus docker network inspect soc-sujet13_net-soc --format '{{.Name}} internal={{.Internal}}'
  fi
fi

if veut 4; then
  preuve 4 04-agent-lecture-seule "l'agent ne peut pas etre altere par l'operateur"
  executer 04-agent-lecture-seule $CE exec -T hote-a \
    sh -c 'ls -l /var/ossec/etc/client.keys /var/ossec/etc/ossec.conf; echo "---"; su operateur -c "cat /var/ossec/etc/client.keys" 2>&1; echo "code de sortie : $?"; echo "---"; su operateur -c "echo casse >> /var/ossec/etc/ossec.conf" 2>&1; echo "code de sortie : $?"'
fi

# -------------------------------------------- preuves 5 a 8 : regles livrees

if veut 5; then
  preuve 5 05-bruteforce "force brute SSH sur un compte existant, regle 5763 attendue (5712 = compte inexistant)"
  executer 05-bruteforce attaque 01-bruteforce-ssh.sh
  sleep 15
  executer 05-bruteforce $CE exec -T wazuh-manager \
    sh -c 'grep -c "\"id\":\"5763\"" /var/ossec/logs/alerts/alerts.json 2>/dev/null; grep "\"id\":\"5763\"" /var/ossec/logs/alerts/alerts.json 2>/dev/null | tail -1'
  a_capturer "console > Security events, filtre rule.id:5763 -> 05-bruteforce-alerte.png"
fi

if veut 6; then
  preuve 6 06-escalade "elevation de privileges, 5405 sur le refus puis 5403 sur le succes"
  executer 06-escalade attaque 02-escalade-sudo.sh
  sleep 15
  executer 06-escalade $CE exec -T wazuh-manager \
    sh -c 'grep -E "\"id\":\"(5402|5403|5405)\"" /var/ossec/logs/alerts/alerts.json 2>/dev/null | tail -2'
  a_capturer "console > filtre rule.id:5405 OR rule.id:5403 -> 06-escalade-alerte.png"
fi

if veut 7; then
  preuve 7 07-integrite "alteration d'un binaire, regle 550 attendue"
  echo "  la somme AVANT alteration est dans le transcrit, pas besoin de capture a chaud."
  executer 07-integrite attaque 03-integrite-binaire.sh
  sleep 20
  executer 07-integrite $CE exec -T wazuh-manager \
    sh -c 'grep "\"id\":\"550\"" /var/ossec/logs/alerts/alerts.json 2>/dev/null | tail -1'
  a_capturer "console > filtre rule.id:550 -> 07b-integrite-alerte.png"
fi

if veut 8; then
  preuve 8 08-scan "balayage de ports, notre regle 100181 (le jeu livre ne voit rien)"
  echo "  RAPPEL rapport : en conteneur, pas de journal pare-feu. sshd classe"
  echo "  chaque sonde en 5722 niveau 0 ; c'est notre regle 100181 qui detecte."
  executer 08-scan attaque 04-scan-ports.sh
  sleep 15
  executer 08-scan $CE exec -T wazuh-manager \
    sh -c 'grep "\"id\":\"100181\"" /var/ossec/logs/alerts/alerts.json 2>/dev/null | tail -1'
  a_capturer "console > filtre rule.id:100181 -> 08-scan-alerte.png"
fi

# ------------------------- preuves 9 et 10 : le coeur du sujet, ordre impose
#
# 9  : sans nos regles, l'enumeration ne declenche rien.
# 10 : avec nos regles, elle declenche 100120.
# On neutralise local_rules.xml pour la 9, puis on remet l'original.

if veut 9; then
  preuve 9 09-silence-sans-regles "sans nos regles, l'enumeration passe inapercue"

  if [ ! -f "${REGLES}.reel" ]; then
    cp "$REGLES" "${REGLES}.reel"
    echo "  original sauvegarde dans ${REGLES}.reel"
  fi

  cat > "$REGLES" <<'STUB'
<!-- Neutralise temporairement par scripts/campagne.sh pour la preuve 9.
     L'original est dans local_rules.xml.reel et sera remis automatiquement.
     Wazuh refuse un groupe vide (analysisd s'arrete) : une regle de niveau 0
     qui ne correspond a rien. -->
<group name="local,">
  <rule id="100001" level="0">
    <match>^preuve-9-aucune-regle-du-sujet$</match>
    <description>Preuve 9 : regles du sujet 13 neutralisees.</description>
  </rule>
</group>
STUB
  echo "  regles neutralisees, redemarrage du gestionnaire"
  redemarrer_gestionnaire hote-c | tee -a "${TEXTE}/09-silence-sans-regles.txt"

  executer 09-silence-sans-regles $CE exec -T wazuh-manager \
    sh -c 'echo "alertes 100120 avant l attaque :"; grep -c "\"id\":\"100120\"" /var/ossec/logs/alerts/alerts.json 2>/dev/null || echo 0'

  executer 09-silence-sans-regles attaque 05-enumeration.sh
  sleep 20

  echo "  les evenements sont-ils bien arrives malgre l'absence d'alerte ?" \
    | tee -a "${TEXTE}/09-silence-sans-regles.txt"
  executer 09-silence-sans-regles $CE exec -T hote-c \
    sh -c 'wc -l /var/log/app-metier/access.json; echo "--- 3 dernieres lignes ---"; tail -3 /var/log/app-metier/access.json'
  executer 09-silence-sans-regles $CE exec -T wazuh-manager \
    sh -c 'echo "alertes 100120 apres l attaque (doit egaler le compte avant) :"; grep -c "\"id\":\"100120\"" /var/ossec/logs/alerts/alerts.json 2>/dev/null || echo 0'

  a_capturer "console vide malgre l'attaque -> 09b-silence-console.png"
  a_capturer "console > Discover, les evenements bruts qui arrivent -> 09c-silence-evenements.png"

  echo
  echo "  restauration des regles reelles"
  cp "${REGLES}.reel" "$REGLES"
  rm -f "${REGLES}.reel"
  redemarrer_gestionnaire hote-c
  echo "  regles restaurees."
fi

if veut 10; then
  preuve 10 10-enumeration-detectee "avec nos regles, la regle 100120 se declenche"
  executer 10-enumeration-detectee $CE exec -T wazuh-manager \
    sh -c 'grep -c "100120" /var/ossec/etc/rules/local_rules.xml; echo "(doit etre > 0 : les regles reelles sont bien en place)"'
  executer 10-enumeration-detectee attaque 05-enumeration.sh
  sleep 25
  executer 10-enumeration-detectee $CE exec -T wazuh-manager \
    sh -c 'grep "\"id\":\"100120\"" /var/ossec/logs/alerts/alerts.json 2>/dev/null | tail -1'
  a_capturer "console > filtre rule.id:100120 -> 10-enumeration-alerte.png"
fi

# ------------------------- preuves 11 a 14 : notre decodeur et nos regles

if veut 11; then
  preuve 11 11-json-natif "le journal applicatif est decode en JSON natif"
  executer 11-json-natif $CE exec -T hote-c tail -2 /var/log/app-metier/access.json
  echo "--- l'alerte correspondante, champs extraits ---" >> "${TEXTE}/11-json-natif.txt"
  executer 11-json-natif $CE exec -T wazuh-manager \
    sh -c 'grep "dossier_id" /var/ossec/logs/alerts/alerts.json 2>/dev/null | tail -1'
  echo "--- la declaration log_format json cote agent ---" >> "${TEXTE}/11-json-natif.txt"
  executer 11-json-natif $CE exec -T hote-c \
    sh -c 'grep -A3 "app-metier" /var/ossec/etc/ossec.conf'
fi

if veut 12; then
  preuve 12 12-decodeur-logtest "wazuh-logtest montre notre decodeur sur la ligne du mode degrade"
  executer 12-decodeur-logtest $CE exec -T wazuh-manager sh -c \
    'echo "2026-12-03T14:22:01Z dossiers user=m.bennani src=172.30.0.50 action=consult dossier=DOS-004912 status=403" | /var/ossec/bin/wazuh-logtest 2>&1 | sed -n "/Phase 2/,\$p"'
fi

# Les evenements JSON reprennent exactement ce qu'ecrit parc/app-metier/app.py.
if veut 13; then
  preuve 13 13-regle-base-logtest "la regle de base 100110 se declenche sur un refus"
  executer 13-regle-base-logtest $CE exec -T wazuh-manager sh -c \
    'echo "{\"ts\":\"2026-12-03T14:22:01Z\",\"app\":\"dossiers\",\"user\":\"m.bennani\",\"src_ip\":\"172.30.0.50\",\"action\":\"consult\",\"dossier_id\":\"DOS-004912\",\"status\":403,\"latency_ms\":3}" | /var/ossec/bin/wazuh-logtest 2>&1 | sed -n "/Phase 2/,\$p"'
fi

if veut 14; then
  preuve 14 14-correlation-logtest "la regle de correlation 100120 au-dela du seuil"
  echo "  Seuil : 25 refus en 30 s, meme user, meme source. On en injecte 26." \
    | tee -a "${TEXTE}/14-correlation-logtest.txt"
  executer 14-correlation-logtest $CE exec -T wazuh-manager sh -c \
    'i=0; while [ $i -lt 26 ]; do echo "{\"ts\":\"2026-12-03T14:22:01Z\",\"app\":\"dossiers\",\"user\":\"m.bennani\",\"src_ip\":\"172.30.0.50\",\"action\":\"consult\",\"dossier_id\":\"DOS-00${i}\",\"status\":403,\"latency_ms\":3}"; i=$((i+1)); done | /var/ossec/bin/wazuh-logtest 2>&1 | grep -B2 -A8 "100120" | tail -30'
fi

# ----------------------------------- preuves 15 et 16 : interfaces et sortie

if veut 15; then
  preuve 15 15-grafana "Grafana lit bien l'indexeur"
  executer 15-grafana $CE exec -T grafana \
    sh -c 'wget -qO- http://localhost:3000/api/health 2>/dev/null || curl -s http://localhost:3000/api/health'
  a_capturer "Grafana http://localhost:3000, le tableau de bord rempli -> 15-grafana-dashboard.png"
fi

if veut 16; then
  preuve 16 16-recepteur "le recepteur a bien recu une notification"
  # Une regle Grafana en erreur notifie aussi "firing" : on affiche la valeur
  # comptee et on signale les erreurs, sinon une panne passe pour une preuve.
  executer 16-recepteur $CE exec -T recepteur python3 -c '
import json, re
for l in open("/var/log/recepteur/notifications.log"):
    n = json.loads(l)
    v = re.search(r"value=(\d+)", n["charge"])
    err = "dataQueryError" in n["charge"] or "DatasourceError" in n["charge"]
    print(n["recu_le"], n["etat"], "valeur=" + (v.group(1) if v else "?"),
          "ERREUR DE REQUETE" if err else "", n["titre"])'
  echo "Attendu : firing avec valeur > 0 apres une attaque, puis resolved, aucune ERREUR." | tee -a "${TEXTE}/16-recepteur.txt"
fi

# ------------------------- preuves 17 a 19 : expedition et resultats negatifs

if veut 17; then
  preuve 17 17-effacement-journal "le journal source efface, l'alerte survit"
  executer 17-effacement-journal attaque 08-effacement-journal.sh
  sleep 10
  echo "--- l'alerte est-elle toujours la, journal source vide ? ---" >> "${TEXTE}/17-effacement-journal.txt"
  executer 17-effacement-journal $CE exec -T hote-a wc -l /var/log/auth.log
  executer 17-effacement-journal $CE exec -T wazuh-manager \
    sh -c 'grep -c "\"id\":\"5763\"" /var/ossec/logs/alerts/alerts.json 2>/dev/null'
  a_capturer "console > l'alerte 5763 encore presente -> 17b-alerte-survit.png"
fi

if veut 18; then
  preuve 18 18-faux-positif "un faux positif provoque ne declenche AUCUNE alerte grave"
  # Toutes les attaques partent de la meme IP. Les echecs des preuves
  # precedentes restent comptes par 5551 (8 en 180 s) et 40112 (240 s), et la
  # preuve 17 tronque auth.log : logcollector relit le fichier et rejoue
  # echecs et connexion reussie de l'attaquant (40112, niveau 12) une
  # quarantaine de secondes plus tard. On attend que tout soit expire.
  echo "  250 s de calme : fenetres de correlation des preuves precedentes expirees."
  sleep 250
  DEPUIS="$(date -u +%Y-%m-%dT%H:%M:%S)"
  executer 18-faux-positif attaque 06-faux-positif.sh
  sleep 20
  echo "--- alertes de niveau >= 10 depuis ${DEPUIS}Z (doit etre 0) ---" >> "${TEXTE}/18-faux-positif.txt"
  executer 18-faux-positif $CE exec -T -e DEPUIS="$DEPUIS" wazuh-manager \
    sh -c 'grep -E "\"rule\":\{\"level\":1[0-9]," /var/ossec/logs/alerts/alerts.json | cut -c15-33 | awk -v d="$DEPUIS" "\$0 >= d" | wc -l'
  a_capturer "console filtree rule.level >= 10, vide sur la fenetre -> 18-faux-positif-silence.png"
fi

if veut 19; then
  preuve 19 19-contournement-lent "une enumeration lente echappe a notre regle, et on le dit"
  echo "  Resultat negatif assume : c'est la limite de la fenetre de 30 s." \
    | tee -a "${TEXTE}/19-contournement-lent.txt"
  executer 19-contournement-lent $CE exec -T wazuh-manager \
    sh -c 'echo "alertes 100120 avant l attaque :"; grep -c "\"id\":\"100120\"" /var/ossec/logs/alerts/alerts.json 2>/dev/null'
  executer 19-contournement-lent attaque 07-contournement-lent.sh
  sleep 20
  executer 19-contournement-lent $CE exec -T wazuh-manager \
    sh -c 'echo "alertes 100120 apres l attaque (doit egaler le compte avant) :"; grep -c "\"id\":\"100120\"" /var/ossec/logs/alerts/alerts.json 2>/dev/null'
  a_capturer "console, aucune 100120 sur la fenetre de l'attaque lente -> 19-contournement-lent.png"
fi

# ------------------------------------- preuves 21 a 24 : securite et charge

if veut 21; then
  preuve 21 21-surface-ecoute "seuls Grafana et la console sont joignables depuis l'hote"
  {
    echo "ports publies par la composition :"
    $CE ps --format '{{.Service}} {{.Ports}}' | grep -E '0\.0\.0\.0' | sed 's/, \[::\][^,]*//g'
    echo
    echo "connexion depuis l'hote :"
    for p in 3000 8443 1514 1515 5601 9200 55000; do
      if timeout 2 bash -c "</dev/tcp/127.0.0.1/${p}" 2>/dev/null; then echo "  ${p} ouvert"; else echo "  ${p} ferme"; fi
    done
    echo "Attendu : 3000 et 8443 ouverts, tout le reste ferme."
  } 2>&1 | tee -a "${TEXTE}/21-surface-ecoute.txt"
fi

if veut 22; then
  preuve 22 22-defauts-refuses "les identifiants de la documentation officielle sont refuses"
  # Depuis la console, seul conteneur qui voit l'indexeur, l'API et Grafana.
  executer 22-defauts-refuses $CE exec -T wazuh-dashboard sh -c '
code() { curl -sk -o /dev/null -w "%{http_code}" "$@"; }
for c in admin:admin admin:SecretPassword kibanaserver:kibanaserver; do
  echo "indexeur  ${c%%:*} / ${c#*:} : $(code -u "$c" https://wazuh-indexer:9200/)"
done
for c in "wazuh-wui:MyS3cr37P450r.*-" wazuh-wui:wazuh-wui wazuh:wazuh; do
  echo "API       ${c%%:*} / ${c#*:} : $(code -u "$c" -X POST https://wazuh-manager:55000/security/user/authenticate)"
done
echo "Grafana   admin / admin : $(code -u admin:admin http://grafana:3000/api/user)"
echo "Attendu : 401 partout."'
fi

if veut 23; then
  preuve 23 23-canal-chiffre "le trafic agent vers gestionnaire est illisible sur le reseau"
  # Ecoute dans l'espace reseau du gestionnaire, depuis l'image de l'attaquant
  # (python3, rien a installer), pendant une force brute sur hote-a.
  GEST="$($CE ps -q wazuh-manager)"
  IMG="$($MOTEUR inspect -f '{{.Image}}' "$($CE ps -q attaquant)")"
  $MOTEUR run --rm -i --network "container:${GEST}" --cap-add NET_RAW \
    --entrypoint python3 "$IMG" - 45 < scripts/ecoute.py > "${TEXTE}/.ecoute" 2>&1 &
  ECOUTE=$!
  sleep 3
  attaque 01-bruteforce-ssh.sh >/dev/null 2>&1
  wait "$ECOUTE"
  {
    cat "${TEXTE}/.ecoute"; rm -f "${TEXTE}/.ecoute"
    echo
    echo "temoin, les memes mots en clair dans auth.log de hote-a :"
    $CE exec -T hote-a sh -c 'printf "  Failed password : "; grep -c "Failed password" /var/log/auth.log'
    echo "Attendu : des paquets captures, zero marqueur en clair."
  } 2>&1 | tee -a "${TEXTE}/23-canal-chiffre.txt"
fi

if veut 24; then
  preuve 24 24-charge "ordre de grandeur : combien d'evenements par seconde la chaine absorbe"
  # Lignes JSON neutres (app=charge, aucune regle) ecrites sur hote-c, et
  # compteur events_received du gestionnaire avant et apres chaque palier.
  # Mesure sur un poste de travail : elle ne se transpose pas a un vrai parc.
  recus() {
    $CE exec -T wazuh-manager sh -c \
      "grep '^events_received=' /var/ossec/var/run/wazuh-analysisd.state | tr -dc 0-9"
  }
  {
    echo "palier_eps  envoyes  recus  ratio"
    for eps in 100 500 1000 2000; do
      avant="$(recus)"
      $CE exec -T hote-c python3 -c '
import json, sys, time
eps, duree = int(sys.argv[1]), 10
f = open("/var/log/app-metier/access.json", "a")
t0 = time.time()
for i in range(eps * duree):
    f.write(json.dumps({"app": "charge", "seq": i}) + "\n")
    retard = t0 + (i + 1) / eps - time.time()
    if retard > 0:
        f.flush(); time.sleep(retard)
f.close()' "$eps"
      sleep 25
      n=$((eps * 10)); r=$(( $(recus) - avant ))
      printf '%10s %8s %6s %5s%%\n' "$eps" "$n" "$r" "$((100 * r / n))"
    done
    echo "Le recu inclut le bruit de fond des trois agents (quelques evenements)."
    echo
    echo "ou se perdent les evenements :"
    $CE exec -T wazuh-manager sh -c '
      printf "  gestionnaire, "; grep "^events_dropped=" /var/ossec/var/run/wazuh-analysisd.state
      printf "  tampon de l agent sature (regles 202 a 204) : "
      grep -cE "\"id\":\"20[2-4]\"" /var/ossec/logs/alerts/alerts.json'
  } 2>&1 | tee -a "${TEXTE}/24-charge.txt"
fi

# ----------------------------------------------------------------- mesures

if [ "$TOUTES" = "oui" ]; then
  titre "Depouillement des latences"
  if [ -f mesures/starts.log ]; then
    # depouiller.py attend mesures/alertes.json au format de reponse _search de
    # l'indexeur, PAS le alerts.json brut du gestionnaire. Les deux n'ont rien
    # a voir : l'un est une liste d'objets par ligne, l'autre une enveloppe
    # avec hits.hits[]._source. Se tromper ici donne zero latence mesuree.
    MDP_INDEXEUR="$(grep -E '^INDEXER_PASSWORD=' .env 2>/dev/null | cut -d= -f2-)"
    if [ -z "$MDP_INDEXEUR" ]; then
      echo "INDEXER_PASSWORD introuvable dans .env, export des alertes impossible."
    else
      echo "  export des alertes depuis l'indexeur"
      $CE exec -T wazuh-indexer curl -sk -u "admin:${MDP_INDEXEUR}" \
        "https://localhost:9200/wazuh-alerts-*/_search?size=10000&sort=timestamp:desc" \
        > mesures/alertes.json 2>/dev/null
      echo "  export du journal du recepteur"
      # le journal JSON du recepteur, pas sa sortie console (texte, sans recu_le)
      $CE exec -T recepteur cat /var/log/recepteur/notifications.log \
        > mesures/notifications.log 2>/dev/null
      # Meme piege que pour utilisateurs.sh : sous Git Bash "python3" peut
      # n'etre que l'alias Windows qui n'execute rien. Les exports ci-dessus
      # sont faits, donc le depouillement peut se refaire a tout moment.
      PY=""
      for c in python3 python py; do
        command -v "$c" >/dev/null 2>&1 || continue
        "$c" -c 'import sys' >/dev/null 2>&1 && { PY="$c"; break; }
      done
      if [ -n "$PY" ]; then
        "$PY" mesures/depouiller.py 2>&1 | tee "${TEXTE}/20-mesures.txt" \
          || echo "depouiller.py a echoue, voir ci-dessus"
      else
        echo "   python introuvable ici : mesures/alertes.json et"
        echo "   mesures/notifications.log sont exportes, le depouillement"
        echo "   se fera separement. Rien n'est perdu."
      fi
    fi
  else
    echo "mesures/starts.log absent : aucune attaque n'a tourne."
  fi
fi

titre "Campagne terminee"
echo "Transcrits : ${TEXTE}/"
ls -1 "$TEXTE" 2>/dev/null
echo
echo "Il reste les captures navigateur marquees CAPTURE NAVIGATEUR ci-dessus."
echo "[campagne] terminee $(date -u +%Y-%m-%dT%H:%M:%SZ)" | tee -a "$JOURNAL"
