-- 01 · Nómina y diferencia por quincena
-- Querubín Logistics · Control de quincenas de simulación. Los vales se entregan aparte.
select periodo_id, count(*) as recibos,
 sum(sueldo) sueldo, sum(aguinaldo) aguinaldo, sum(prima) prima,
 sum(isr) isr, sum(imss) imss, sum(neto) neto, sum(vales) vales_aparte,
 sum(abs(sueldo+aguinaldo+prima-isr-imss-neto)) diferencia_absoluta
from public.tbl_nomina_quincenal
group by periodo_id order by periodo_id;

-- 02 · Mapa de hojas de Vacaciones y Nómina
select orden,hoja,funcion,objeto_sql,
 case when to_regclass(objeto_sql) is not null and destino in ('nomina','vacaciones')
 then 'Disponible' else 'Revisar' end as verificacion,
 '/?vista='||destino as portal
from public.libro_hojas order by orden;

-- 03 · Auditoría de Excel y controles
select orden, nombre, clasificacion, resultado as desviacion, unidad, referencia,
  left(libro_sha256,12) as libro
from public.controles_excel order by orden;

-- 04 · Padrón, grupos y salarios de nómina
select count(*) as personas, count(distinct e.emp_id) as claves_unicas,
 count(*) filter(where g.area is null or nullif(btrim(e.alias),'') is null or e.ingreso is null
   or (e.sd>0 and e.sbc>0) is not true) as incompletas,
 count(*) filter(where exists(select from public.tbl_nomina_quincenal n where n.emp_id=e.emp_id
    and (n.area,n.sd,n.sbc) is distinct from (e.area,e.sd,e.sbc))) as diferencias_de_salario,
 count(*) filter(where (select count(distinct periodo_id) from public.tbl_nomina_quincenal n
   where n.emp_id=e.emp_id)<>2) as faltan_periodos
from public.tbl_empleados e left join public.areas_cobertura g using(area);

-- 05 · Seguridad por fila y permisos directos
select count(*) as tablas, count(*) filter(where c.relrowsecurity) as rls_activada,
 count(*) filter(where c.relforcerowsecurity) as rls_forzada,
 count(*) filter(where not exists(select 1 from pg_policy p where p.polrelid=c.oid)) as sin_politicas,
 count(*) filter(where has_any_column_privilege('anon',c.oid,'SELECT,INSERT,UPDATE')) as con_acceso_anonimo,
 count(*) filter(where has_any_column_privilege('authenticated',c.oid,'INSERT,UPDATE') or has_table_privilege('authenticated',c.oid,'DELETE,TRUNCATE')) as escritura_directa
from pg_class c join pg_namespace n on n.oid=c.relnamespace
where n.nspname in ('public','privado','staging') and c.relkind in ('r','p');

-- 06 · Vacaciones, saldos y mínimos de cobertura
select a.area, a.minimo_presentes, s.plantilla, s.derecho, s.aprobados, s.saldo,
 coalesce(v.pendientes,0) pendientes, coalesce(v.rechazadas,0) rechazadas,
 s.derecho - s.aprobados - s.saldo as diferencia_dias
from public.areas_cobertura a
left join (select area,count(*) plantilla,sum(derecho) derecho,sum(aprobados) aprobados,sum(saldo) saldo
 from public.saldos group by area) s using(area)
left join (select area,count(*) filter(where estado='Pendiente') pendientes,
 count(*) filter(where estado='Rechazada') rechazadas from public.tbl_solicitudes_vac group by area) v using(area)
order by a.area;

-- 07 · Solicitudes de vacaciones y trazabilidad
with estados(estado) as (values ('Aprobada'),('Pendiente'),('Rechazada')),
 activas as (select sol_id,estado,dias from public.tbl_solicitudes_vac)
select e.estado, count(s.sol_id) as folios, sum(count(s.sol_id)) over() as total,
 count(s.sol_id) filter(where s.dias is null or s.dias<=0 or not exists(
   select from public.tbl_auditoria a where a.sol_id=s.sol_id and a.nuevo->>'estado'=s.estado
 )) as sin_respaldo
from estados e full join activas s using(estado) group by e.estado order by e.estado;

-- 08 · Pagos, vacaciones y créditos documentados
select 'Pagos_RH' as hoja,count(*) as folios_documentados from privado.rh_pagos
union all select 'Vacaciones_RH',count(*) from privado.rh_vacaciones
union all select 'Creditos_RH',count(*) from privado.rh_creditos order by hoja;

