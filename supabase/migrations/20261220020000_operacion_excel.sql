-- Querubín Logistics · proyección del libro. La simulación no registra incidencias o pagos.
set local lock_timeout='5s';
set local statement_timeout='30s';

create table privado.rh_altas (
  clave text primary key references public.tbl_empleados(emp_id),
  puesto privado.rh_texto not null,
  sd_alta numeric(15,2) not null check(sd_alta>0 and sd_alta<'Infinity'::numeric)
);
comment on table privado.rh_altas is 'Resumen_Laboral · información de alta vinculada a la clave del padrón.';
comment on column privado.rh_altas.clave is 'Clave interna del padrón laboral';
comment on column privado.rh_altas.puesto is 'Función laboral, independiente del rol de acceso al sistema';
comment on column privado.rh_altas.sd_alta is 'Salario diario en la fecha de ingreso, en MXN';
alter table privado.rh_altas enable row level security;
alter table privado.rh_altas force row level security;
revoke all on table privado.rh_altas from public,anon,authenticated,service_role;
grant select on table privado.rh_altas to authenticated;
create policy lectura_alta on privado.rh_altas for select to authenticated
  using (clave=(select (privado.contexto()).emp_id) or (select (privado.contexto()).rol)='rh');

-- El catálogo permite localizar la lógica de cada hoja en el editor de Supabase y en el portal.
create table public.libro_hojas (
  orden smallint unique not null check (orden>0),
  hoja text primary key,
  funcion text not null,
  objeto_sql text not null,
  destino text not null check(destino ~ '^[a-z]+(&[a-z]+=[a-z]+)*$')
);
comment on table public.libro_hojas is 'Querubín Logistics · índice del libro por hoja, función y ruta del portal de RH.';
comment on column public.libro_hojas.orden is 'Orden del libro de origen';
comment on column public.libro_hojas.hoja is 'Nombre de la pestaña del maestro';
comment on column public.libro_hojas.funcion is 'Consulta o decisión de RH';
comment on column public.libro_hojas.objeto_sql is 'Relación o función que resuelve la consulta';
comment on column public.libro_hojas.destino is 'Valor de vista y filtros internos del portal';
insert into public.libro_hojas(orden,hoja,funcion,objeto_sql,destino) values
 (1,'Dashboard_RH','Resumen y consulta mensual','public.resumen_rh','general'),
 (2,'Recibo_Estado_Cuenta','Recibo por persona y quincena','public.recibos','expediente'),
 (3,'Parametros_Ley','Parámetros, tarifas y calendario','public.parametros_ley','control&seccion=parametros'),
 (4,'tbl_Empleados','Padrón, área y antigüedad','public.tbl_empleados','personal'),
 (5,'tbl_Solicitudes_Vac','Resolver vacaciones por folio','public.tbl_solicitudes_vac','personal'),
 (6,'tbl_Nomina_Quincenal','Desglose de quincenas simuladas','public.tbl_nomina_quincenal','operacion'),
 (7,'tbl_Certificados','Constancias y vencimientos','public.tbl_certificados','operacion'),
 (8,'Auditoria_Control','Conciliación y desviaciones del corte','public.v_auditoria_control','control'),
 (9,'Pagos_RH','Recibos documentados','privado.rh_pagos','expediente&detalle=pagos&tabla=pagos'),
 (10,'Vacaciones_RH','Días disfrutados por ciclo','privado.rh_vacaciones','expediente&detalle=pagos&tabla=vacaciones'),
 (11,'Resumen_Laboral','Puesto y salario al ingreso','privado.rh_altas','expediente'),
 (12,'Inicio_RH','Asistencia de la jornada','public.operacion_excel','jornada'),
 (13,'Dashboard_Personal','Directorio y días disponibles','public.saldos','personal'),
 (14,'Resumen_Personal','Historial de doce meses','public.operacion_excel','expediente&detalle=pagos'),
 (15,'Dashboard_Turnos','Simular cobertura por franja','privado.simular_jornada','jornada'),
 (16,'Salarios_IDSE','Movimientos salariales documentados','privado.rh_salarios','expediente&detalle=pagos&tabla=salarios'),
 (17,'Creditos_RH','Descuentos y vigencias','privado.rh_creditos','expediente&detalle=pagos&tabla=creditos'),
 (18,'Patronal_RH','Documentos del patrón','privado.rh_patronal','expediente&detalle=pagos&tabla=patronal');

