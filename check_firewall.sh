#!/usr/bin/env bash
set -u

PORT="${1:-}"
TARGET_IP="${2:-}"

echo "=== 1. Processos e sockets do OBS / Teleport ==="
if command -v ss >/dev/null 2>&1; then
  ss -tulnp | grep -iE 'obs|teleport' || echo "Nenhum socket explicitamente associado ao processo obs encontrado."
  if [[ -n "$PORT" ]]; then
    echo "--- Sockets na porta $PORT ---"
    ss -tulnp "sport = :$PORT or dport = :$PORT" 2>/dev/null || ss -tulnp | grep -E "[:.]$PORT\b"
  fi
else
  echo "Comando 'ss' não encontrado (instale iproute2)."
fi

echo ""
echo "=== 2. Firewall local ==="
if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -qi "status: active"; then
  echo "[UFW ativo]"
  ufw status numbered
elif systemctl is-active --quiet firewalld 2>/dev/null; then
  echo "[firewalld ativo]"
  firewall-cmd --list-all 2>/dev/null || true
elif command -v nft >/dev/null 2>&1 && nft list ruleset 2>/dev/null | grep -q "hook input"; then
  echo "[nftables com regras de entrada detectadas]"
  if [[ -n "$PORT" ]]; then
    nft list ruleset | grep -E "table |chain |dport $PORT|sport $PORT|policy " || true
  fi
else
  echo "Nenhum firewall de alto nível ativo detectado (verifique iptables/nftables manualmente se necessário)."
fi

echo ""
echo "=== 3. Teste de conectividade na porta ==="
if [[ -n "$PORT" ]]; then
  # Teste TCP local (bind/conexão)
  if command -v nc >/dev/null 2>&1; then
    if nc -z -w 2 127.0.0.1 "$PORT" 2>/dev/null; then
      echo "TCP 127.0.0.1:$PORT -> acessível localmente."
    else
      echo "TCP 127.0.0.1:$PORT -> sem resposta TCP (pode estar fechado, em UDP ou bloqueado)."
    fi
  elif timeout 2 bash -c "</dev/tcp/127.0.0.1/$PORT" 2>/dev/null; then
    echo "TCP 127.0.0.1:$PORT -> acessível localmente."
  else
    echo "TCP 127.0.0.1:$PORT -> sem resposta TCP."
  fi

  # Teste opcional contra outro IP da LAN (transmissor ou receptor)
  if [[ -n "$TARGET_IP" ]]; then
    if command -v nc >/dev/null 2>&1; then
      nc -zv -w 2 "$TARGET_IP" "$PORT" 2>&1 || true
    else
      timeout 2 bash -c "</dev/tcp/$TARGET_IP/$PORT" 2>/dev/null \
        && echo "TCP $TARGET_IP:$PORT -> aberto" \
        || echo "TCP $TARGET_IP:$PORT -> bloqueado ou fechado"
    fi
  fi
else
  echo "Dica: passe a porta como 1º argumento (ex.: ./check-obs-teleport.sh 49400 192.168.1.50)."
fi

