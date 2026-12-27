-- Reverse only the evolution; keep all original rows. Never discard active OAuth mappings.
set local lock_timeout='5s';
set local statement_timeout='45s';
select pg_advisory_xact_lock(46173,1);
do $$ begin
 if exists(select from privado.correos_autorizados) or exists(select from privado.identidades where proveedor='google') then raise exception 'Preservar primero las vinculaciones OAuth';end if;
 if has_table_privilege('auth.users','TRIGGER') then
  drop trigger if exists ql_google_admitir on auth.users;
  drop trigger if exists ql_google_vincular on auth.users;
 end if;
 if to_regclass('auth.identities') is not null then drop trigger if exists ql_google_identidad on auth.identities;end if;
end $$;
drop view public.v_auditoria_control;
drop view public.cola_rh,public.cobertura,public.resumen_rh,public.certificados,public.saldos;
drop function privado.control(),privado.vincular_oauth_autorizado(),privado.cargar(text,jsonb,jsonb);
drop policy historial_rh on public.tbl_auditoria;
drop policy lote_rh on public.meta_carga;
do $$ declare t text;begin
 if not (select rolbypassrls from pg_roles where rolname=current_user) then
  for t in select format('%I.%I',schemaname,tablename) from pg_policies where schemaname in ('public','staging','privado') and policyname='carga_propietario' loop
   execute format('drop policy carga_propietario on %s',t);
  end loop;
  for t in select format('%I.%I',schemaname,tablename) from pg_policies where schemaname in ('public','staging') and policyname='lectura_propietario' loop
   execute format('drop policy lectura_propietario on %s',t);
  end loop;
  drop policy vinculo_propietario on privado.identidades;
  alter policy directorio_propietario on public.tbl_empleados using ((select auth.uid()) is not null);
  alter policy sesion_propietario on privado.identidades using ((select auth.uid()) is not null);
 end if;
end $$;
revoke all on public.tbl_auditoria,public.meta_carga from authenticated;
drop table privado.correos_autorizados;
alter table privado.identidades drop column correo_google,drop column proveedor,add unique(emp_id);
alter table public.tbl_certificados alter column horas type bigint;
alter table public.tbl_nomina_quincenal drop column area,drop column tramo,drop constraint nomina_no_negativos,add constraint nomina_emp_id_fkey foreign key(emp_id) references public.tbl_empleados(emp_id);
alter table public.tbl_empleados drop column anios,drop column derecho,drop column laborados,drop column factor,drop column sbc,drop constraint empleados_area_fk,
 add constraint empleados_area_check check(area in ('Sector A','Sector B','Sector C','Sector D','Sector E'));
alter table public.tbl_auditoria rename column id to evento_id;
alter table public.tbl_empleados set schema privado;
alter table privado.tbl_empleados rename to empleados;
alter table public.tbl_nomina_quincenal set schema privado;
alter table privado.tbl_nomina_quincenal rename to nomina;
alter table public.tbl_solicitudes_vac set schema privado;
alter table privado.tbl_solicitudes_vac rename to solicitudes;
alter table public.tbl_certificados set schema privado;
alter table privado.tbl_certificados rename to certificados;
alter table public.tbl_auditoria set schema privado;
alter table privado.tbl_auditoria rename to auditoria;
alter table public.meta_carga set schema privado;
create policy bitacora_sin_cliente on privado.auditoria as restrictive for all to anon,authenticated using(false) with check(false);
create policy lotes_sin_cliente on privado.meta_carga as restrictive for all to anon,authenticated using(false) with check(false);
comment on schema privado is 'Querubín Logistics · nómina, cobertura, capacitación y bitácora';
create or replace function privado.contexto() returns privado.sujeto
language plpgsql stable security definer set search_path = '' as $$
declare
    claims jsonb := (select auth.jwt());
    sujeto privado.sujeto;