alter table public.libro_hojas enable row level security;
alter table public.libro_hojas force row level security;
revoke all on public.libro_hojas from public,anon,authenticated,service_role;
grant select on public.libro_hojas to authenticated;
create policy lectura_rh on public.libro_hojas for select to authenticated
 using ((select (privado.contexto()).rol)='rh');

create table public.controles_excel(
 orden smallint primary key check(orden between 8 and 40),
 referencia text not null unique check(referencia='Auditoria_Control!C'||orden::text),
 nombre text not null, resultado numeric not null check(resultado>=0 and resultado<'Infinity'::numeric),
 unidad text not null check(unidad in ('Registros','MXN')),
 clasificacion text not null check(clasificacion in ('conciliado','revisar','informativo')),
 libro_sha256 text not null check(libro_sha256 ~ '^[0-9a-f]{64}$'),
 check((resultado<>0)=(clasificacion='revisar'))
);
comment on table public.controles_excel is 'Desviaciones guardadas en el libro al corte. Ver v_auditoria_control para comprobaciones en vivo.';
comment on column public.controles_excel.orden is 'Número de fila de la hoja';
comment on column public.controles_excel.referencia is 'Hoja y celda de evidencia';
comment on column public.controles_excel.nombre is 'Condición del libro';
comment on column public.controles_excel.resultado is 'Desviación al recalcular en Microsoft Excel';
comment on column public.controles_excel.unidad is 'Registros o pesos';
comment on column public.controles_excel.clasificacion is 'Estado al corte sin inferir disponibilidad de documentos';
comment on column public.controles_excel.libro_sha256 is 'SHA-256 de la fuente al corte';
alter table public.controles_excel enable row level security;
alter table public.controles_excel force row level security;
revoke all on public.controles_excel from public,anon,authenticated,service_role;
grant select on public.controles_excel to authenticated;
create policy lectura_rh on public.controles_excel for select to authenticated
 using ((select (privado.contexto()).rol)='rh');

-- La versión nativa recertificada tiene la misma proyección base. Rechazar cualquier
-- otra combinación de lote, contenido de staging, padrón, altas o controles.
create function privado.completar_libro(entrada text)
returns text language plpgsql security invoker set search_path='' as $$
declare
 anterior constant text := 'fcc6088415e6eb5668e90eba8d30251a09181586561f25d4316bc5aeec29e129';
 siguiente constant text := '34cfe896ae0211803ccc5fb02a7dc67bf5ffdafb2791270237241e8b083cff6d';
 datos jsonb;
 original jsonb;
 actual text;
