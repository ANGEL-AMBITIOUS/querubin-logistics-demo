-- Control para SQL Editor. No devuelve importes ni datos personales.
select left(m.workbook_sha256,12) as version, m.fecha as actualizado,
       m.empleados, m.areas, m.solicitudes, m.certificados, m.nomina as recibos,
       case when m.workbook_sha256='018e99a38d65e1e36bb24b18c1b1b10b30b6e367ed11a19dd81a39c5c86ead0e'
                 and (select count(*)=1 from public.meta_carga)
                 and (select count(*)=56 and bool_and(_lote=m.lote) from staging.registros)
                 and (select count(*)=33 and bool_and(libro_sha256=m.lote and resultado=0)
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
