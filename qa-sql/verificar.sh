#!/usr/bin/env bash
# Base de Vacaciones y Nómina en PostgreSQL 17 aislado, sin red, puertos ni volúmenes del anfitrión.
# up → down → up idéntico, inventario exacto y, con datos sintéticos: compuerta de nómina, procedencia,
# supervisión, conciliación, RLS por identidad, conector del libro, grupos y sensibilidad de la consulta 11.
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")/.."

shopt -s nullglob
subidas=(supabase/migrations/*.sql)
bajadas=(supabase/rollback/*.sql)
if (( ${#subidas[@]} < 1 || ${#bajadas[@]} != ${#subidas[@]} )); then
    echo 'Cada migración requiere su reversión de arnés' >&2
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

sql() { docker exec -i "$contenedor" psql -Xq -U postgres -d postgres -v ON_ERROR_STOP=1 -v VERBOSITY=terse "$@"; }
falla() { echo "FALLA: $*" >&2; exit 1; }
aplicar() {
    local archivo
    for archivo in "$@"; do
        echo "Aplicando $archivo"
        { echo "begin; set local role migrador; set local client_min_messages=warning;"; cat "$archivo"; printf '\ncommit;\n'; } \
            | sql -f - >/dev/null
    done
}
esquema() {
    # pg_dump genera una marca aleatoria por ejecución.
    docker exec "$contenedor" pg_dump -U postgres --schema-only postgres | sed '/^\\restrict /d; /^\\unrestrict /d'
}
# La compuerta de paridad la ejecuta su dueño; en Supabase ese dueño tiene BYPASSRLS.
compuerta() {
    sql -At -c 'alter role migrador bypassrls' \
        -c 'select estado_global,diff,recibos_recalculados,plantilla,claves,salarios,periodos,credito_fiscal,aprobadas,cobertura,huerfanos,bases_laborales,parametros from privado.control()' \
        -c 'alter role migrador nobypassrls'
}
sin_datos() {
    sql -f - < qa-sql/estado.sql >/dev/null
    sql -f - < qa-sql/google.sql >/dev/null
    sql -f - < qa-sql/catalogo.sql >/dev/null
    sql -f - < qa-sql/contrato_vacaciones.sql >/dev/null
    sql -f - < supabase/sql/ensayo_cierres.sql >/dev/null
    sql -f - < supabase/sql/inventario.sql >/dev/null
    sql -f - < supabase/sql/diccionario.sql >/dev/null
}

sql -f - < qa-sql/preparar.sql >/dev/null
base=$(esquema)
aplicar "${subidas[@]}"
sin_datos
resultado=$(esquema)
for ((i=${#bajadas[@]}-1; i>=0; i--)); do
    aplicar "${bajadas[i]}"
done
[[ -n $base && $base == "$(esquema)" ]] || falla 'La reversión dejó diferencias en el esquema inicial'
aplicar "${subidas[@]}"
[[ -n $resultado && $resultado == "$(esquema)" ]] || falla 'La reaplicación modificó el esquema final'
sin_datos
echo '== Base: inventario exacto, 21 tablas con PK y FORCE RLS, 9 vistas con invocador; up → down → up idéntico'

# Datos sintéticos del estado final.
sql -f - < qa-sql/datos.sql >/dev/null
[[ $(compuerta) == 'GATE OK|0.00|20|0|0|0|0|0|0|0|0|0|0' ]] || falla "Compuerta de nómina distinta: $(compuerta)"
origen=$({ printf 'select sheets,controls,wrong,orphans from (\n'; sed '$s/;$//' supabase/sql/origen.sql; printf '\n) x;\n'; } | sql -At -f -)
[[ $origen == '10|30|0|0' ]] || falla "Procedencia o catálogo distinto: $origen"
controles=$(sql -At -c 'alter role migrador bypassrls' -f - -c 'alter role migrador nobypassrls' < supabase/sql/supervision.sql)
[[ $(awk -F '|' '$2=="Conforme" && $4==0 {n++} END {print n+0}' <<< "$controles") == 7 ]] || falla "Supervisión no conforme: $controles"
conciliacion=$(sql -At -c 'alter role migrador bypassrls' -f - -c 'alter role migrador nobypassrls' < supabase/sql/conciliacion.sql)
IFS= read -r primera <<< "$conciliacion"
[[ $primera == *'|GATE OK|0.00|20|'* ]] || falla 'Conciliación no conforme'
echo '== Datos: compuerta GATE OK al centavo, procedencia 10 hojas / 30 controles, supervisión 7/7, conciliación'

sql -f - < qa-sql/rls.sql >/dev/null
echo '== RLS: empleado y supervisor histórico solo lo propio, RH global, sesión revocada y anónimo sin acceso'
sql -f - < qa-sql/carga.sql >/dev/null
echo '== Conector: rechazos sin restos, carga, repetición idempotente y decisiones posteriores conservadas'
sql -f - < qa-sql/grupos.sql >/dev/null
sql -f - < qa-sql/estado.sql >/dev/null

# La bitácora heredada pasa al grupo vigente de cada clave y conserva su inmutabilidad. Todo se revierte.
etiquetas=(supabase/migrations/*_etiquetas_vacaciones_nomina.sql)
{ cat qa-sql/etiquetas.sql; [[ ${#etiquetas[@]} -eq 0 ]] || cat "${etiquetas[@]}"; cat qa-sql/etiquetas_comprobar.sql; } | sql -f - >/dev/null
echo '== Etiquetas: bitácora heredada al grupo vigente, cobertura sin almacén e inmutabilidad intacta'

# La consulta 11 detecta un centavo, una fila repetida y una hoja ausente. Todo se revierte.
{
    printf '%s\n' 'begin; create temp view demo_comparison as'
    sed -n '/^-- 11 · /,$p' supabase/sql/controles.sql
    cat <<'SQL'
do $$
declare before_count integer;
begin
 if current_setting('listen_addresses') <> '' or to_regrole('migrador') is null then raise exception 'Isolated QA only'; end if;
 if (select count(*) from demo_comparison) <> 10 then raise exception 'Expected ten mapped sheets'; end if;
 if not exists(select from demo_comparison where hoja='tbl_Nomina_Quincenal' and resultado='Coincide') then raise exception 'Pay fixture not reconciled'; end if;
 select max(discrepancias) into before_count from demo_comparison;
 update staging.registros set dato=jsonb_set(dato,'{neto}',to_jsonb((dato->>'neto')::numeric+0.01))
 where _origen='nomina' and _fila=(select min(_fila) from staging.registros where _origen='nomina');
 if not found or (select max(discrepancias) from demo_comparison) is distinct from before_count+1 then raise exception 'Missed 0.01';end if;
 insert into staging.registros(_lote,_origen,_fila,dato)
 select _lote,_origen,100000,dato from staging.registros where _origen='empleados' limit 1;
 if not found or (select max(discrepancias) from demo_comparison) is distinct from before_count+2 then raise exception 'Missed duplicate'; end if;
 delete from public.libro_hojas where hoja='Dashboard_RH';
 if not found or (select max(discrepancias) from demo_comparison) is distinct from before_count+3 then raise exception 'Missed sheet';end if;
end $$;
rollback;
SQL
} | sql -f - >/dev/null
echo '== Consulta 11: centavo alterado, fila repetida y hoja ausente detectados; todo revertido'
echo 'OK PostgreSQL 17 · Vacaciones y Nómina · base, RLS por identidad, conector, compuerta y conciliación'