begin
 if encode(sha256(convert_to(entrada,'UTF8')),'hex') is distinct from
    '0a006d21edb56c98dbe9b509c44e3c72f0a1d37c83e30e84489388f49ab7b466'
 then raise exception 'Complemento no verificado'; end if;
 datos:=entrada::jsonb;
 perform pg_advisory_xact_lock(46173,1);
 lock table public.meta_carga,staging.registros,public.tbl_empleados,privado.rh_altas,
  public.libro_hojas,public.controles_excel in share row exclusive mode;
 select lote into strict actual from public.meta_carga where lote=workbook_sha256;
 select jsonb_object_agg(f,filas) into original from (
    select _origen f,jsonb_agg(dato order by _fila) filas from staging.registros
    where _lote=actual group by _origen
 ) a;
 if actual not in (anterior,siguiente) or (select count(*) from staging.registros)<>56
 or encode(sha256(convert_to(original::text,'UTF8')),'hex') is distinct from
     'f705d323a0bc1cf0451bb1d86896f58b3a5ab10e968aac03919f0dceb5edc6ea'
 or (select jsonb_agg(hoja order by orden) from public.libro_hojas) is distinct from datos->'hojas'
 or exists(select from jsonb_populate_recordset(null::public.tbl_empleados,original->'empleados') x
           full join public.tbl_empleados e using(emp_id) where x.* is distinct from e.*)
 or exists(select from jsonb_to_recordset(datos->'altas') as x(clave text,ingreso date)
           full join public.tbl_empleados e on e.emp_id=x.clave where e.ingreso is distinct from x.ingreso)
 then raise exception 'El origen, la configuración o el padrón cambió'; end if;

 if actual=anterior then
   insert into privado.historial_lotes(lote,sustituido_por,comprobante,proyeccion)
    select m.lote,siguiente,to_jsonb(m),original from public.meta_carga m where m.lote=anterior;
   insert into privado.rh_altas(clave,puesto,sd_alta)
    select clave,puesto,sd_alta from jsonb_populate_recordset(null::privado.rh_altas,datos->'altas');
   insert into public.controles_excel(orden,referencia,nombre,resultado,unidad,clasificacion,libro_sha256)
    select substring(referencia from '[0-9]+$')::smallint,referencia,nombre,resultado,unidad,clasificacion,siguiente
    from jsonb_populate_recordset(null::public.controles_excel,datos->'controles');
   update staging.registros set _lote=siguiente where _lote=anterior;
   update public.meta_carga set lote=siguiente,workbook_sha256=siguiente,fecha=statement_timestamp(),
     verificaciones=verificaciones || jsonb_build_object('anterior',anterior,'hojas',jsonb_array_length(datos->'hojas'),
      'altas',jsonb_array_length(datos->'altas'),'controles',jsonb_array_length(datos->'controles'))
     where lote=anterior;
 end if;
 if (select count(*) from privado.rh_altas)<>10 or (select count(*) from public.controles_excel)<>33
 or exists(select from jsonb_populate_recordset(null::privado.rh_altas,datos->'altas') x
        full join privado.rh_altas a using(clave) where a.* is distinct from x.*)
 or (select jsonb_agg(to_jsonb(c)-'libro_sha256'-'orden' order by orden)
     from public.controles_excel c where libro_sha256=siguiente) is distinct from datos->'controles'
 or not exists(select from privado.control() where estado_global='GATE OK' and diff::numeric=0 and recibos_recalculados=20)
 then raise exception 'No se pudo conciliar la ampliación'; end if;
 return case when actual=anterior then 'actualizado' else 'repetido' end;
end $$;
revoke all on function privado.completar_libro(text) from public,anon,authenticated,service_role;
comment on function privado.completar_libro(text) is 'Importación administrativa verificada. Conserva el comprobante y las solicitudes activas.';

-- Separar ajustes operativos del catálogo fiscal. C82 es HOY(), se calcula al consultar.
create table privado.rh_configuracion (
  clave text primary key,
  valor integer not null check(valor>0),
  origen text unique not null,
  concepto text not null
);
comment on table privado.rh_configuracion is 'Parámetros de operación diaria del libro, fuera del cálculo fiscal';
comment on column privado.rh_configuracion.clave is 'Nombre del control del libro';
comment on column privado.rh_configuracion.valor is 'Entero operativo de la versión del libro';
comment on column privado.rh_configuracion.origen is 'Referencia a hoja y celda';
comment on column privado.rh_configuracion.concepto is 'Uso y alcance de la configuración';
insert into privado.rh_configuracion(clave,valor,origen,concepto) values
 ('Origen de fechas',693594,'Parametros_Ley!C83','Conversión del calendario de Excel al ordinal de Python.'),
 ('Días por semana',7,'Parametros_Ley!C84','La rotación cambia cada semana.'),
 ('Casos por ciclo',3,'Parametros_Ley!C85','Entrada pendiente, permiso o cambio de turno.'),
 ('Días anteriores',13,'Parametros_Ley!C86','El calendario incluye hoy y siete días futuros.'),
 ('Longitud de búsqueda',64,'Parametros_Ley!C87','Límite de caracteres en el directorio de RH.');
