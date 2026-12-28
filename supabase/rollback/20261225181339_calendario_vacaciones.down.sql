set local lock_timeout='5s';
set local statement_timeout='30s';

-- Definiciones vigentes antes de T7 (20261219022233): no se reconstruyen tablas ni decisiones.
create or replace function privado.solicitar(desde date, hasta date)
returns text language plpgsql volatile security definer set search_path = '' as $$
declare
    persona privado.sujeto := privado.contexto();
    resultado text;
    folio text;
begin
    if persona.emp_id is null then
        raise insufficient_privilege using message = 'Sin perfil autorizado';
    end if;
    perform privado.bloquear_area(persona.area);
    resultado := privado.validacion(persona.emp_id,desde,hasta,null);
    if resultado <> 'Viable' then
        raise check_violation using message = resultado;
    end if;
    insert into public.tbl_solicitudes_vac(emp_id,area,inicio,fin,dias)
    values(persona.emp_id,persona.area,desde,hasta,privado.habiles(desde,hasta))
    returning sol_id into folio;
    return folio;
end;
$$;
create or replace function privado.resolver(folio text, aprobar boolean, razon text)
returns text language plpgsql volatile security definer set search_path = '' as $$
declare
    persona privado.sujeto := privado.contexto();
    solicitud public.tbl_solicitudes_vac;
    equipo text;
    resultado text;
begin
    if persona.emp_id is null or persona.rol not in ('supervisor','rh') then
        raise insufficient_privilege using message = 'Se requiere un responsable distinto al solicitante';
    end if;
    select s.area into equipo from public.tbl_solicitudes_vac s
    where s.sol_id=folio and s.emp_id<>persona.emp_id
      and (persona.rol='rh' or s.area=persona.area);
    if not found then
        raise insufficient_privilege using message = 'Sin acceso al folio';
    end if;
    if aprobar is null or razon is null or length(btrim(razon)) not between 1 and 240 then
        raise check_violation using message = 'Se requiere una decisión y un motivo de 1 a 240 caracteres';
    end if;
    perform privado.bloquear_area(equipo);
    select * into strict solicitud from public.tbl_solicitudes_vac s
    where s.sol_id=folio and s.area=equipo and s.emp_id<>persona.emp_id for update;
    if solicitud.estado <> 'Pendiente' then
        raise check_violation using message = 'El folio ya tiene resolución';
    end if;
    resultado := privado.validacion(solicitud.emp_id,solicitud.inicio,solicitud.fin,folio);
    if aprobar and resultado <> 'Viable' then
        raise check_violation using message = resultado;
    end if;
    update public.tbl_solicitudes_vac
    set estado=case when aprobar then 'Aprobada' else 'Rechazada' end,
        validacion_cierre=resultado,motivo=btrim(razon),actualizado=statement_timestamp()
    where sol_id=folio and estado='Pendiente';
    if not found then
        raise check_violation using message = 'El folio ya cambió';
    end if;
    return folio;
end;
$$;

create or replace function privado.estado_folio(folio text) returns text
language sql stable security definer set search_path = '' as $$
    select privado.validacion(s.emp_id,s.inicio,s.fin,s.sol_id)
    from public.tbl_solicitudes_vac s
    cross join privado.contexto() p
    where s.sol_id=folio and s.estado='Pendiente' and p.emp_id is not null
      and (p.emp_id=s.emp_id or p.rol='rh' or (p.rol='supervisor' and p.area=s.area));
$$;

drop function privado.exigir_sesion_vacaciones(privado.sujeto);
drop function privado.exigir_dias_vacaciones(date,date);
drop function public.calendario_vacaciones();
drop function privado.ventana_vacaciones();

-- Restore the exact pre-calendar control definition.
create or replace function privado.control() returns table(estado_global text,diff text,recibos_recalculados integer,
 plantilla integer,claves integer,salarios integer,periodos integer,credito_fiscal integer,aprobadas integer,
 cobertura integer,huerfanos integer,bases_laborales integer,parametros integer,expedientes integer)
