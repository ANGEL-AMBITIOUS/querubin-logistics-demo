set local lock_timeout='5s';
set local statement_timeout='30s';

-- Ventana inclusiva común a la lectura y a las dos operaciones. No hay fechas de respaldo.
create function privado.ventana_vacaciones(out desde date, out hasta date)
language plpgsql stable security invoker set search_path = '' as $$
begin
    if (privado.contexto()).emp_id is null then
        raise insufficient_privilege using message = 'Sin perfil autorizado';
    end if;
    desde := privado.fecha('DesdeVac');
    hasta := privado.fecha('HastaVac');
    if (date '0001-01-01' <= desde and desde <= hasta and hasta <= date '9999-12-31') is not true then
        raise check_violation using message = 'Revisar fechas', detail = 'QL_VAC_RANGE';
    end if;
    -- Respect both the active parameters and the cycle certified by the source workbook.
    -- Nulls are rejected above, before greatest/least can mask an absent parameter.
    desde := greatest(desde,date '2026-12-21');
    hasta := least(hasta,date '2027-01-29');
    if desde > hasta then
        raise check_violation using message = 'Revisar fechas', detail = 'QL_VAC_RANGE';
    end if;
end;
$$;
comment on function privado.ventana_vacaciones() is
    'Límites de vacaciones para un perfil vigente; rechaza parámetros ausentes, invertidos o fuera de ISO YYYY-MM-DD.';
revoke all on function privado.ventana_vacaciones() from public,anon,authenticated,service_role;
grant execute on function privado.ventana_vacaciones() to authenticated;

-- STABLE comparte la instantánea de la sentencia; la PK de fecha da un festivo por día.
create function public.calendario_vacaciones() returns jsonb
language sql stable security invoker set search_path = '' as $$
    select jsonb_build_object('desde', v.desde, 'hasta', v.hasta, 'festivos', coalesce((
        select jsonb_agg(f.fecha order by f.fecha) from public.dias_festivos f
        where f.fecha between v.desde and v.hasta
    ), '[]'::jsonb))
    from privado.ventana_vacaciones() v;
$$;
comment on function public.calendario_vacaciones() is
    'Período de solicitudes y festivos incluidos, en fechas ISO ordenadas. Solo para perfiles vigentes, con RLS.';
revoke all on function public.calendario_vacaciones() from public,anon,authenticated,service_role;
grant execute on function public.calendario_vacaciones() to authenticated;

-- No cambiar los textos que privado.validacion entrega a Excel, consultas ni cierres históricos.
create function privado.exigir_dias_vacaciones(inicio date, fin date) returns integer
language plpgsql stable security invoker set search_path = '' as $$
declare
    ventana record;
    dias integer;
begin
    select * into strict ventana from privado.ventana_vacaciones();
    if (ventana.desde <= inicio and inicio <= fin and fin <= ventana.hasta) is not true then
        raise check_violation using message = 'Revisar fechas', detail = 'QL_VAC_RANGE';
    end if;
    dias := privado.habiles(inicio,fin);
    if dias < 1 then
        raise check_violation using message = 'Sin días hábiles', detail = 'QL_VAC_NO_WORKDAYS';
    end if;
    return dias;
end;
$$;
comment on function privado.exigir_dias_vacaciones(date,date) is
    'Días hábiles de un alta o aprobación; separa rango inválido de intervalo sin días laborables en DETAIL.';
revoke all on function privado.exigir_dias_vacaciones(date,date) from public,anon,authenticated,service_role;

-- CREATE OR REPLACE preserva firmas, comentarios y ACL de las operaciones existentes.
-- La vista de pendientes informa que el periodo cambió sin alterar los días originales.
create or replace function privado.estado_folio(folio text) returns text
language sql stable security definer set search_path = '' as $$
    select case when privado.habiles(s.inicio,s.fin) is distinct from s.dias
                then 'Cambió el calendario'
                else privado.validacion(s.emp_id,s.inicio,s.fin,s.sol_id) end
    from public.tbl_solicitudes_vac s
    cross join privado.contexto() p
    where s.sol_id=folio and s.estado='Pendiente' and p.emp_id is not null
      and (p.emp_id=s.emp_id or p.rol='rh' or (p.rol='supervisor' and p.area=s.area));