alter table privado.rh_configuracion enable row level security;
alter table privado.rh_configuracion force row level security;
revoke all on table privado.rh_configuracion from public,anon,authenticated,service_role;
grant select on table privado.rh_configuracion to authenticated;
create policy lectura_configuracion on privado.rh_configuracion for select to authenticated
  using ((select (privado.contexto()).emp_id) is not null);

-- La lectura directa de sd y sbc en tbl_empleados sigue revocada, incluso para supervisores.
create function privado.diarios_visibles()
returns table(emp_id text,sd numeric,sbc numeric)
language sql stable security definer set search_path='' as $$
  select e.emp_id,e.sd,e.sbc from public.tbl_empleados e cross join privado.contexto() p
  where (select auth.uid()) is not null and (p.emp_id=e.emp_id or p.rol='rh');
$$;
revoke all on function privado.diarios_visibles() from public,anon,authenticated,service_role;
grant execute on function privado.diarios_visibles() to authenticated;
comment on function privado.diarios_visibles() is 'Salario diario y base de cotización propios o de la plantilla para RH';

-- Un único caso de ejemplo por día hábil, preservando el mínimo del área.
-- El orden de clave del padrón sustituye a la posición física de la fila en Excel.
create function privado.simular_jornada(dia date,persona text,incidencia text)
returns jsonb language sql stable security invoker set search_path='' as $$
  with ajustes as (
    select dia-date '1899-12-30'+max(valor) filter(where clave='Origen de fechas') as ordinal,
      max(valor) filter(where clave='Días por semana') as semana,
      max(valor) filter(where clave='Casos por ciclo') as casos,
      privado.habiles(dia,dia)=1 as laborable
    from privado.rh_configuracion
  ), padron as (
    select e.emp_id as clave,e.area,a.puesto,s.sd,s.sbc,c.minimo_presentes,
      row_number() over(order by e.emp_id collate "C")-1 as posicion,count(*) over() as plantilla,
      exists(select from public.tbl_solicitudes_vac v where v.emp_id=e.emp_id
              and v.estado='Aprobada' and dia between v.inicio and v.fin) as vacaciones
    from public.tbl_empleados e join privado.rh_altas a on a.clave=e.emp_id
    join privado.diarios_visibles() s on s.emp_id=e.emp_id
    join public.areas_cobertura c on c.area=e.area
    where (select (privado.contexto()).rol)='rh'
  ), candidatos as (
    select p.*,a.*,
      case when laborable and not vacaciones and
                 count(*) filter(where not vacaciones) over(partition by area)>minimo_presentes
           then ((posicion-ordinal)%plantilla+plantilla)%plantilla end as prioridad
    from padron p cross join ajustes a
  ), estados as (
    select c.*,case
      when not laborable then 'Descanso'
      when vacaciones then 'Vacaciones'
      when prioridad=min(prioridad) over() then
        case ordinal%casos when 0 then 'Por confirmar' when 1 then 'Permiso' else 'Cambio de turno' end
      else 'Presente' end as estado
    from candidatos c
  ), turnos as (
    select clave,area,puesto,sd,sbc,estado,
      case when not laborable then '—'
           when (posicion+ordinal/semana+(estado='Cambio de turno')::int)%2=0 then '08:00–16:00'
           else '12:00–20:00' end as turno,
      case estado when 'Descanso' then 'Sin jornada' when 'Vacaciones' then 'Reserva del libro'
           when 'Por confirmar' then 'Revisar entrada con RH' when 'Permiso' then 'Cita de ejemplo'
           when 'Cambio de turno' then 'Rotación de horario' else 'Asistencia simulada' end as detalle,
      case when persona<>clave or incidencia is null then '—'
           when estado in ('Presente','Cambio de turno') then 'Simular' else 'Bloqueado' end as aplicacion
    from estados
  ), jornada as materialized (
    select t.*,case when aplicacion='Simular' then
      case incidencia when 'Turno inicial' then '08:00–16:00' when 'Turno final' then '12:00–20:00'
           else 'Ausencia' end else turno end as ensayo
    from turnos t
  ), distribucion as (
    select a.area,a.minimo_presentes as minimo,
      array[count(*) filter(where turno='08:00–16:00'), count(j.clave),
            count(*) filter(where turno='12:00–20:00')] as antes,
      array[count(*) filter(where ensayo='08:00–16:00'),count(*) filter(where ensayo<>'Ausencia'),
            count(*) filter(where ensayo='12:00–20:00')] as despues,
      bool_or(aplicacion='Simular') as simulado
    from public.areas_cobertura a left join jornada j on j.area=a.area and j.estado in ('Presente','Cambio de turno')
    where (select (privado.contexto()).rol)='rh'
    group by a.area,a.minimo_presentes
  ), franjas as (
    select area,minimo,antes,despues,despues[2]-antes[2] as variacion,
      case when laborable then despues[2]-minimo end as margen,
      case when not laborable then 'Sin turno' when despues[2]<minimo then 'Insuficiente'
           when despues[2]=minimo then 'Al mínimo' else 'Con margen' end as cobertura,
      case when simulado then case when despues[2]<minimo then 'Reasignar' else 'Revisar RH' end
           else '—' end as resultado
    from distribucion cross join ajustes
  )
  select jsonb_build_object(
    'jornada',coalesce((select jsonb_agg(j order by clave collate "C") from jornada j),'[]'),
    'franjas',coalesce((select jsonb_agg(f order by area collate "C") from franjas f),'[]')
  );
