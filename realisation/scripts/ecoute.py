"""Ecoute le port 1514 (agents -> gestionnaire) et cherche du texte en clair.

Lance dans l'espace reseau du gestionnaire par scripts/campagne.sh, preuve 23.
Usage : python3 ecoute.py <secondes>
"""
import socket
import struct
import sys
import time

MARQUEURS = (b"sshd", b"Failed password", b"operateur", b"auth.log")
duree = int(sys.argv[1]) if len(sys.argv) > 1 else 20

s = socket.socket(socket.AF_PACKET, socket.SOCK_RAW, socket.ntohs(0x0003))
s.settimeout(1)
paquets = octets = 0
trouves = dict.fromkeys(MARQUEURS, 0)
fin = time.time() + duree
while time.time() < fin:
    try:
        trame = s.recv(65535)
    except socket.timeout:
        continue
    if len(trame) < 34 or trame[12:14] != b"\x08\x00" or trame[23] != 6:
        continue
    ip = (trame[14] & 0x0F) * 4
    tcp = 14 + ip
    sport, dport = struct.unpack("!HH", trame[tcp:tcp + 4])
    if 1514 not in (sport, dport):
        continue
    charge = trame[tcp + (trame[tcp + 12] >> 4) * 4:]
    if not charge:
        continue
    paquets += 1
    octets += len(charge)
    for m in MARQUEURS:
        trouves[m] += charge.count(m)

print(f"paquets TCP 1514 avec charge utile : {paquets} ({octets} octets)")
for m, n in trouves.items():
    print(f"  '{m.decode()}' en clair : {n}")