-- 09 · Parámetros de nómina y vacaciones
select origen,clave,concepto,case when num_nonnulls(valor,fecha,texto)=1
 then coalesce(valor::text,fecha::text,texto) end as dato,fuente
from public.parametros_ley order by origen,clave;

-- 10 · Conciliación del maestro y trazabilidad
select left(m.workbook_sha256,12) as excel, m.fecha as corte,
 (select count(*) from public.libro_hojas) as hojas,
 (select count(*) from public.controles_excel) as controles,
 (select count(*) from public.controles_excel where resultado is distinct from 0
    or libro_sha256 is distinct from m.workbook_sha256) as desviaciones_excel,
 (select count(*) from public.tbl_empleados) as empleados,
 (select count(*) from public.tbl_nomina_quincenal) as recibos,
 (select count(*) from public.tbl_solicitudes_vac) as solicitudes,
 (select count(*) from staging.registros where _lote=m.lote) as importados,
 (select count(*) from staging.rechazos) as rechazos_etl
from public.meta_carga m;

-- 11 · Excel frente a Supabase por hoja
-- Reconcile the certified source batch, not a live workbook connection.
with lote as (select count(*)=1 and bool_and(workbook_sha256='e915dbc6acb93eb997d17c65e239937a3586d977e1d03ce73838abb86d616a1f') as vigente from public.meta_carga),
entrada as (
 select _origen as origen,case _origen
  when 'empleados' then to_jsonb(jsonb_populate_record(null::public.tbl_empleados,dato))
  when 'nomina' then to_jsonb(jsonb_populate_record(null::public.tbl_nomina_quincenal,dato))
  when 'solicitudes' then to_jsonb(jsonb_populate_record(null::public.tbl_solicitudes_vac,dato))
    - array['motivo','actualizado','validacion_cierre'] end as registro
 from staging.registros where _lote=(select lote from public.meta_carga)
), destino as (
 select 'empleados' as origen,to_jsonb(e) as registro from public.tbl_empleados e
 union all select 'nomina',to_jsonb(n) from public.tbl_nomina_quincenal n
 union all select 'solicitudes',to_jsonb(s)-array['motivo','actualizado','validacion_cierre']
 from public.tbl_solicitudes_vac s
), diferencias as (
 (select origen,registro from entrada except all select origen,registro from destino)
 union all (select origen,registro from destino except all select origen,registro from entrada)
), prueba(hoja,medida,excel,base,origen) as (values
 ('Dashboard_RH','Quincenas',2,(select count(distinct periodo_id) from public.tbl_nomina_quincenal),null),
 ('Recibo_Estado_Cuenta','Netos conciliados',20,(select count(*) from public.tbl_nomina_quincenal where sueldo+aguinaldo+prima-isr-imss=neto),null),
 ('Parametros_Ley','Parámetros con fuente',34,(select count(*) from public.parametros_ley where num_nonnulls(valor,fecha,texto)=1 and btrim(fuente)<>''),null),
 ('tbl_Empleados','Personas',10,(select count(*) from public.tbl_empleados),'empleados'),
 ('tbl_Solicitudes_Vac','Folios activos',13,(select count(*) from public.tbl_solicitudes_vac),'solicitudes'),
 ('tbl_Nomina_Quincenal','Persona y quincena',20,(select count(distinct (emp_id,periodo_id)) from public.tbl_nomina_quincenal),'nomina'),
 ('Auditoria_Control','Controles sin desviación',30,(select count(*) from public.controles_excel where resultado=0),null),
 ('Pagos_RH','Pagos documentados',0,(select count(*) from privado.rh_pagos),null),
 ('Vacaciones_RH','Disfrutes documentados',0,(select count(*) from privado.rh_vacaciones),null),
 ('Creditos_RH','Avisos documentados',0,(select count(*) from privado.rh_creditos),null)
), control as (
 select h.orden,hoja,p.medida,p.excel,p.base,h.objeto_sql,
 case when vigente is not true then 'Otro lote'
      when h.orden is null or p.excel is null or p.base is distinct from p.excel
        or exists(select from diferencias d where d.origen=p.origen) then 'Revisar'
      when p.excel=0 then 'Sin documentos en origen' else 'Coincide' end as resultado
 from prueba p full join public.libro_hojas h using(hoja) cross join lote
)
select orden,hoja,medida,excel,base,objeto_sql,resultado,
 count(*) filter(where resultado in ('Revisar','Otro lote')) over() as discrepancias
from control order by orden;
