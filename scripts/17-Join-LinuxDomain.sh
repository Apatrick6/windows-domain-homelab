#!/usr/bin/env bash
# 17-Join-LinuxDomain.sh
# Joins LNX01 (Ubuntu Server) to the lab.local Active Directory domain with realmd + SSSD.
# Run on LNX01 as a sudo user. Prompts for the domain admin password; nothing is stored.
# Lab only (fictional LabCorp). Review before running.
set -euo pipefail

DOMAIN="lab.local"
REALM="LAB.LOCAL"
DC_IP="192.168.50.10"
HOSTNAME_FQDN="lnx01.lab.local"
OU="OU=Servers,OU=LabCorp,DC=lab,DC=local"
JOIN_USER="Administrator"

echo "== 1. Hostname"
sudo hostnamectl set-hostname "$HOSTNAME_FQDN"

echo "== 2. DNS must point at DC01 (edit netplan if this check fails)"
resolvectl status | grep -q "$DC_IP" || { echo "DNS is not $DC_IP. Set nameservers: [$DC_IP] and search: [$DOMAIN] in /etc/netplan/*.yaml, run 'sudo netplan apply', then rerun."; exit 1; }

echo "== 3. Packages"
sudo apt-get update
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y realmd sssd sssd-tools adcli \
  samba-common-bin oddjob oddjob-mkhomedir packagekit krb5-user chrony libnss-sss libpam-sss

echo "== 4. Time sync (Kerberos fails if clock skew > 5 minutes)"
sudo systemctl enable --now chrony
chronyc tracking | head -3

echo "== 5. Discover the domain"
realm discover "$DOMAIN"

echo "== 6. Join (enter the $JOIN_USER password when prompted)"
sudo realm join --verbose --user="$JOIN_USER" --computer-ou="$OU" "$DOMAIN"

echo "== 7. Home directories and short names"
sudo pam-auth-update --enable mkhomedir
sudo sed -i 's/^use_fully_qualified_names = True/use_fully_qualified_names = False/' /etc/sssd/sssd.conf
sudo systemctl restart sssd

echo "== 8. Verify"
realm list
id "amorgan@$DOMAIN" || id amorgan
echo "Done. Confirm LNX01 appears in OU=Servers on DC01 (Get-ADComputer LNX01)."
