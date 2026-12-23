#!/usr/bin/env bash
set -u

PORT="${1:-5010}"
DISCOVERY_PORT="${2:-9999}"
AUTO_YES=0
PERMANENT=0

for arg in "$@"; do
  case "$arg" in
    --yes|-y) AUTO_YES=1 ;;
    --permanent) PERMANENT=1 ;;
  esac
done

if [[ "$EUID" -ne 0 ]]; then
  echo "Execute como root: sudo $0 [porta] [porta_descoberta] [--yes] [--permanent]"
  exit 1
fi

echo "=== 1. Identidade e sockets do OBS / Teleport ==="
ip -br addr
pgrep -af -i 'obs' || echo "OBS nao esta em execucao."
ss -tulnp | grep -iE "obs|teleport|:${PORT}\b|:${DISCOVERY_PORT}\b" || true

echo ""
echo "=== 2. Deteccao de firewalls ==="
FIREWALL_FOUND=""

if command -v firewall-cmd >/dev/null 2>&1 && systemctl is-active --quiet firewalld 2>/dev/null; then
  FIREWALL_FOUND="firewalld"
  echo "Ativo: firewalld"
  firewall-cmd --list-all 2>&1 || true
fi

if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -qi "status: active"; then
  FIREWALL_FOUND="${FIREWALL_FOUND:+$FIREWALL_FOUND,}ufw"
  echo "Ativo: ufw"
  ufw status verbose 2>&1 || true
fi

if command -v nft >/dev/null 2>&1 && systemctl is-active --quiet nftables 2>/dev/null; then
  FIREWALL_FOUND="${FIREWALL_FOUND:+$FIREWALL_FOUND,}nftables"
  echo "Ativo: nftables (servico)"
fi

echo "--- Regras brutas nftables / iptables ---"
if command -v nft >/dev/null 2>&1; then
  nft list ruleset 2>&1 | sed -n '1,80p' || true
fi
if command -v iptables-save >/dev/null 2>&1; then
  iptables-save 2>&1 | grep -E '^-A|^-P|DROP|REJECT' || true
fi

if [[ -z "$FIREWALL_FOUND" ]]; then
  echo "Nenhum firewall gerenciado ativo foi detectado."
  exit 0
fi

echo ""
echo "=== 3. Confirmacao para desativar ($FIREWALL_FOUND) ==="
if [[ "$AUTO_YES" -ne 1 ]]; then
  read -r -p "Deseja desativar [$FIREWALL_FOUND] agora? (s/N): " resp
  case "$resp" in
    s|S|sim|SIM) ;;
    *) echo "Operacao cancelada pelo usuario."; exit 0 ;;
  esac
fi

echo ""
echo "=== 4. Desativacao ==="
IFS=',' read -ra FW_LIST <<< "$FIREWALL_FOUND"
for fw in "${FW_LIST[@]}"; do
  case "$fw" in
    firewalld)
      if [[ "$PERMANENT" -eq 1 ]]; then
        systemctl disable --now firewalld
      else
        systemctl stop firewalld
      fi
      echo "firewalld active: $(systemctl is-active firewalld 2>&1 || true)"
      ;;
    ufw)
      ufw disable
      echo "ufw status: $(ufw status 2>&1 || true)"
      ;;
    nftables)
      if [[ "$PERMANENT" -eq 1 ]]; then
        systemctl disable --now nftables
      else
        systemctl stop nftables
      fi
      echo "nftables active: $(systemctl is-active nftables 2>&1 || true)"
      ;;
  esac
done