language plpgsql stable security definer set search_path='' as $$
begin
 if not (session_user in ('postgres','supabase_read_only_user','supabase_admin') and current_setting('role',true) in ('none','postgres','supabase_read_only_user') and nullif(current_setting('request.jwt.claims',true),'') is null) then
  if (privado.contexto()).rol is distinct from 'rh' then return; end if;
 end if;
 return query
 with pagos as materialized (select * from privado.calcular_nomina()),
 r as (select count(*) filter(where n.emp_id is not null and p.emp_id is not null and row(n.*) is not distinct from row(p.*))::int as conciliados,
 count(*)::int as filas,coalesce(sum(abs(n.sueldo+n.aguinaldo+n.prima-n.isr-n.imss-n.neto)),0)::numeric(14,2) as brecha,
 count(*) filter(where n.subsidio>n.isr_bruto or n.subsidio<0)::int as subsidios
 from public.tbl_nomina_quincenal n full join pagos p using(emp_id,periodo_id)),
 e as (select count(*)::int as personas,(count(*)-least(count(distinct nullif(btrim(emp_id),'')),count(distinct nullif(btrim(rfc),''))))::int as repetidas,
 count(*) filter(where sd<privado.numero('Minimo'))::int as bajo_minimo from public.tbl_empleados),
 s as (select count(*) filter(where v.estado='Aprobada' and privado.validacion(v.emp_id,v.inicio,v.fin,v.sol_id) is distinct from 'Viable')::int as inviables,
 count(*) filter(where v.inicio<privado.fecha('DesdeVac') or v.fin>privado.fecha('HastaVac') or v.dias<>privado.habiles(v.inicio,v.fin))::int as mal_calendario from public.tbl_solicitudes_vac v),
 calendario as (select privado.fecha('DesdeVac')+i as fecha from generate_series(0,privado.fecha('HastaVac')-privado.fecha('DesdeVac')) i),
 a as (select count(*)::int as sin_cobertura from public.areas_cobertura z cross join calendario c where privado.habiles(c.fecha,c.fecha)=1
 and z.minimo_presentes>(select count(*) from public.tbl_empleados x where x.area=z.area and not exists(select from public.tbl_solicitudes_vac y where y.estado='Aprobada' and y.emp_id=x.emp_id and c.fecha between y.inicio and y.fin))),
 h as (select count(*)::int as sin_titular from (select emp_id,area from public.tbl_nomina_quincenal union all select emp_id,area from public.tbl_solicitudes_vac union all select emp_id,area from public.tbl_certificados) f left join public.tbl_empleados t using(emp_id,area) where t.emp_id is null),
 l as (select count(*)::int as incorrectas from public.tbl_empleados x full join privado.bases_laborales() b using(emp_id) where (x.anios,x.derecho,x.laborados,x.factor,x.sbc) is distinct from (b.anios,b.derecho,b.laborados,b.factor,b.sbc)),
 k as (select case when (select count(*) from public.parametros_ley)=35 and (select count(*) from public.tarifa_isr_quincenal)=11
 and (select count(*) from public.areas_cobertura)=(select count(distinct area) from public.tbl_empleados)
 and privado.numero('Uanual')=privado.numero('Umensual')*privado.numero('MesesAnio') and privado.numero('PrimerAnio')=privado.derecho(1)
 and privado.numero('AnioBase')=extract(year from privado.fecha('Corte')) and privado.numero('MesBase')=extract(month from privado.fecha('Corte'))
 and privado.fecha('DesdeVac')<=privado.fecha('HastaVac') and privado.numero('SubQuincena')=round(privado.numero('Umensual')*privado.numero('TasaSub')*privado.numero('DiasPago')/privado.numero('MesSub'),2)
 and not exists(select from (select limite_superior,lead(limite_inferior) over(order by tramo) as siguiente from public.tarifa_isr_quincenal) t where t.siguiente is distinct from t.limite_superior+privado.numero('Centavo'))
 then 0 else 1 end as faltantes),
 f as (select count(*)::int as incompletos from public.tbl_certificados z where nullif(btrim(z.curso),'') is null or nullif(btrim(z.norma),'') is null or z.horas<=0),
 cnt as (select abs(e.personas-privado.numero('Plantilla')::int) as padron,e.repetidas,e.bajo_minimo,
 (abs(r.filas-e.personas*2)+r.filas-r.conciliados)::int as faltan,r.conciliados,r.brecha,r.subsidios,s.inviables,s.mal_calendario,a.sin_cobertura,h.sin_titular,l.incorrectas,k.faltantes,f.incompletos
 from r,e,s,a,h,l,k,f)
 select case when padron+repetidas+bajo_minimo+faltan+subsidios+inviables+mal_calendario+sin_cobertura+sin_titular+incorrectas+faltantes+incompletos=0 and brecha=0 then 'GATE OK' else 'BLOQUEO' end,
 brecha::text,conciliados,padron,repetidas,bajo_minimo,faltan,subsidios,inviables+mal_calendario,sin_cobertura,sin_titular,incorrectas,faltantes,incompletos from cnt;
end $$;

drop policy solo_operativas on public.tbl_solicitudes_vac;
drop function privado.compensar_demo(text,text);
