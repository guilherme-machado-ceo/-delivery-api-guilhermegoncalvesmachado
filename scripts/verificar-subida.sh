#!/bin/bash
# Sobe API, PostgreSQL e Redis com senhas descartáveis, confere e apaga tudo.
# Feito para a CI: apaga os volumes do projeto ao terminar.
set -euo pipefail
cd "$(dirname "$0")/.."
[ "${CI:-}" = true ] || { echo "Este script apaga os volumes do banco; rode só na CI." >&2; exit 1; }

export DB_PASSWORD JWT_SECRET GF_SECURITY_ADMIN_PASSWORD
DB_PASSWORD=$(openssl rand -hex 32)
JWT_SECRET=$(openssl rand -hex 32)
GF_SECURITY_ADMIN_PASSWORD=$(openssl rand -hex 32)

encerrar() {
    resultado=$?
    if [ "$resultado" -ne 0 ]; then docker compose ps -a; docker compose logs --tail=80; fi
    docker compose down -v > /dev/null 2>&1 || true
    exit "$resultado"
}
trap encerrar EXIT
falhar() { echo "FALHOU: $1" >&2; exit 1; }
codigo() { curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:9090$1"; }

docker compose up -d --build --wait --wait-timeout 240 postgres redis delivery-api

[ "$(codigo /actuator/health)" = 200 ] || falhar "a API não está saudável"
echo "ok: API no ar"
case "$(codigo /api/pedidos)" in 401|403) ;; *) falhar "pedidos acessíveis sem login" ;; esac
echo "ok: rota protegida exige login"
[ "$(docker compose exec -T delivery-api id -u)" != 0 ] || falhar "a API roda como root"
echo "ok: API sem root"
for porta in 5432 6379; do
    if timeout 2 bash -c "</dev/tcp/127.0.0.1/$porta" 2> /dev/null; then falhar "porta $porta aberta"; fi
done
echo "ok: banco e cache fechados"
for tabela in usuario cliente restaurante produto pedido; do
    total=$(docker compose exec -T postgres psql -U delivery_user -d deliverytech -tAc "SELECT count(*) FROM $tabela")
    [ "$total" = 0 ] || falhar "tabela $tabela começou com $total registros fictícios"
done
echo "ok: banco começa vazio"