$$;

-- contexto() valida identidad, rol y área; la vigencia de una escritura exige la hora real.
-- statement_timestamp() está fijado antes de la espera y no sirve para verificar not_after aquí.
create function privado.exigir_sesion_vacaciones(inicial privado.sujeto) returns void
language plpgsql volatile security invoker set search_path = '' as $$
declare
    claims jsonb := auth.jwt();
    limite timestamptz;
begin
    if inicial.emp_id is null or privado.contexto() is distinct from inicial then
        raise insufficient_privilege using message = 'El perfil ya no está autorizado';
    end if;
    select s.not_after into limite from auth.sessions s
    where s.user_id=auth.uid() and s.id=(claims->>'session_id')::uuid;
    if not found or limite <= clock_timestamp() or
       (claims ? 'exp' and not (case when jsonb_typeof(claims->'exp')='number'
         then (claims->>'exp')::numeric > extract(epoch from clock_timestamp()) else false end)) then
        raise insufficient_privilege using message = 'La sesión ya no está vigente';
    end if;
end;
$$;
comment on function privado.exigir_sesion_vacaciones(privado.sujeto) is
    'Vuelve a validar perfil y vencimiento real después de esperas y antes de concluir una escritura de vacaciones.';
revoke all on function privado.exigir_sesion_vacaciones(privado.sujeto) from public,anon,authenticated,service_role;

create or replace function privado.solicitar(desde date, hasta date)
returns text language plpgsql volatile security definer set search_path = '' as $$
declare
    persona privado.sujeto := privado.contexto();
    resultado text;
    folio text;
    dias_habiles integer;
begin
    if persona.emp_id is null then
        raise insufficient_privilege using message = 'Sin perfil autorizado';
    end if;
    -- Mismo orden para altas y decisiones. SHARE permite lectores y espera al importador.
    lock table public.parametros_ley, public.dias_festivos in share mode;
    perform privado.bloquear_area(persona.area);
    perform privado.exigir_sesion_vacaciones(persona);
    dias_habiles := privado.exigir_dias_vacaciones(desde,hasta);
    resultado := privado.validacion(persona.emp_id,desde,hasta,null);
    if resultado <> 'Viable' then
        raise check_violation using message = resultado;
    end if;
    insert into public.tbl_solicitudes_vac(emp_id,area,inicio,fin,dias)
    values(persona.emp_id,persona.area,desde,hasta,dias_habiles)
    returning sol_id into folio;
    -- Incluye esperas de la escritura y sus disparadores. Una falla revierte también la auditoría.
    perform privado.exigir_sesion_vacaciones(persona);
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
    -- Mismo orden para altas y decisiones. SHARE permite lectores y espera al importador.
    lock table public.parametros_ley, public.dias_festivos in share mode;
    perform privado.bloquear_area(equipo);
    select * into strict solicitud from public.tbl_solicitudes_vac s
    where s.sol_id=folio and s.area=equipo and s.emp_id<>persona.emp_id for update;
    perform privado.exigir_sesion_vacaciones(persona);
    if solicitud.estado <> 'Pendiente' then
        raise check_violation using message = 'El folio ya tiene resolución';
    end if;
    if aprobar then
        -- El saldo se descuenta de la cantidad que se solicitó. No reinterpretar el folio.
        if privado.exigir_dias_vacaciones(solicitud.inicio,solicitud.fin) is distinct from solicitud.dias then
            raise check_violation using message = 'Cambiaron los días hábiles de la solicitud',
                detail = 'QL_VAC_DAYS_CHANGED';
        end if;
    end if;
    -- Preserve the diagnosis the reviewer saw, even when a calendar change requires rejection.
    resultado := privado.estado_folio(folio);
    if resultado is null then raise insufficient_privilege using message = 'Sin acceso al folio'; end if;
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
    -- Incluye esperas de la escritura y sus disparadores. Una falla revierte también la auditoría.
    perform privado.exigir_sesion_vacaciones(persona);
    return folio;
end;
$$;