begin
    if claims->>'role' is distinct from 'authenticated'
       or coalesce(claims->>'is_anonymous','false') <> 'false'
       or pg_input_is_valid(claims->>'session_id','uuid') is not true
       or pg_input_is_valid(claims->>'sub','uuid') is not true then
        return null;
    end if;
    select e.emp_id,e.area,e.rol into sujeto
    from privado.identidades i
    join privado.empleados e using (emp_id)
    where i.usuario_id = (select auth.uid())
      and claims->'app_metadata'->>'role' = e.rol
      and exists (
          select from auth.sessions s
          where s.id = (claims->>'session_id')::uuid
            and s.user_id = (select auth.uid())
            and (s.not_after is null or s.not_after > now())
      );
    return sujeto;
end;
$$;
create or replace function privado.derecho(anios integer) returns integer
language sql immutable strict security invoker set search_path = '' as $$
    select case when anios < 1 then 0 when anios <= 5 then 10 + 2 * anios
                else 20 + 2 * ((anios-1) / 5) end;
$$;
create or replace function privado.habiles(inicio date, fin date) returns integer
language sql immutable strict security invoker set search_path = '' as $$
    select count(*)::integer from generate_series(0,fin-inicio) d
    where extract(isodow from inicio+d) <= 5
      and inicio+d not in (date '2026-12-25',date '2027-01-01');
$$;
create or replace function privado.registrar() returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
    if tg_op='UPDATE' and new is not distinct from old then
        return new;
    end if;
    insert into privado.auditoria (sol_id,actor,anterior,nuevo)
    values (new.sol_id,(select auth.uid()),to_jsonb(old),to_jsonb(new));
    return new;
end;
$$;
create or replace function privado.calcular_nomina()
returns setof privado.nomina language sql stable security invoker set search_path = '' as $$
    with tarifa(piso,cuota,tasa) as (
        values (0.01,0.00,0.0192), (416.71,7.95,0.0640),
               (3537.16,207.75,0.1088), (6216.16,499.20,0.1600),
               (7225.96,660.75,0.1792), (8651.41,916.20,0.2136),
               (17448.76,2795.25,0.2352), (27501.61,5159.70,0.3000),
               (52505.26,12660.75,0.3200), (70006.96,18261.30,0.3400),
               (210020.71,65866.05,0.3500)
    ), personas as (
        select emp_id, sd,
               privado.derecho(extract(year from age(date '2026-12-18',ingreso))::integer) as derecho,
               least(365, date '2027-01-01'-ingreso) as laborados
        from privado.empleados
    ), pagos as (
        select emp_id,periodo_id,sd,cotizados::bigint,sd*15 as sueldo,
               case when cotizados=16 then round(sd*15*laborados/365,2) else 0 end as aguinaldo,
               case when cotizados=16 then round(sd*derecho*0.25,2) else 0 end as prima,
               round(least(25*117.31,sd*(365+15+greatest(12,derecho)*0.25)/365),2) as sbc
        from personas cross join (values ('2026-Q23',15),('2026-Q24',16)) q(periodo_id,cotizados)
    ), bases as (
        select pagos.*,
               sueldo + greatest(0,aguinaldo-30*117.31) + greatest(0,prima-15*117.31) as gravado,
               case when sd=315.04 then 0
                    else round(cotizados*(sbc*0.02375 + greatest(0,sbc-3*117.31)*0.004),2) end as imss
        from pagos
    ), cuotas as (
        select bases.*,sum(gravado) over (partition by emp_id) as mensual,
               case when sd=315.04 then 0 else round(cuota+(gravado-piso)*tasa,2) end as isr_bruto
        from bases cross join lateral (
            select piso,cuota,tasa from tarifa where piso<=gravado order by piso desc limit 1
        ) t
    ), creditos as (
        select cuotas.*,case when mensual<=11492.66
            then least(isr_bruto,round(3566.22*0.1502*15/30.4,2)) else 0 end as subsidio
        from cuotas
    )
    select emp_id,periodo_id,sd,sueldo,aguinaldo,prima,300.00,gravado,mensual,
           isr_bruto,subsidio,isr_bruto-subsidio,sbc,cotizados,imss,
           sueldo+aguinaldo+prima-isr_bruto+subsidio-imss
    from creditos;
