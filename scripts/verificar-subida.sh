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
export ADMIN_EMAIL=admin@delivery.local ADMIN_PASSWORD
ADMIN_PASSWORD=$(openssl rand -hex 32)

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
for tabela in cliente restaurante produto pedido; do
    total=$(docker compose exec -T postgres psql -U delivery_user -d deliverytech -tAc "SELECT count(*) FROM $tabela")
    [ "$total" = 0 ] || falhar "tabela $tabela começou com $total registros fictícios"
done
echo "ok: banco começa vazio"

# Cadastro: ninguém de fora vira administrador
SENHA_TESTE=$(openssl rand -hex 16)
enviar() { # rota, json, [token] -> corpo e, na última linha, o código HTTP
    curl -s -w '\n%{http_code}' -H 'Content-Type: application/json' ${3:+-H "Authorization: Bearer $3"} -d "$2" "http://127.0.0.1:9090$1"
}
entrar() { enviar /api/auth/login "{\"email\":\"$1\",\"password\":\"$2\"}" | head -n 1 | jq -r '.. | .token? // empty' | head -n 1; }
usuario() { echo "{\"nome\":\"Teste\",\"email\":\"$1\",\"senha\":\"$SENHA_TESTE\",\"roles\":[\"$2\"]}"; }

resposta=$(enviar /api/auth/register "$(usuario intruso@teste.local ADMIN)")
[ "$(tail -n 1 <<< "$resposta")" = 201 ] || falhar "cadastro público não funcionou"
[ "$(head -n 1 <<< "$resposta" | jq -c .roles)" = '["CLIENTE"]' ] || falhar "cadastro público aceitou perfil de administrador"
echo "ok: cadastro público cria só cliente"

cliente=$(entrar intruso@teste.local "$SENHA_TESTE"); [ -n "$cliente" ] || falhar "cliente não conseguiu entrar"
for token in "" "$cliente"; do
    case "$(enviar /api/auth/usuarios "$(usuario outro@teste.local ADMIN)" "$token" | tail -n 1)" in
        401|403) ;; *) falhar "criação de perfil liberada para quem não é administrador" ;;
    esac
done
echo "ok: só administrador cria outros perfis"
com_token() { curl -s -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $2" "http://127.0.0.1:9090$1"; }
for rota in /api/clientes /api/relatorios/dashboard /api/cache/statistics; do
    [ "$(com_token "$rota" "$cliente")" = 403 ] || falhar "cliente comum acessa $rota"
done
echo "ok: cliente comum não vê dados administrativos"

admin=$(entrar "$ADMIN_EMAIL" "$ADMIN_PASSWORD"); [ -n "$admin" ] || falhar "primeiro administrador não conseguiu entrar"
resposta=$(enviar /api/auth/usuarios "$(usuario loja@teste.local RESTAURANTE)" "$admin")
[ "$(tail -n 1 <<< "$resposta")" = 201 ] || falhar "administrador não conseguiu criar restaurante"
[ "$(com_token /api/clientes "$admin")" = 200 ] || falhar "administrador não acessa /api/clientes"
echo "ok: primeiro administrador funciona"
