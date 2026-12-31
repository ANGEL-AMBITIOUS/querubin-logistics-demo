-- Control de la simulación del 18 dic 2026. No sustituye el recálculo del libro.
with pruebas(control,ok,accion) as (values
 ('Origen', (select count(*)=1 and bool_and(workbook_sha256='e915dbc6acb93eb997d17c65e239937a3586d977e1d03ce73838abb86d616a1f') from public.meta_carga),'Verificar el maestro antes de publicar'),
 ('Carga', (select count(*)=1 and bool_and((select count(*)=l.empleados+l.nomina+l.solicitudes
      and count(*) filter(where _origen='empleados')=l.empleados
      and count(*) filter(where _origen='nomina')=l.nomina
      and count(*) filter(where _origen='solicitudes')=l.solicitudes
      and bool_and(_lote=l.lote) from staging.registros)) from public.meta_carga l)
      and not exists(select from staging.rechazos),'Revisar rechazos y claves del lote'),
 ('Libro', (select count(*)=10 from public.libro_hojas) and (select count(*)=30 and bool_and(resultado=0 and libro_sha256=(select min(workbook_sha256) from public.meta_carga)) from public.controles_excel),'Reconciliar las hojas y los controles con la huella'),
 ('Padrón', (select count(*)=10 from public.tbl_empleados),'Cotejar las claves de la plantilla y los recibos'),
 ('Origen INFONAVIT', to_regclass('privado.rh_creditos') is not null and to_regclass('privado.rh_pagos') is not null,'Comprobar avisos, vigencias, comprobantes y retenciones; no inferir saldos'),
 ('Nómina', (select count(*)=1 and bool_and(estado_global='GATE OK' and diff::numeric=0 and recibos_recalculados=20) from public.v_auditoria_control),'Suspender el cierre y revisar la consulta 01'),
 ('Seguridad', (select count(*)=21 and bool_and(relrowsecurity and relforcerowsecurity and not has_table_privilege('anon',oid,'INSERT,UPDATE,DELETE') and not has_table_privilege('authenticated',oid,'INSERT,UPDATE,DELETE')) from pg_class where relnamespace in ('public'::regnamespace,'privado'::regnamespace,'staging'::regnamespace) and relkind='r'),'Revisar RLS y permisos en la consulta 05')
)
select control,case when ok then 'Conforme' else 'Revisar' end estado,
 case when ok then 'Sin intervención' else accion end respuesta,
 count(*) filter(where ok is not true) over () as fallos
from pruebas order by ok is true,control;
