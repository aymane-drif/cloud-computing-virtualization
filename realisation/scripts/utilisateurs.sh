#!/bin/bash
# Fabrique config/wazuh/indexer/internal_users.yml a partir de .env.
#
# LE PROBLEME QUE CE SCRIPT RESOUT
# L'image wazuh-indexer embarque son propre internal_users.yml, dans lequel le
# compte admin porte le hash du mot de passe PAR DEFAUT (SecretPassword). Si
# .env definit un INDEXER_PASSWORD personnalise, le gestionnaire et le
# dashboard presentent a l'indexeur un mot de passe qu'il ne connait pas : 401
# a chaque requete, aucune alerte indexee, et une campagne de preuves vide
# alors que tous les conteneurs ont l'air sains. Echec silencieux, le pire.
#
# DEUX METHODES DE HACHAGE, DANS CET ORDRE
#   1. l'outil officiel embarque dans l'image de l'indexeur :
#        plugins/opensearch-security/tools/hash.sh
#      Il utilise la JVM de l'image, donc il ne demande RIEN sur la machine
#      hote. C'est la methode a privilegier : l'image est de toute facon
#      telechargee, et ca marche sur un poste sans python.
#   2. a defaut, python + bcrypt.
# La methode 1 existe parce que la 2 echoue la ou on ne l'attend pas : sous
# Git Bash, "python3" est souvent le simple alias Windows qui affiche
# "Python was not found" et ne fait rien.
#
# POURQUOI GENERER PLUTOT QUE COMMITER LE FICHIER
# internal_users.yml contient des hashs derives des mots de passe reels, et le
# depot est public. On le genere donc a la demande, et on l'ignore dans git,
# exactement comme authd.pass et .env.
set -eu
cd "$(dirname "$0")/.."

DEST="config/wazuh/indexer/internal_users.yml"

# Idempotent : present, on n'y touche pas. Regenerer changerait le sel sans
# raison et forcerait un reset de l'index de securite.
if [ -s "$DEST" ]; then
  echo "   ${DEST} existe deja, on garde."
  exit 0
fi

if [ ! -f .env ]; then
  echo "ERREUR : .env absent. Lancez d'abord scripts/preparer.sh." >&2
  exit 1
fi

MDP_ADMIN="$(grep -E '^INDEXER_PASSWORD=' .env | cut -d= -f2-)"
[ -n "${MDP_ADMIN}" ] || { echo "ERREUR : INDEXER_PASSWORD vide dans .env." >&2; exit 1; }

# Le dashboard s'authentifie en kibanaserver avec ce mot de passe, lu dans
# .env comme le fait docker-compose.yml (DASHBOARD_PASSWORD).
MDP_KIBANASERVER="$(grep -E '^DASHBOARD_PASSWORD=' .env | cut -d= -f2-)"
[ -n "${MDP_KIBANASERVER}" ] || { echo "ERREUR : DASHBOARD_PASSWORD vide dans .env." >&2; exit 1; }

VERSION="$(grep -E '^WAZUH_VERSION=' .env | cut -d= -f2-)"
VERSION="${VERSION:-4.9.2}"
IMAGE_INDEXEUR="docker.io/wazuh/wazuh-indexer:${VERSION}"

if command -v docker >/dev/null 2>&1; then
  MOTEUR_BIN=docker
elif command -v podman >/dev/null 2>&1; then
  MOTEUR_BIN=podman
else
  MOTEUR_BIN=""
fi

# Un hash bcrypt valide : $2a/$2b/$2y, cout sur 2 chiffres, puis 53 caracteres.
EXPR_HASH='^\$2[aby]\$[0-9]{2}\$.{53}$'

trouver_python() {
  for c in python3 python py; do
    command -v "$c" >/dev/null 2>&1 || continue
    "$c" -c 'import sys' >/dev/null 2>&1 && { echo "$c"; return 0; }
  done
  return 1
}

hacher_via_image() {
  [ -n "$MOTEUR_BIN" ] || return 1
  "$MOTEUR_BIN" run --rm "$IMAGE_INDEXEUR" \
    bash /usr/share/wazuh-indexer/plugins/opensearch-security/tools/hash.sh -p "$1" \
    2>/dev/null | tr -d '\r' | grep -E "$EXPR_HASH" | tail -1
}

hacher_via_python() {
  [ -n "${PY:-}" ] || return 1
  MDP="$1" "$PY" -c '
import os, bcrypt
print(bcrypt.hashpw(os.environ["MDP"].encode("utf-8"), bcrypt.gensalt(rounds=12)).decode("utf-8"))' \
    2>/dev/null | grep -E "$EXPR_HASH" | tail -1
}

METHODE=""
hacher() {
  local h
  if [ "$METHODE" != "python" ]; then
    h="$(hacher_via_image "$1" || true)"
    if [ -n "$h" ]; then METHODE="image"; echo "$h"; return 0; fi
  fi
  if [ -z "${PY:-}" ]; then PY="$(trouver_python || true)"; fi
  if [ -n "${PY:-}" ] && ! "$PY" -c 'import bcrypt' >/dev/null 2>&1; then
    "$PY" -m pip install --quiet bcrypt >/dev/null 2>&1 || true
  fi
  h="$(hacher_via_python "$1" || true)"
  if [ -n "$h" ]; then METHODE="python"; echo "$h"; return 0; fi
  return 1
}

if ! H_ADMIN="$(hacher "$MDP_ADMIN")"; then
  cat >&2 <<AIDE
   ERREUR : impossible de calculer les hashs bcrypt.
   Aucune des deux methodes n'a fonctionne :
     - outil embarque dans ${IMAGE_INDEXEUR} (via ${MOTEUR_BIN:-aucun moteur trouve})
     - python + bcrypt

   Trois sorties, de la plus propre a la plus rapide :
     1. verifier que Docker (ou Podman) fonctionne, puis relancer preparer.sh
     2. installer Python depuis python.org en cochant "Add to PATH"
     3. mettre INDEXER_PASSWORD=SecretPassword dans .env : c'est le defaut de
        l'image, l'indexeur le connait deja et ce fichier devient inutile.
        Moins propre, mais debloque tout de suite.
AIDE
  exit 1
fi
H_KIBANA="$(hacher "$MDP_KIBANASERVER")"

mkdir -p "$(dirname "$DEST")"
cat > "$DEST" <<EOF
---
# GENERE par scripts/utilisateurs.sh depuis .env (methode : ${METHODE}).
# Ne pas commiter, ne pas editer a la main : ecrase au prochain preparer.sh.
_meta:
  type: "internalusers"
  config_version: 2

admin:
  hash: "${H_ADMIN}"
  reserved: true
  backend_roles:
    - "admin"
  description: "Compte admin, mot de passe issu de INDEXER_PASSWORD dans .env"

kibanaserver:
  hash: "${H_KIBANA}"
  reserved: true
  description: "Compte de service du dashboard"
EOF

chmod 600 "$DEST"
echo "   ${DEST} genere via ${METHODE} (comptes : admin, kibanaserver)."
