#!/bin/bash
# Scenario 1 : force brute SSH.
# Couvert par le jeu de regles livre (5760, 5763). Rien a ecrire de notre cote.
# 5712 ne vise que les comptes inexistants ; ici operateur existe.
# Attendu : alerte de niveau 10, regle 5763, agent hote-a.
set -u
source "$(dirname "$0")/00-lib.sh"

CIBLE="${1:-$CIBLE_A}"
TENTATIVES="${TENTATIVES:-20}"

attendre_cible "$CIBLE" 22 || exit 1
marquer_debut "01-bruteforce-ssh vers ${CIBLE}"

for i in $(seq 1 "$TENTATIVES"); do
  sshpass -p "motdepasse${i}" ssh \
    -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null \
    -o ConnectTimeout=3 \
    -o PreferredAuthentications=password \
    -o PubkeyAuthentication=no \
    "operateur@${CIBLE}" "true" >/dev/null 2>&1
  echo "  tentative ${i}/${TENTATIVES}"
  sleep 1
done

marquer_fin "01-bruteforce-ssh"
echo "Attendu : regle 5763, niveau 10, 'sshd: brute force trying to get access to the system. Authentication failed.'"
