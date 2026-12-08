#!/bin/bash
# Remise a zero des donnees avant une campagne propre.
#
# Repart de zero : alertes indexees, journaux du gestionnaire, registre
# filebeat, notifications du recepteur, mesures et transcrits.
# Garde : images, certificats, enrolement des agents, comptes de l'indexeur.
# Les anciennes mesures et transcrits sont deplaces dans archives/, pas effaces.
#
# Usage : ./scripts/remise-a-zero.sh   puis   ./scripts/campagne.sh preuves
set -eu
cd "$(dirname "$0")/.."
source scripts/moteur.sh
detecter_moteur

PROJET="$(sed -n 's/^name: *//p' docker-compose.yml)"
ARCHIVE="archives/$(date -u +%Y%m%dT%H%M%SZ)"

echo "[1/5] anciennes mesures et transcrits -> ${ARCHIVE}"
mkdir -p "$ARCHIVE"
for f in mesures/starts.log mesures/alertes.json mesures/notifications.log \
         mesures/latences.csv captures/texte captures/campagne.log \
         captures/campagne-console.log; do
  if [ -e "$f" ]; then mv "$f" "$ARCHIVE/"; fi
done

echo "[2/5] arret du gestionnaire"
$CE stop wazuh-manager >/dev/null 2>&1
$CE rm -f wazuh-manager >/dev/null 2>&1

echo "[3/5] suppression des alertes indexees"
P="$(grep -E '^INDEXER_PASSWORD=' .env | cut -d= -f2-)"
for idx in $($CE exec -T wazuh-indexer curl -sk -u "admin:${P}" \
               "https://localhost:9200/_cat/indices/wazuh-alerts-*?h=index"); do
  $CE exec -T wazuh-indexer curl -sk -o /dev/null -u "admin:${P}" \
    -X DELETE "https://localhost:9200/${idx}"
  echo "  ${idx} supprime"
done
unset P

echo "[4/5] journaux du gestionnaire, registre filebeat, recepteur, Grafana"
# Les deux volumes ensemble : un registre filebeat sans alerts.json, ou
# l'inverse, renverrait ou perdrait des alertes.
$MOTEUR volume rm "${PROJET}_manager-logs" "${PROJET}_filebeat-var" >/dev/null
$CE up -d --no-deps wazuh-manager >/dev/null 2>&1
$CE exec -T recepteur sh -c ': > /var/log/recepteur/notifications.log'
# Recharge la regle d'alerte provisionnee et repart d'un etat Normal.
$CE restart grafana >/dev/null 2>&1

echo "[5/5] attente du gestionnaire et des agents"
for i in $(seq 1 36); do
  $CE exec -T wazuh-manager /var/ossec/bin/wazuh-control status 2>/dev/null \
    | grep -q 'wazuh-remoted is running' && break
  sleep 5
done
ok=oui
for hote in hote-a hote-b hote-c; do
  base="$($CE exec -T "$hote" grep last_ack /var/ossec/var/run/wazuh-agentd.state)"
  r=non
  for i in $(seq 1 24); do
    sleep 5
    if [ "$($CE exec -T "$hote" grep last_ack /var/ossec/var/run/wazuh-agentd.state)" != "$base" ]; then
      r=oui; break
    fi
  done
  if [ "$r" = oui ]; then echo "  ${hote} reconnecte"; else echo "  ATTENTION : ${hote} deconnecte"; ok=non; fi
done

[ "$ok" = oui ] && echo "Pret. Lancer : ./scripts/campagne.sh preuves" || exit 1
