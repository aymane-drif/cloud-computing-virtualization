#!/bin/bash
# Generation des certificats de la pile, sans l'image wazuh-certs-generator.
#
# POURQUOI NE PAS UTILISER L'IMAGE OFFICIELLE
# wazuh-certs-generator:0.0.2 ne contient pas l'outil de generation : son
# point d'entree le telecharge depuis un bucket Wazuh au moment de l'execution.
# Quand ce bucket ne repond pas, ou que la version demandee n'y est plus,
# l'image echoue avec "The tool to create the certificates does not exist in
# any bucket" et la pile entiere est bloquee. Dependre du reseau pour fabriquer
# des cles locales est une mauvaise idee : openssl fait le travail hors ligne.
#
# LES DEUX CONTRAINTES A NE PAS RATER
# 1. Les DN doivent correspondre EXACTEMENT a config/wazuh/indexer/opensearch.yml
#    (admin_dn et nodes_dn). Un DN qui ne correspond pas et l'indexeur refuse
#    le certificat admin sans message clair.
#    OpenSearch compare au format RFC2253, qui affiche le DN dans l'ordre
#    inverse de l'option -subj d'openssl. D'ou l'ordre /C=.../CN=... ci-dessous.
# 2. Les cles doivent etre en PKCS#8 non chiffre (en-tete BEGIN PRIVATE KEY).
#    Le plugin security ne lit pas le PKCS#1 traditionnel (BEGIN RSA PRIVATE
#    KEY). openssl genpkey produit du PKCS#8, openssl genrsa non.
set -eu
cd "$(dirname "$0")/.."

DEST="config/wazuh_indexer_ssl_certs"
SUJET_BASE="/C=US/L=California/O=Wazuh/OU=Wazuh"
JOURS=3650

mkdir -p "$DEST"
cd "$DEST"

echo "== Autorite de certification =="
if [ -f root-ca.pem ]; then
  echo "   root-ca.pem existe deja, on garde tout en place."
  exit 0
fi

openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out root-ca.key 2>/dev/null
openssl req -x509 -new -nodes -key root-ca.key -sha256 -days "$JOURS" \
  -subj "${SUJET_BASE}/CN=root-ca" -out root-ca.pem 2>/dev/null
echo "   root-ca.pem"

# emettre <nom> <san...>
emettre() {
  local nom="$1"; shift
  local san=""
  for s in "$@"; do
    case "$s" in
      [0-9]*.[0-9]*.[0-9]*.[0-9]*) san="${san}IP:${s}," ;;
      *) san="${san}DNS:${s}," ;;
    esac
  done
  san="${san%,}"

  openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 \
    -out "${nom}-key.pem" 2>/dev/null

  # serverAuth ET clientAuth : les noeuds de la pile sont tour a tour serveur
  # et client les uns des autres (filebeat vers l'indexeur, par exemple).
  openssl req -new -key "${nom}-key.pem" \
    -subj "${SUJET_BASE}/CN=${nom}" -out "${nom}.csr" 2>/dev/null

  openssl x509 -req -in "${nom}.csr" -CA root-ca.pem -CAkey root-ca.key \
    -CAcreateserial -out "${nom}.pem" -days "$JOURS" -sha256 \
    -extfile <(printf 'basicConstraints=CA:FALSE\nkeyUsage=digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth,clientAuth\nsubjectAltName=%s\n' "$san") \
    2>/dev/null

  rm -f "${nom}.csr" 2>/dev/null || true
  echo "   ${nom}.pem + ${nom}-key.pem   (SAN: ${san})"
}

echo "== Certificats de noeuds =="
emettre wazuh-indexer   wazuh-indexer   localhost 127.0.0.1
emettre wazuh-manager   wazuh-manager   localhost 127.0.0.1
emettre wazuh-dashboard wazuh-dashboard localhost 127.0.0.1

echo "== Certificat admin (client uniquement, DN impose par opensearch.yml) =="
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out admin-key.pem 2>/dev/null
openssl req -new -key admin-key.pem -subj "${SUJET_BASE}/CN=admin" -out admin.csr 2>/dev/null
openssl x509 -req -in admin.csr -CA root-ca.pem -CAkey root-ca.key -CAcreateserial \
  -out admin.pem -days "$JOURS" -sha256 \
  -extfile <(printf 'basicConstraints=CA:FALSE\nkeyUsage=digitalSignature,keyEncipherment\nextendedKeyUsage=clientAuth\n') \
  2>/dev/null
rm -f admin.csr 2>/dev/null || true
echo "   admin.pem + admin-key.pem"

# Le gestionnaire monte sa propre copie de la CA sous un autre nom.
cp root-ca.pem root-ca-manager.pem
echo "   root-ca-manager.pem"

# 644 et non 600 : l'indexeur, le gestionnaire et le dashboard tournent en
# utilisateur non root dans leurs conteneurs et lisent ces fichiers a travers
# un montage bind. En 600 ils recoivent "permission denied" au demarrage.
# Acceptable sur un poste de developpement, a resserrer en production.
chmod 644 ./*.pem ./*.key 2>/dev/null || true

echo
echo "== Verification =="
for f in root-ca.pem wazuh-indexer.pem wazuh-manager.pem wazuh-dashboard.pem admin.pem; do
  printf '   %-24s %s\n' "$f" "$(openssl x509 -in "$f" -noout -subject 2>/dev/null | sed 's/^subject=//')"
done
echo
echo "   DN admin au format RFC2253 (doit correspondre a admin_dn) :"
echo "     $(openssl x509 -in admin.pem -noout -subject -nameopt RFC2253 | sed 's/^subject=//')"
echo "   DN indexeur au format RFC2253 (doit correspondre a nodes_dn) :"
echo "     $(openssl x509 -in wazuh-indexer.pem -noout -subject -nameopt RFC2253 | sed 's/^subject=//')"
echo
echo "   format des cles (doit etre PRIVATE KEY, pas RSA PRIVATE KEY) :"
head -1 wazuh-indexer-key.pem admin-key.pem | grep -E 'BEGIN|=='
