#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")/.."

shopt -s nullglob
subidas=(supabase/migrations/*.sql)
bajadas=(supabase/rollback/*.sql)
if (( ${#subidas[@]} < 7 || ${#bajadas[@]} != ${#subidas[@]} )); then
    echo 'Se requieren las siete migraciones base con sus reversiones' >&2
    exit 1
fi
for i in "${!subidas[@]}"; do
    archivo=${subidas[i]##*/}
    [[ ${bajadas[i]} == "supabase/rollback/${archivo%.sql}.down.sql" ]] || {
        echo "Falta la reversión de $archivo" >&2
        exit 1
    }
done

# PostgreSQL 17 oficial. Solo socket interno, sin puertos ni volúmenes del anfitrión.
imagen=postgres:17@sha256:1b1eb5b6a5814539681da4115da7c68dba070af277f94e0a771b05d3b2ff4b3a
contenedor=$(docker run -d --rm --network none --tmpfs /var/lib/postgresql/data \
    -e POSTGRES_HOST_AUTH_METHOD=trust "$imagen" -c listen_addresses='')
trap 'docker rm -f "$contenedor" >/dev/null' EXIT
trap 'exit 1' HUP INT TERM PIPE

# Evita el servidor transitorio que arranca durante initdb.
for ((i=0; ; i++)); do
    if docker exec "$contenedor" sh -c \
        'test "$(cat /proc/1/comm)" = postgres && pg_isready -q -U postgres'; then
        break
    fi
    if (( i >= 45 )); then
        echo 'PostgreSQL no arrancó dentro del plazo' >&2
        exit 1
    fi
    sleep 1
done

sql() {
    docker exec -i "$contenedor" psql -Xq -U postgres -d postgres \
        -v ON_ERROR_STOP=1 -v VERBOSITY=terse -f - >/dev/null
}

aplicar() {
    local archivo
    for archivo in "$@"; do
        echo "Aplicando $archivo"
        {
            echo "begin; set local role migrador; set local client_min_messages=warning;"
            cat "$archivo"
            printf '\ncommit;\n'
        } | sql
    done
}

esquema() {
    # pg_dump genera una marca aleatoria por ejecución.
    docker exec "$contenedor" pg_dump -U postgres --schema-only postgres |
        sed '/^\\restrict /d; /^\\unrestrict /d'
}

sql < qa-sql/preparar.sql
base=$(esquema)
aplicar "${subidas[@]}"
sql < qa-sql/comprobar.sql
sql < qa-sql/google.sql
sql < qa-sql/operacion.sql
sql < qa-sql/catalogo.sql
sql < qa-sql/revision.sql
sql < qa-sql/mandril.sql
sql < qa-sql/calendario.sql
sql < qa-sql/ensayo_cierres.sql
sql < supabase/sql/ensayo_cierres.sql
sql < supabase/sql/inventario.sql
sql < supabase/sql/diccionario.sql
sql < supabase/sql/supervision.sql
resultado=$(esquema)
for ((i=${#bajadas[@]}-1; i>=0; i--)); do
    aplicar "${bajadas[i]}"
done
revertido=$(esquema)
if [[ -z $base || $base != "$revertido" ]]; then
    echo 'La reversión dejó diferencias en el esquema inicial' >&2
    exit 1
fi
aplicar "${subidas[@]}"
repetido=$(esquema)
if [[ -z $resultado || $resultado != "$repetido" ]]; then
    echo 'La reaplicación modificó el esquema final' >&2
    exit 1
fi
sql < qa-sql/comprobar.sql
sql < qa-sql/google.sql
sql < qa-sql/operacion.sql
sql < qa-sql/catalogo.sql
sql < qa-sql/revision.sql
sql < qa-sql/mandril.sql
sql < qa-sql/calendario.sql
sql < qa-sql/ensayo_cierres.sql
sql < supabase/sql/ensayo_cierres.sql
sql < supabase/sql/inventario.sql
sql < supabase/sql/diccionario.sql
sql < supabase/sql/supervision.sql
echo 'OK PostgreSQL 17 · 26 tablas con PK y RLS forzada · 10 vistas · sesión Google, permisos y saldo 10 → 10 → 8 · reversión y reaplicación'
