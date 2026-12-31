-- Control para SQL Editor. No devuelve importes individuales ni datos personales.
select left(m.workbook_sha256,12) as version, m.fecha as actualizado,
       m.empleados, m.areas, m.solicitudes, m.nomina as recibos,
       case when m.workbook_sha256='e915dbc6acb93eb997d17c65e239937a3586d977e1d03ce73838abb86d616a1f'
                 and (select count(*)=1 from public.meta_carga)
                 and (select count(*)=m.empleados+m.nomina+m.solicitudes
                             and count(*) filter(where _origen='empleados')=m.empleados
                             and count(*) filter(where _origen='nomina')=m.nomina
                             and count(*) filter(where _origen='solicitudes')=m.solicitudes
                             and bool_and(_lote=m.lote) from staging.registros)
                 and (select count(*)=30
                             and bool_and(libro_sha256=m.workbook_sha256 and resultado=0)
                      from public.controles_excel)
                 and not exists (select from staging.rechazos)
            then a.estado_global else 'REVISAR ORIGEN' end as estado_global,
       a.diff as diferencia_mxn, a.recibos_recalculados,
       a.huerfanos, a.periodos, a.aprobadas as inconsistencias_vacaciones,
       a.cobertura as dias_sin_cobertura,
       (select count(*) from privado.rh_pagos) as comprobantes,
       (select count(*) from staging.rechazos) as rechazos
from public.meta_carga m cross join public.v_auditoria_control a;
select n.nspname as esquema, c.relname as tabla,
       c.relrowsecurity as rls, c.relforcerowsecurity as forzada,
       obj_description(c.oid,'pg_class') as descripcion
from pg_class c join pg_namespace n on n.oid=c.relnamespace
where n.nspname in ('public','privado','staging') and c.relkind='r'
order by esquema, tabla;