$$;
create or replace function privado.validacion(persona text, desde date, hasta date, excluir text)
returns text language plpgsql stable security invoker set search_path = '' as $$
declare
    equipo text;
    derecho integer;
    dias integer;
    usados integer;
begin
    if desde is null or hasta is null or desde < date '2026-12-21'
       or hasta > date '2027-01-29' or hasta < desde then
        return 'Revisar fechas';
    end if;
    select e.area,privado.derecho(extract(year from age(date '2026-12-18',e.ingreso))::integer)
    into strict equipo,derecho
    from privado.empleados e where e.emp_id=persona;
    if derecho < 1 then
        return 'Antigüedad';
    end if;
    dias := privado.habiles(desde,hasta);
    if dias < 1 then
        return 'Revisar fechas';
    end if;
    select coalesce(sum(s.dias),0) into usados
    from privado.solicitudes s
    where s.emp_id=persona and s.estado='Aprobada' and s.sol_id is distinct from excluir;
    if usados+dias > derecho then
        return 'Sin saldo';
    end if;
    if exists (
        select from privado.solicitudes s where s.emp_id=persona
          and s.estado in ('Aprobada','Pendiente') and s.sol_id is distinct from excluir
          and s.inicio <= hasta and s.fin >= desde
    ) then
        return 'Solapada';
    end if;
    -- Hay dos personas por equipo. Debe quedar al menos una cada día hábil.
    if exists (
        select from generate_series(0,hasta-desde) d
        where privado.habiles(desde+d,desde+d) = 1
          and not exists (
            select from privado.empleados e
            where e.area=equipo and e.emp_id<>persona
              and not exists (
                select from privado.solicitudes s where s.emp_id=e.emp_id
                  and s.estado='Aprobada' and desde+d between s.inicio and s.fin
              )
          )
    ) then
        return 'Cobertura';
    end if;
    return 'Viable';
end;
$$;
create or replace function privado.cargar(lote text, datos jsonb)
returns jsonb language plpgsql security invoker set search_path = '' as $$
declare
    origen text := 'lote';
    fila bigint := 0;
    previo jsonb;
    registro record;
    solicitud privado.solicitudes;
    causa text;
