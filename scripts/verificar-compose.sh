#!/bin/bash
# Confere se o Compose exige os segredos e não expõe portas internas.
# Não sobe containers. Uso: bash scripts/verificar-compose.sh
set -euo pipefail
cd "$(dirname "$0")/.."

SEGREDOS=(DB_PASSWORD JWT_SECRET GF_SECURITY_ADMIN_PASSWORD)
falhar() { echo "FALHOU: $1" >&2; exit 1; }
config() { env "$@" docker compose --env-file /dev/null "${ARQUIVOS[@]}" config --format json; }

for modo in prod dev; do
    ARQUIVOS=(-f docker-compose.yml)
    [ "$modo" = dev ] && ARQUIVOS+=(-f docker-compose.dev.yml)

    # Com os três segredos, a configuração é válida
    todos=(); for s in "${SEGREDOS[@]}"; do todos+=("$s=valor-de-teste"); done
    json=$(config "${todos[@]}") || falhar "$modo: configuração inválida"

    # Sem qualquer um deles, o Compose se recusa a subir
    for falta in "${SEGREDOS[@]}"; do
        parcial=(-u "$falta"); for s in "${SEGREDOS[@]}"; do [ "$s" = "$falta" ] || parcial+=("$s=valor-de-teste"); done
        if config "${parcial[@]}" > /dev/null 2>&1; then falhar "$modo: subiu sem $falta"; fi
    done

    # Só a API e o Nginx podem aceitar conexões de fora da máquina
    abertas=$(jq -r '.services | to_entries[] | select(.key != "delivery-api" and .key != "nginx")
        | .key as $s | .value.ports[]? | select(.host_ip != "127.0.0.1") | "\($s):\(.published)"' <<< "$json")
    [ -z "$abertas" ] || falhar "$modo: porta interna aberta: $abertas"
    depuracao=$(jq -r '.services["delivery-api"].ports[] | select(.target == 5005 and .host_ip != "127.0.0.1") | .published' <<< "$json")
    [ -z "$depuracao" ] || falhar "$modo: porta de depuração aberta"
    echo "ok: $modo"
done

# A aplicação não pode ter senha padrão no código
if grep -nE '\$\{(JWT_SECRET|DB_PASSWORD):' src/main/resources/application-docker.properties; then
    falhar "segredo com valor padrão em application-docker.properties"
fi
echo "ok: aplicação sem segredos padrão"