-- Only the vacation discrepancy predicate differs from 20261219022233. Keep all payroll checks.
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
 count(*) filter(where (
   v.inicio<privado.fecha('DesdeVac') or v.fin>privado.fecha('HastaVac') or v.dias<>privado.habiles(v.inicio,v.fin)
 ) and not exists (
   -- A rejected request is historical only if the recorded, reasoned transition
   -- matches the exact row. Pending, approved and unaudited discrepancies still block.
   select from public.tbl_auditoria ev where ev.sol_id=v.sol_id and ev.actor is not null
    and v.estado='Rechazada' and nullif(btrim(v.motivo),'') is not null
    and ev.anterior->>'estado'='Pendiente'
    and (ev.anterior - array['estado','motivo','validacion_cierre','actualizado']) =
        (to_jsonb(v) - array['estado','motivo','validacion_cierre','actualizado'])
    and ev.nuevo - 'actualizado'=to_jsonb(v) - 'actualizado'
    and (ev.nuevo->>'actualizado')::timestamptz=v.actualizado
 ))::int as mal_calendario from public.tbl_solicitudes_vac v),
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

-- A release exercise is retained with its complete audit trail, never deleted.
-- No new write path for the web. Only the database operator can compensate a
-- brand-new, explicitly tagged approval after checking the two immutable events.
create function privado.compensar_demo(folio text, recibo text) returns boolean
language plpgsql volatile security invoker set search_path='' as $$
declare
    s public.tbl_solicitudes_vac;
    equipo text;
begin
    if session_user <> 'postgres' or nullif(current_setting('request.jwt.claims',true),'') is not null then
        raise insufficient_privilege using message='Operador requerido';
    end if;
    if (folio ~ '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
        and recibo ~ '^QL-DEMO-[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$') is not true then
        raise check_violation using message='Recibo de prueba inválido';
    end if;
    select v.area into strict equipo from public.tbl_solicitudes_vac v where v.sol_id=folio;
    perform privado.bloquear_area(equipo);
    select * into strict s from public.tbl_solicitudes_vac v where v.sol_id=folio and v.area=equipo for update;
    if s.motivo=recibo and s.estado='Rechazada' and s.validacion_cierre='Demo compensada' then return false; end if;
    if s.estado<>'Aprobada' or s.motivo is distinct from recibo or s.dias<>2
       or (select count(*) from public.tbl_auditoria a where a.sol_id=folio)<>2
       or not exists (
            select from public.tbl_auditoria a join public.tbl_auditoria b on a.sol_id=b.sol_id
            join privado.identidades i on i.usuario_id=a.actor and i.emp_id=s.emp_id
            join privado.identidades j on j.usuario_id=b.actor and j.emp_id<>i.emp_id
            join public.tbl_empleados supervisor on supervisor.emp_id=j.emp_id and supervisor.rol='supervisor' and supervisor.area=s.area
            where a.sol_id=folio and a.anterior is null and a.nuevo->>'estado'='Pendiente'
              and a.nuevo=b.anterior and b.nuevo->>'estado'='Aprobada' and b.nuevo->>'motivo'=recibo
              and a.instante>=clock_timestamp()-interval '2 hours'
       ) then raise check_violation using message='La decisión no corresponde al ensayo'; end if;
    update public.tbl_solicitudes_vac set estado='Rechazada',validacion_cierre='Demo compensada',actualizado=clock_timestamp()
    where sol_id=folio;
    if (select count(*) from public.tbl_auditoria a where a.sol_id=folio)<>3 then
        raise check_violation using message='Falta el evento de compensación';
    end if;
    return true;
end;
$$;
revoke all on function privado.compensar_demo(text,text) from public,anon,authenticated,service_role;
comment on function privado.compensar_demo(text,text) is 'Solo postgres: contramovimiento de una aprobación de QA de dos días con recibo único y auditoría íntegra.';
create policy solo_operativas on public.tbl_solicitudes_vac as restrictive for select to authenticated
using (validacion_cierre is distinct from 'Demo compensada');
comment on policy solo_operativas on public.tbl_solicitudes_vac is 'Los ensayos compensados permanecen en la tabla y en la bitácora de RH, no en los saldos ni la bandeja.';