begin
    -- Solo se inicializa una vez. Reproducir el mismo lote conserva decisiones posteriores.
    perform pg_advisory_xact_lock(46173,1);
    select jsonb_object_agg(entidad,filas) into previo from (
        select _origen as entidad,jsonb_agg(dato order by _fila) as filas
        from staging.registros where _lote=lote group by _origen
    ) g;
    if previo is not null then
        if previo is distinct from datos then
            raise check_violation using message = 'Contenido distinto para el mismo lote';
        end if;
        return jsonb_build_object('ok',true,'estado','repetido','lote',lote);
    end if;
    if exists (select from staging.registros) then
        raise check_violation using message = 'Se requiere conciliación para sustituir el lote';
    end if;
    if lote is null or lote !~ '^[0-9a-f]{64}$' then
        raise check_violation using message = 'Se requiere SHA-256';
    end if;
    begin
        if lote <> 'f722945d3e9e3b274372b3594a815d1bccd814d3cd073fa95596d1637ca24d45' then
            raise check_violation using message = 'Huella distinta del libro certificado';
        end if;
        if datos is null or jsonb_typeof(datos)<>'object'
           or not (datos ?& array['empleados','nomina','solicitudes','certificados'])
           or (select count(*) from jsonb_object_keys(datos)) <> 4
           or jsonb_array_length(datos->'empleados') <> 10
           or jsonb_array_length(datos->'nomina') <> 20
           or jsonb_array_length(datos->'solicitudes') <> 13
           or jsonb_array_length(datos->'certificados') <> 13 then
            raise check_violation using message = 'Contrato de filas incumplido';
        end if;
        insert into staging.registros (_lote,_origen,_fila,dato)
        select lote,fuente,orden+1,item
        from jsonb_each(datos) x(fuente,filas)
        cross join lateral jsonb_array_elements(filas) with ordinality y(item,orden);

        for registro in
            select _origen,_fila,dato from staging.registros where _lote=lote
            order by case _origen when 'empleados' then 1 when 'nomina' then 2
                                  when 'solicitudes' then 3 else 4 end,_fila
        loop
            origen := registro._origen;
            fila := registro._fila;
            if exists (select from jsonb_each(registro.dato)
                       where jsonb_typeof(value)<>'string' or btrim(value#>>'{}')='') then
                raise check_violation using message = 'Campo ausente o no textual';
            end if;
            if origen='empleados' then
                insert into privado.empleados (emp_id,alias,rfc,area,rol,ingreso,sd)
                select emp_id,alias,rfc,area,rol,ingreso,sd
                from jsonb_to_record(registro.dato)
                    e(emp_id text,alias text,rfc text,area text,rol text,ingreso date,sd numeric);
            elsif origen='solicitudes' then
                insert into privado.solicitudes (sol_id,emp_id,area,inicio,fin,estado,dias,validacion_cierre)
                select sol_id,emp_id,area,inicio,fin,estado,dias,
                       case when estado <> 'Pendiente' then validacion end
                from jsonb_to_record(registro.dato)
                    s(sol_id text,emp_id text,area text,inicio date,fin date,estado text,
                      dias bigint,validacion text)
                returning * into solicitud;
                if solicitud.dias <> privado.habiles(solicitud.inicio,solicitud.fin) then
                    raise check_violation using message = 'Conteo de días incorrecto';
                end if;
            elsif origen='certificados' then
                insert into privado.certificados(folio,emp_id,area,curso,norma,horas,vence)
                select folio,emp_id,area,curso,norma,horas,vence
                from jsonb_to_record(registro.dato)
                    c(folio text,emp_id text,area text,curso text,norma text,horas integer,vence date);
            end if;
        end loop;
        origen := 'empleados';
        fila := 0;
        if (select count(distinct area) from privado.empleados) <> 5
           or exists (select from privado.empleados group by area
                      having count(*) <> 2 or count(*) filter (where rol='supervisor') <> 1)
           or (select count(*) from privado.empleados where rol='rh') <> 1 then
            raise check_violation using message = 'Distribución de puestos incorrecta';
        end if;

        origen := 'nomina';
        insert into privado.nomina select * from privado.calcular_nomina();
        for registro in select _fila,dato from staging.registros
                        where _lote=lote and _origen='nomina' loop
            fila := registro._fila;
            if not exists (
                select from privado.nomina n join privado.empleados e using (emp_id)
                where n.emp_id=registro.dato->>'emp_id'
                  and n.periodo_id=registro.dato->>'periodo_id'
                  and n.emp_id||'/'||n.periodo_id=registro.dato->>'clave'
                  and e.area=registro.dato->>'area'
                  and not exists (
                      select from jsonb_each(to_jsonb(n)) valor
                      where jsonb_typeof(valor.value)='number'
                        and (registro.dato->>valor.key)::numeric is distinct from
                            (valor.value#>>'{}')::numeric
                  )
            ) then
                raise check_violation using message = 'Nómina no conciliada al centavo';
            end if;
        end loop;
        if (select count(distinct (dato->>'emp_id',dato->>'periodo_id'))
            from staging.registros where _lote=lote and _origen='nomina') <> 20 then
            raise check_violation using message = 'Clave de nómina repetida';
        end if;
        origen := 'solicitudes';
        for registro in select _fila,dato from staging.registros
                        where _lote=lote and _origen='solicitudes' loop
            fila := registro._fila;
            select * into strict solicitud from privado.solicitudes
            where sol_id=registro.dato->>'sol_id';
            causa := privado.validacion(solicitud.emp_id,solicitud.inicio,solicitud.fin,solicitud.sol_id);
            if (solicitud.estado='Aprobada' and causa<>'Viable')
               or causa is distinct from registro.dato->>'validacion' then
                raise check_violation using message = 'Solicitud incompatible con el ciclo';
            end if;
        end loop;

        -- La publicación y su recibo comparten la misma subtransacción.
        origen := 'lote';
        fila := 0;
        insert into privado.meta_carga
            (lote,workbook_sha256,empleados,areas,nomina,solicitudes,certificados,verificaciones)
        select lote,lote,(select count(*) from privado.empleados),
               (select count(distinct area) from privado.empleados),count(*),
               (select count(*) from privado.solicitudes),(select count(*) from privado.certificados),
               jsonb_build_object(
                   'recibos_conciliados',count(*),
                   'neto_q23',(sum(n.neto) filter (where n.periodo_id='2026-Q23'))::text,
                   'neto_q24',(sum(n.neto) filter (where n.periodo_id='2026-Q24'))::text,
                   'deposito',sum(n.neto)::text,'vales',sum(n.vales)::text,
                   'diff',sum(abs(n.neto-(r.dato->>'neto')::numeric))::numeric(14,2)::text
               )
        from privado.nomina n join staging.registros r
          on r._lote=lote and r._origen='nomina'
         and n.emp_id=r.dato->>'emp_id' and n.periodo_id=r.dato->>'periodo_id'
        having sum(n.neto) filter (where n.periodo_id='2026-Q23') = 118752.93
           and sum(n.neto) filter (where n.periodo_id='2026-Q24') = 270781.12
           and sum(n.neto) = 389534.05 and sum(n.vales) = 6000.00;
        if not found then
            raise check_violation using message = 'Totales de control distintos del libro certificado';
        end if;
    exception when integrity_constraint_violation or data_exception then
        insert into staging.rechazos(_lote,_origen,_fila,motivo)
        values(lote,origen,fila,sqlstate || ' · ' ||
               case when sqlstate='23514' then 'Control de integridad fallido'
                    else 'Formato o clave no válidos' end)
        on conflict (_lote,_origen,_fila) do nothing;
        return jsonb_build_object('ok',false,'origen',origen,'fila',fila,'causa',sqlstate);
    end;
    return jsonb_build_object('ok',true,'estado','cargado','lote',lote);
end;
$$;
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
    insert into privado.solicitudes(emp_id,area,inicio,fin,dias)
    values(persona.emp_id,persona.area,desde,hasta,privado.habiles(desde,hasta))
    returning sol_id into folio;
    return folio;
end;
$$;
create or replace function privado.resolver(folio text, aprobar boolean, razon text)
returns text language plpgsql volatile security definer set search_path = '' as $$
declare
    persona privado.sujeto := privado.contexto();
    solicitud privado.solicitudes;
    equipo text;
    resultado text;
begin
    if persona.emp_id is null or persona.rol not in ('supervisor','rh') then
        raise insufficient_privilege using message = 'Se requiere un responsable distinto al solicitante';
    end if;
    select s.area into equipo from privado.solicitudes s
    where s.sol_id=folio and s.emp_id<>persona.emp_id
      and (persona.rol='rh' or s.area=persona.area);
    if not found then
        raise insufficient_privilege using message = 'Sin acceso al folio';
    end if;
    if aprobar is null or razon is null or length(btrim(razon)) not between 1 and 240 then
        raise check_violation using message = 'Se requiere una decisión y un motivo de 1 a 240 caracteres';
    end if;
    perform privado.bloquear_area(equipo);
    select * into strict solicitud from privado.solicitudes s
    where s.sol_id=folio and s.area=equipo and s.emp_id<>persona.emp_id for update;
    if solicitud.estado <> 'Pendiente' then
        raise check_violation using message = 'El folio ya tiene resolución';
    end if;
    resultado := privado.validacion(solicitud.emp_id,solicitud.inicio,solicitud.fin,folio);
    if aprobar and resultado <> 'Viable' then
        raise check_violation using message = resultado;
    end if;
    update privado.solicitudes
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
    from privado.solicitudes s
    cross join privado.contexto() p
    where s.sol_id=folio and s.estado='Pendiente' and p.emp_id is not null
      and (p.emp_id=s.emp_id or p.rol='rh' or (p.rol='supervisor' and p.area=s.area));
$$;
create or replace view public.mi_perfil with (security_invoker=true) as
select emp_id,alias,area,rol from privado.empleados
where emp_id=(select (privado.contexto()).emp_id);
comment on view public.mi_perfil is 'Perfil efectivo de la sesión confirmada';
comment on column public.mi_perfil.emp_id is 'Clave vinculada al sujeto de la sesión';
comment on column public.mi_perfil.alias is 'Nombre de presentación';
comment on column public.mi_perfil.area is 'Área operativa de la sesión';
comment on column public.mi_perfil.rol is 'Perfil confirmado contra el padrón';

create or replace view public.recibos with (security_invoker=true) as
select n.emp_id,n.periodo_id,e.area,n.sueldo::text,n.aguinaldo::text,
       n.prima::text,n.vales::text,n.gravado::text,n.mensual::text,n.isr_bruto::text,
       n.subsidio::text,n.isr::text,n.sbc::text,n.cotizados,n.imss::text,n.neto::text
from privado.nomina n join privado.empleados e using (emp_id);
comment on view public.recibos is 'Nómina propia o de RH, importes exactos en MXN como texto';
comment on column public.recibos.emp_id is 'Titular del recibo';
comment on column public.recibos.periodo_id is 'Quincena de diciembre de 2026';
comment on column public.recibos.area is 'Área del titular';
comment on column public.recibos.sueldo is 'Importe ordinario en MXN';
comment on column public.recibos.aguinaldo is 'Gratificación proporcional en MXN';
comment on column public.recibos.prima is 'Prima vacacional anual en MXN';
comment on column public.recibos.vales is 'Despensa en MXN separada del depósito';
comment on column public.recibos.gravado is 'Base gravada de la quincena en MXN';
comment on column public.recibos.mensual is 'Base mensual del subsidio en MXN';
comment on column public.recibos.isr_bruto is 'ISR antes de subsidio en MXN';
comment on column public.recibos.subsidio is 'Crédito aplicado en MXN';
comment on column public.recibos.isr is 'Retención efectiva en MXN';
comment on column public.recibos.sbc is 'Salario base de cotización diario topado en MXN';
comment on column public.recibos.cotizados is 'Días naturales cotizados';
comment on column public.recibos.imss is 'Cuota obrera de la quincena en MXN';
comment on column public.recibos.neto is 'Depósito bancario en MXN sin vales';

create or replace view public.saldos with (security_invoker=true) as
with personal as (
    select emp_id,alias,area,ingreso,
           extract(year from age(date '2026-12-18',ingreso))::integer as anios
    from privado.empleados
), calendario as (
    select p.*,privado.derecho(p.anios) as derecho,
           coalesce((select sum(s.dias) from privado.solicitudes s
                     where s.emp_id=p.emp_id and s.estado='Aprobada'),0)::integer as aprobados
    from personal p
)
select c.*,derecho-aprobados as saldo from calendario c;
comment on view public.saldos is 'Disponibilidad del ciclo según los folios que ya se aprobaron';
comment on column public.saldos.emp_id is 'Titular del saldo';
comment on column public.saldos.alias is 'Nombre de presentación';
comment on column public.saldos.area is 'Área del titular';
comment on column public.saldos.ingreso is 'Inicio de la relación laboral';
comment on column public.saldos.anios is 'Aniversarios cumplidos a la fecha de corte';
comment on column public.saldos.derecho is 'Días de vacaciones del ciclo';
comment on column public.saldos.aprobados is 'Días hábiles ya autorizados';
comment on column public.saldos.saldo is 'Días disponibles sin descontar permisos pendientes';

create or replace view public.solicitudes with (security_invoker=true) as
-- El permiso de escritura se deniega por ACL (42501) antes de evaluar la fila.
select s.sol_id,s.emp_id,
       (select e.alias from privado.empleados e where e.emp_id=s.emp_id) as alias,
       s.area,s.inicio,s.fin,s.estado,s.dias,
       case when s.estado='Pendiente' then privado.estado_folio(s.sol_id)
            else s.validacion_cierre end as validacion,s.motivo,s.actualizado
from privado.solicitudes s;
comment on view public.solicitudes is 'Permisos visibles por titular, supervisor de área o RH';
comment on column public.solicitudes.sol_id is 'Folio del libro o UUID de la solicitud en línea';
comment on column public.solicitudes.emp_id is 'Clave de la persona solicitante';
comment on column public.solicitudes.alias is 'Nombre de presentación';
comment on column public.solicitudes.area is 'Área responsable de la cobertura';
comment on column public.solicitudes.inicio is 'Primera fecha del intervalo incluido';
comment on column public.solicitudes.fin is 'Última fecha del intervalo incluido';
comment on column public.solicitudes.estado is 'Pendiente, Aprobada o Rechazada';
comment on column public.solicitudes.dias is 'Días hábiles del permiso';
comment on column public.solicitudes.validacion is 'Viabilidad actual si está pendiente o diagnóstico al cierre';
comment on column public.solicitudes.motivo is 'Justificación de la decisión';
comment on column public.solicitudes.actualizado is 'Instante de alta o resolución';

create or replace view public.certificados with (security_invoker=true) as
select c.folio,c.emp_id,e.alias,c.area,c.curso,c.norma,c.horas,c.vence,
       c.vence-date '2026-12-18' as restan,
       case when c.vence<date '2026-12-18' then 'Vencida'
            when c.vence<=date '2026-12-18'+30 then 'Por vencer'
            else 'Vigente' end as alerta
from privado.certificados c join privado.empleados e using (emp_id);
comment on view public.certificados is 'Renovaciones internas de capacitación al corte fijo del ejercicio';
comment on column public.certificados.folio is 'Folio de la constancia DC-3';
comment on column public.certificados.emp_id is 'Clave del titular';
comment on column public.certificados.alias is 'Nombre de presentación';
comment on column public.certificados.area is 'Área del titular';
comment on column public.certificados.curso is 'Nombre de la capacitación';
comment on column public.certificados.norma is 'Referencia de seguridad del curso';
comment on column public.certificados.horas is 'Duración de la formación en horas';
comment on column public.certificados.vence is 'Fecha interna de renovación';
comment on column public.certificados.restan is 'Días hasta la renovación, negativos si venció';
comment on column public.certificados.alerta is 'Estado de renovación con umbral de treinta días';

create or replace view public.resumen_rh with (security_invoker=true) as
select (select count(*) from privado.empleados) as empleados,
       (select sum(neto)::numeric(14,2)::text from privado.nomina) as deposito,
       (select sum(neto)::numeric(14,2)::text from privado.nomina where periodo_id='2026-Q23') as neto_q23,
       (select sum(neto)::numeric(14,2)::text from privado.nomina where periodo_id='2026-Q24') as neto_q24,
       (select count(*) from privado.solicitudes where estado='Pendiente') as pendientes,
       (select count(*) from public.certificados where restan<=30) as alertas,
       (select sum(horas) from privado.certificados) as horas,
       (select max(actualizado) from privado.solicitudes) as actualizado
where (select (privado.contexto()).rol)='rh';
comment on view public.resumen_rh is 'Siete indicadores del contrato y último cambio operativo';
comment on column public.resumen_rh.empleados is 'Tamaño del padrón al corte';
comment on column public.resumen_rh.deposito is 'Depósito total sin vales en MXN';
comment on column public.resumen_rh.neto_q23 is 'Depósito de la primera quincena en MXN';
comment on column public.resumen_rh.neto_q24 is 'Depósito de la segunda quincena en MXN';
comment on column public.resumen_rh.pendientes is 'Permisos pendientes de decisión';
comment on column public.resumen_rh.alertas is 'Constancias vencidas o a treinta días de renovar';
comment on column public.resumen_rh.horas is 'Horas de formación acumuladas';
comment on column public.resumen_rh.actualizado is 'Instante del cambio de solicitud más reciente';

create or replace view public.cobertura with (security_invoker=true) as
with agenda as (
    select date '2026-12-21' + i as fecha
    from generate_series(0,date '2027-01-29'-date '2026-12-21') i
    where privado.habiles(date '2026-12-21'+i,date '2026-12-21'+i)=1
), equipos as (
    select area,count(*)::integer as plantilla from privado.empleados group by area
), medidas as (
    select e.area,a.fecha,e.plantilla,
           (select count(distinct s.emp_id)::integer from privado.solicitudes s
            where s.area=e.area and s.estado='Aprobada' and a.fecha between s.inicio and s.fin) as ausentes
    from equipos e cross join agenda a
    where (select (privado.contexto()).rol) in ('supervisor','rh')
)
select m.*,plantilla-ausentes as presentes,1 as minimo,plantilla-ausentes-1 as margen
from medidas m;
comment on view public.cobertura is 'Cobertura operativa por área y día hábil, mínimo de una persona';
comment on column public.cobertura.area is 'Equipo operativo';
comment on column public.cobertura.fecha is 'Día hábil del calendario';
comment on column public.cobertura.plantilla is 'Total de personas del equipo';
comment on column public.cobertura.ausentes is 'Titulares con permiso aprobado ese día';
comment on column public.cobertura.presentes is 'Personas disponibles para operar';
comment on column public.cobertura.minimo is 'Personas requeridas por área y día';
comment on column public.cobertura.margen is 'Disponibilidad restante sobre el mínimo';

create or replace view public.cola_rh with (security_invoker=true) as
with alertas as (
    select case when restan<0 then 1 else 3 end as prioridad,'DC-3'::text as tipo,
           folio,emp_id,area,vence as fecha,alerta || ' · ' || curso as detalle
    from public.certificados where restan<=30
    union all
    select case when validacion='Viable' then 4 else 2 end,'Vacaciones',
           sol_id,emp_id,area,inicio,validacion
    from public.solicitudes where estado='Pendiente'
)
select * from alertas where (select (privado.contexto()).rol)='rh'
order by prioridad,fecha,folio limit 8;
comment on view public.cola_rh is 'Ocho alertas por gravedad, fecha y folio sin completar con filas vacías';
comment on column public.cola_rh.prioridad is 'Orden de atención ascendente de uno a cuatro';
comment on column public.cola_rh.tipo is 'Origen de la alerta de vacaciones o capacitación';
comment on column public.cola_rh.folio is 'Identificador del permiso o de la constancia';
comment on column public.cola_rh.emp_id is 'Clave del titular de la alerta';
comment on column public.cola_rh.area is 'Área responsable de la atención';
comment on column public.cola_rh.fecha is 'Inicio del permiso o fecha de renovación';
comment on column public.cola_rh.detalle is 'Motivo de la alerta o curso por renovar';

revoke all on all functions in schema privado from public,anon,authenticated;
revoke all on function public.mis_canales(), public.solicitar_vacaciones(date,date),
    public.resolver_solicitud_vacaciones(text,boolean,text) from public,anon,authenticated;
grant execute on function privado.cargar(text,jsonb),privado.calcular_nomina(),
    privado.registrar(),privado.avisar(),privado.validacion(text,date,date,text),
    privado.habiles(date,date),privado.derecho(integer) to service_role;
grant execute on function privado.contexto(),privado.derecho(integer),
    privado.habiles(date,date),privado.estado_folio(text),
    privado.solicitar(date,date),privado.resolver(text,boolean,text),
    public.mis_canales(), public.solicitar_vacaciones(date,date),
    public.resolver_solicitud_vacaciones(text,boolean,text) to authenticated;
revoke all on public.mi_perfil,public.recibos,public.saldos,public.solicitudes,
    public.certificados,public.resumen_rh,public.cobertura,public.cola_rh
    from public,anon,authenticated;
grant select on public.mi_perfil,public.recibos,public.saldos,public.solicitudes,
    public.certificados,public.resumen_rh,public.cobertura,public.cola_rh to authenticated;

-- PG17 desechable puede carecer de los servicios o incluir solo sus tablas mínimas.
drop function privado.bases_laborales(),privado.numero(text),privado.fecha(text),privado.periodo(text);
drop table public.areas_cobertura,public.dias_festivos,public.tarifa_isr_quincenal,public.tabla_vacaciones_lft,public.parametros_ley;
notify pgrst,'reload schema';