$$;
revoke all on function privado.simular_jornada(date,text,text) from public,anon,authenticated,service_role;
grant execute on function privado.simular_jornada(date,text,text) to authenticated;
comment on function privado.simular_jornada(date,text,text) is 'Inicio_RH y Dashboard_Turnos. Recalcula tres franjas por área sin modificar el padrón.';

create function public.operacion_excel(
  p_fecha date default null, p_clave text default null, p_incidencia text default null,
  p_fecha_sueldo date default null
) returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare
  actor privado.sujeto := privado.contexto();
  titular text := coalesce(p_clave,actor.emp_id);
  hoy date := timezone('America/Mexico_City',statement_timestamp())::date;
  dia date := coalesce(p_fecha,hoy);
  inicio_ventana date;
  fin_ventana date;
  al_corte date;
  consulta date;
  ejercicio integer;
  agui numeric;
  empleado record;
  contratado numeric;
  acumulados integer;
  ficha jsonb;
  meses jsonb;
  ciclos jsonb;
  resultado jsonb;
begin
  if actor.emp_id is null or (actor.rol<>'rh' and (titular<>actor.emp_id or p_incidencia is not null)) then
    raise exception 'Acceso denegado a la operación' using errcode='42501';
  end if;
  inicio_ventana := hoy-(select valor from privado.rh_configuracion where clave='Días anteriores');
  fin_ventana := hoy+(select valor from privado.rh_configuracion where clave='Días por semana');
  if (dia between inicio_ventana and fin_ventana) is not true or
     p_incidencia not in ('Permiso','Cita médica','Falta','Turno inicial','Turno final') or
     (p_fecha_sueldo is not null and p_fecha_sueldo not between date '1900-01-01' and date '9999-12-31') then
    raise exception 'Revisar fecha o incidencia' using errcode='23514';
  end if;
  al_corte := privado.fecha('Corte');
  agui := privado.numero('DiasAgui');
  ejercicio := privado.numero('DiasAnio')::integer;
  if al_corte is null or agui is null or ejercicio is null then
    raise exception 'Faltan parámetros para calcular el aguinaldo' using errcode='23514';
  end if;
  consulta := coalesce(p_fecha_sueldo,make_date(extract(year from al_corte)::int-1,
              extract(month from al_corte)::int,1)+extract(day from al_corte)::int-1);
  select s.*,a.puesto,a.sd_alta,d.sd,e.laborados into empleado
  from public.saldos s join public.tbl_empleados e using(emp_id)
  join privado.diarios_visibles() d using(emp_id) join privado.rh_altas a on a.clave=s.emp_id
  where s.emp_id=titular;
  if not found then
    raise exception 'Alta de personal no disponible' using errcode='23514';
  end if;
  if actor.rol='rh' and exists(select from public.tbl_empleados e where not exists(
       select from privado.rh_altas a where a.clave=e.emp_id)) then
    raise exception 'Faltan altas del padrón' using errcode='23514';
  end if;

  -- El sueldo pactado es distinto de una modificación documentada de salario.
  if consulta between empleado.ingreso and al_corte then
    contratado := case when consulta=al_corte then empleado.sd
                    when consulta=empleado.ingreso or empleado.sd=empleado.sd_alta then empleado.sd_alta end;
  end if;
  acumulados := greatest(0,al_corte-greatest(empleado.ingreso,make_date(extract(year from al_corte)::int,1,1))+1);
  ficha := jsonb_build_object(
    'clave',titular,'alias',empleado.alias,'puesto',empleado.puesto,'area',empleado.area,
    'ingreso',empleado.ingreso,'meses',empleado.anios*12+extract(month from age(al_corte,empleado.ingreso)),
    'aniversario',make_date(extract(year from empleado.ingreso)::int+1,extract(month from empleado.ingreso)::int,1)
                 +extract(day from empleado.ingreso)::int-1,
    'sd',empleado.sd,'sd_alta',empleado.sd_alta,'derecho',empleado.derecho,'saldo',empleado.saldo,
    'tomados',empleado.derecho-empleado.aprobados-empleado.saldo,'reservados',empleado.aprobados,
    'dias_aguinaldo',agui,'dias_ejercicio',ejercicio,'dias_corte',acumulados,'dias_proyectados',empleado.laborados,
    'aguinaldo_corte',round(empleado.sd*agui*acumulados/ejercicio,2),
    'aguinaldo_proyectado',round(empleado.sd*agui*empleado.laborados/ejercicio,2),
    'fecha_sueldo',consulta,'sueldo',contratado,
    'estado_sueldo',case when consulta>al_corte then 'Revisar fecha' when consulta<empleado.ingreso then 'Sin relación'
                     when contratado is null then 'Sin vigencia' else 'Vigente' end,
    'sd_idse',case when actor.rol='rh' then (select sd from privado.rh_salarios where clave=titular and consulta between empleado.ingreso and al_corte
                and fecha<=consulta order by fecha desc limit 1) end
  );

  -- Cada agregado se hace sobre su registro de origen para evitar productos cartesianos.
  with calendario as (
    select (date_trunc('month',al_corte::timestamp)-make_interval(months=>i))::date as mes
    from generate_series(0,11) i
  ), periodos as (
    select mes,least((mes+interval '1 month')::date-1,al_corte) as fin from calendario
  ), mensual as (
    select t.mes,p.*,v.dias,s.sd as sd_idse,
      case when recibos=0 then case when t.fin<empleado.ingreso then 'Sin alta' else 'Sin recibo' end
           when vivienda is null then 'Parcial'
           when round(bruto-isr-imss-vivienda-otros-neto,2)=0 then 'Cuadra' else 'Revisar' end as control,
      case when actor.rol<>'rh' then 'Acceso restringido' when s.sd is not null then 'IDSE' when t.fin<empleado.ingreso then 'Sin alta' else 'Sin validar' end as origen,
      case when t.fin=al_corte and recibos=2 then
        neto-(select sum(r.neto::numeric) from public.recibos r where r.emp_id=titular) end as diferencia
    from periodos t
    cross join lateral (
      select count(*) as recibos,sum(bruto) as bruto,sum(isr) as isr,sum(imss) as imss,
        case when count(vivienda)=count(*) then sum(vivienda) end as vivienda,
        sum(otros) as otros,sum(neto) as neto
      from privado.rh_pagos where clave=titular and fecha between t.mes and t.fin
    ) p
    cross join lateral (
      select sum(dias) as dias from privado.rh_vacaciones where clave=titular and inicio between t.mes and t.fin
    ) v
    left join lateral (
      select sd from privado.rh_salarios where actor.rol='rh' and clave=titular and fecha<=t.fin order by fecha desc limit 1
    ) s on true
  )
  select jsonb_agg(m order by mes desc) into meses from mensual m;

  with aniversarios as (
    select i,case when empleado.anios>i then
      make_date(extract(year from empleado.ingreso)::int+empleado.anios-i,extract(month from empleado.ingreso)::int,1)
      +extract(day from empleado.ingreso)::int-1 end as ciclo
    from generate_series(0,2) i
  )
  select jsonb_agg(jsonb_build_object('ciclo',a.ciclo,'tomados',
      coalesce((select sum(v.dias) from privado.rh_vacaciones v where v.clave=titular and v.ciclo=a.ciclo),
        case when i=0 then 0 end)) order by i)
  into ciclos from aniversarios a;

  resultado := jsonb_build_object(
    'corte',al_corte,'fecha',dia,'desde',inicio_ventana,'hasta',fin_ventana,'laborable',privado.habiles(dia,dia)=1,
    'ficha',ficha,'meses',meses,'ciclos',ciclos,
    'pagos',coalesce((select jsonb_agg(p order by fecha desc,folio) from privado.rh_pagos p where clave=titular),'[]'),
    'vacaciones',coalesce((select jsonb_agg(v order by inicio desc,folio) from privado.rh_vacaciones v where clave=titular),'[]')
  );
  if actor.rol<>'rh' then
    return resultado || '{"jornada":[],"franjas":[],"salarios":[],"creditos":[],"patronal":[],"parametros":[],
                           "festivos":[],"tarifa":[],"lft":[],"auditoria":null}'::jsonb;
  end if;
  return resultado || privado.simular_jornada(dia,titular,p_incidencia) || jsonb_build_object(
    'salarios',coalesce((select jsonb_agg(s order by fecha desc) from privado.rh_salarios s where clave=titular),'[]'),
    'creditos',coalesce((select jsonb_agg(c order by desde desc,folio) from privado.rh_creditos c where clave=titular),'[]'),
    'patronal',coalesce((select jsonb_agg(p order by desde desc,folio) from privado.rh_patronal p),'[]'),
    'parametros',(select jsonb_agg(q order by substring(origen from '[0-9]+$')::integer) from (
      select clave,valor,fecha,texto,concepto,fuente,vigencia,origen from public.parametros_ley
      union all select 'Hoy en Excel',null,hoy,null,'Fecha local al recalcular. No mueve el corte laboral.',
        'America/Mexico_City',al_corte,'Parametros_Ley!C82'
      union all select clave,valor,null,null,concepto,'Inicio_RH',al_corte,origen from privado.rh_configuracion
    ) q),
    'festivos',(select jsonb_agg(f order by fecha) from public.dias_festivos f),
    'tarifa',(select jsonb_agg(t order by tramo) from public.tarifa_isr_quincenal t),
    'lft',(select jsonb_agg(l order by anios_desde) from public.tabla_vacaciones_lft l),
    'hojas',(select jsonb_agg(h order by orden) from public.libro_hojas h),
    'controles',(select jsonb_agg(c order by orden) from public.controles_excel c),
    'auditoria',(select to_jsonb(v) from public.v_auditoria_control v)
  );
end $$;
revoke all on function public.operacion_excel(date,text,text,date) from public,anon,authenticated,service_role;
grant execute on function public.operacion_excel(date,text,text,date) to authenticated;
comment on function public.operacion_excel(date,text,text,date) is 'Expediente propio, recibos documentados y ciclos. Solo RH accede a la simulación, catálogos y control global del libro.';
notify pgrst,'reload schema';
