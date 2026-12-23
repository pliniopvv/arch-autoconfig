#!/usr/bin/env bash
set -euo pipefail

usage() {
  echo "Uso: $0 <porta> [tcp|udp|both] [subrede_opcional]"
  echo "Exemplo: $0 49400 both 192.168.1.0/24"
  exit 1
}

PORT="${1:-}"
PROTO="${2:-both}"
SUBNET="${3:-}"

[[ "$PORT" =~ ^[0-9]+$ ]] || usage
(( PORT >= 1 && PORT <= 65535 )) || { echo "Porta inválida: $PORT"; exit 1; }

case "$PROTO" in
  tcp|udp|both) ;;
  *) echo "Protocolo inválido: $PROTO (use tcp, udp ou both)"; exit 1 ;;
esac

if [[ "$EUID" -ne 0 ]]; then
  echo "Execute com sudo: sudo $0 $PORT $PROTO ${SUBNET:-}"
  exit 1
fi

apply_ufw() {
  echo "[UFW] Liberando porta $PORT ($PROTO)..."
  if [[ -n "$SUBNET" ]]; then
    if [[ "$PROTO" == "both" ]]; then
      ufw allow from "$SUBNET" to any port "$PORT" proto tcp
      ufw allow from "$SUBNET" to any port "$PORT" proto udp
    else
      ufw allow from "$SUBNET" to any port "$PORT" proto "$PROTO"
    fi
  else
    if [[ "$PROTO" == "both" ]]; then
      ufw allow "$PORT/tcp"
      ufw allow "$PORT/udp"
    else
      ufw allow "$PORT/$PROTO"
    fi
  fi
  ufw status | grep -E "\b$PORT\b" || true
}

apply_firewalld() {
  echo "[firewalld] Liberando porta $PORT ($PROTO) na zona ativa..."
  if [[ "$PROTO" == "both" ]]; then
    firewall-cmd --permanent --add-port="${PORT}/tcp"
    firewall-cmd --permanent --add-port="${PORT}/udp"
  else
    firewall-cmd --permanent --add-port="${PORT}/${PROTO}"
  fi
  firewall-cmd --reload
  firewall-cmd --list-ports
}

apply_nftables() {
  echo "[nftables] Tentando adicionar regra na tabela 'inet filter' (chain input)..."
  if ! nft list table inet filter >/dev/null 2>&1; then
    echo "Tabela 'inet filter' não encontrada. Ajuste manualmente seu /etc/nftables.conf."
    exit 1
  fi

  local src_match=""
  [[ -n "$SUBNET" ]] && src_match="ip saddr $SUBNET "

  if [[ "$PROTO" == "tcp" || "$PROTO" == "both" ]]; then
    nft add rule inet filter input ${src_match}tcp dport "$PORT" ct state new accept
  fi
  if [[ "$PROTO" == "udp" || "$PROTO" == "both" ]]; then
    nft add rule inet filter input ${src_match}udp dport "$PORT" ct state new accept
  fi

  echo "Dica: para persistir no boot, adicione a regra ao /etc/nftables.conf e habilite nftables.service."
  nft list chain inet filter input | grep -E "$PORT" || true
}

if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -qi "status: active"; then
  apply_ufw
elif systemctl is-active --quiet firewalld 2>/dev/null; then
  apply_firewalld
elif command -v nft >/dev/null 2>&1 && nft list ruleset 2>/dev/null | grep -q "hook input"; then
  apply_nftables
else
  echo "Nenhum firewall gerenciado (ufw, firewalld ou nftables ativo com hook input) foi detectado."
  echo "Se você não usa firewall de host, a porta local não está bloqueada pelo Arch (verifique o roteador/rede)."
  exit 1
fi

