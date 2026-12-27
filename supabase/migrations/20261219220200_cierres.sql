set local lock_timeout='5s';
set local statement_timeout='30s';
-- Ensayo local, en transacción. Los cierres documentados se separan de las proyecciones.
create domain privado.rh_monto as numeric
  check (value >= 0 and value < 1e15 and value = round(value,2));
create domain privado.rh_texto as text
  check (length(value) between 1 and 256 and btrim(value)=value
         and value !~ '^[=+@-]' and value !~ '[[:cntrl:]]');

create table privado.rh_pagos (
  folio privado.rh_texto primary key, clave text not null references public.tbl_empleados(emp_id),
  fecha date not null, bruto privado.rh_monto not null, isr privado.rh_monto not null,
  imss privado.rh_monto not null, vivienda privado.rh_monto, otros privado.rh_monto not null,
  neto privado.rh_monto not null, control text not null check(control='Válido'),
  check (bruto = isr+imss+coalesce(vivienda,0)+otros+neto)
);
comment on table privado.rh_pagos is 'Depósitos documentados. Vivienda sin dato y retención cero se distinguen.';
create table privado.rh_vacaciones (
  folio privado.rh_texto primary key, clave text not null references public.tbl_empleados(emp_id),
  inicio date not null, fin date not null, dias integer not null, ciclo date not null,
  control text not null check(control='Válido'), nota privado.rh_texto,
  check(ciclo<=inicio and dias between 1 and fin-inicio+1)
);
comment on table privado.rh_vacaciones is 'Días ya disfrutados a partir de comprobantes, por ciclo y persona.';
create table privado.rh_salarios (
  folio privado.rh_texto primary key, clave text not null references public.tbl_empleados(emp_id),
  fecha date not null, sd privado.rh_monto not null check(sd>0), sbc privado.rh_monto not null check(sbc>0),
  motivo text not null check(motivo in ('Alta','Cambio')), documento privado.rh_texto not null,
  acuse privado.rh_texto not null, recibido date not null check(recibido>=fecha),
  resultado text not null check(resultado='Operado'), constancia privado.rh_texto not null,
  control text not null check(control=resultado), unique(clave,fecha)
);
comment on table privado.rh_salarios is 'Movimientos operados con acuse y constancia. Uso interno de RH.';
create table privado.rh_creditos (
  folio privado.rh_texto primary key, clave text not null references public.tbl_empleados(emp_id),
  instituto text not null check(instituto in ('Infonavit','Fonacot')),
  desde date not null, hasta date not null check(hasta>=desde), tipo text not null,
  factor numeric check(factor>=0 and factor<1e15), aviso privado.rh_texto not null,
  esperado privado.rh_monto not null, retenido privado.rh_monto not null,
  diferencia privado.rh_monto not null check(diferencia=0 and esperado=retenido),
  control text not null check(control='Cuadra'),
  check((tipo='Suspensión' and coalesce(factor,0)=0 and esperado=0)
        or (tipo in ('Cuota','Porcentaje','Factor') and coalesce(factor,0)>0))
);
comment on table privado.rh_creditos is 'Retenciones conciliadas por instituto y periodo. Uso interno de RH.';
create table privado.rh_patronal (
  folio privado.rh_texto primary key, concepto text not null check(concepto in ('ISN','IMSS')),
  entidad privado.rh_texto not null, desde date not null, hasta date not null check(hasta>=desde),
  referencia privado.rh_texto not null, base privado.rh_monto not null check(base>0),
  tasa numeric not null check(tasa>0 and tasa<=1), fuente privado.rh_texto not null,
  calculado privado.rh_monto not null, enterado privado.rh_monto not null,
  control text not null check(control='Cuadra'), check(round(base*tasa,2)=calculado and calculado=enterado)
);
comment on table privado.rh_patronal is 'Importes patronales por entidad y referencia. No se imputan al trabajador.';

do $$
declare t text; filtro text;
begin
  foreach t in array array['rh_pagos','rh_vacaciones','rh_salarios','rh_creditos','rh_patronal'] loop
    execute format('alter table privado.%I enable row level security',t);
    execute format('alter table privado.%I force row level security',t);
    execute format('revoke all on table privado.%I from public,anon,authenticated,service_role',t);
    execute format('grant select on table privado.%I to authenticated',t);
    execute format('grant select,insert on table privado.%I to service_role',t);
    execute format('create unique index on privado.%I (lower(folio))',t);
    if t <> 'rh_patronal' then
      execute format('create index on privado.%I (clave)',t);
    end if;
    filtro := '(select (privado.contexto()).rol)=''rh''';
    if t in ('rh_pagos','rh_vacaciones') then
      filtro := filtro || ' or clave=(select (privado.contexto()).emp_id)';
    end if;
    execute format('create policy lectura on privado.%I for select to authenticated using (%s)',t,filtro);
  end loop;
end $$;
-- El dueño local de la función no tiene LOGIN ni BYPASSRLS. La vista solo comparte la suma.
create policy sumar_cierres on privado.rh_vacaciones for select to current_user using(true);
create function privado.dias_cerrados(persona text) returns integer
language sql stable security definer set search_path='' as $$
  with actor as materialized (select (privado.contexto()).*)
  select coalesce(sum(v.dias),0)::int
    from privado.rh_vacaciones v join public.tbl_empleados e on e.emp_id=v.clave cross join actor a
    where v.clave=persona and privado.fecha('Corte')>=v.ciclo
      and privado.fecha('Corte')<(v.ciclo+interval '1 year')::date and
      (a.emp_id=persona or a.rol='rh' or (a.rol='supervisor' and a.area=e.area)
        or current_setting('role')='service_role');
$$;
revoke all on function privado.dias_cerrados(text) from public,anon,authenticated;
grant execute on function privado.dias_cerrados(text) to authenticated,service_role;
comment on function privado.dias_cerrados(text) is 'Total del ciclo visible al titular, al supervisor de su área y a RH.';

create or replace function privado.validacion(persona text, desde date, hasta date, excluir text)
returns text language plpgsql stable security invoker set search_path = '' as $$
declare
    equipo text;
    derecho integer;
    dias integer;
    usados integer;
begin
    if privado.fecha('DesdeVac') is null or privado.fecha('HastaVac') is null or desde is null or hasta is null or desde < privado.fecha('DesdeVac')
       or hasta > privado.fecha('HastaVac') or hasta < desde then
        return 'Revisar fechas';
    end if;
    select e.area,privado.derecho(extract(year from age(privado.fecha('Corte'),e.ingreso))::integer)
    into strict equipo,derecho
    from public.tbl_empleados e where e.emp_id=persona;
    if derecho is null or derecho < 1 then
        return 'Antigüedad';
    end if;
    dias := privado.habiles(desde,hasta);
    if dias < 1 then
        return 'Revisar fechas';
    end if;
    select coalesce(sum(s.dias),0) into usados
    from public.tbl_solicitudes_vac s
    where s.emp_id=persona and s.estado='Aprobada' and s.sol_id is distinct from excluir;
    if usados+privado.dias_cerrados(persona)+dias > derecho then
        return 'Sin saldo';
    end if;
    if exists (
        select from public.tbl_solicitudes_vac s where s.emp_id=persona
          and s.estado in ('Aprobada','Pendiente') and s.sol_id is distinct from excluir
          and s.inicio <= hasta and s.fin >= desde
    ) then
        return 'Solapada';
    end if;
    if exists (
        select from generate_series(0,hasta-desde) d
        where privado.habiles(desde+d,desde+d)=1 and (
          select count(*) from public.tbl_empleados e where e.area=equipo and e.emp_id<>persona and not exists(
            select from public.tbl_solicitudes_vac s where s.emp_id=e.emp_id and s.estado='Aprobada' and desde+d between s.inicio and s.fin
          )
        ) < (select a.minimo_presentes from public.areas_cobertura a where a.area=equipo)
    ) then
        return 'Cobertura';
    end if;
    return 'Viable';
end;
$$;
create or replace view public.saldos with (security_invoker=true) as
with personal as (
    select emp_id,alias,area,ingreso,
           extract(year from age(privado.fecha('Corte'),ingreso))::integer as anios
    from public.tbl_empleados
), calendario as (
    select p.*,privado.derecho(p.anios) as derecho,
           coalesce((select sum(s.dias) from public.tbl_solicitudes_vac s
                     where s.emp_id=p.emp_id and s.estado='Aprobada'),0)::integer as aprobados
    from personal p
)
select c.*,derecho-aprobados-privado.dias_cerrados(c.emp_id) as saldo from calendario c;

comment on column public.saldos.saldo is 'Derecho menos días aprobados y días ya disfrutados del ciclo, sin restar pendientes.';
comment on column privado.rh_pagos.folio is 'Identificador único del comprobante de origen';
comment on column privado.rh_pagos.clave is 'Identificador interno de la persona titular';
comment on column privado.rh_pagos.fecha is 'Fecha efectiva del movimiento';
comment on column privado.rh_pagos.bruto is 'Percepciones en MXN antes de retenciones';
comment on column privado.rh_pagos.isr is 'Impuesto sobre la renta retenido en MXN';
comment on column privado.rh_pagos.imss is 'Cuota obrera retenida en MXN';
comment on column privado.rh_pagos.vivienda is 'Retención de vivienda en MXN. Nulo si se desconoce, cero si no se retuvo';
comment on column privado.rh_pagos.otros is 'Otras deducciones en MXN';
comment on column privado.rh_pagos.neto is 'Depósito acreditado en MXN, excluye vales';
comment on column privado.rh_pagos.control is 'Resultado validado del comprobante';
comment on column privado.rh_vacaciones.folio is 'Identificador único del comprobante de origen';
comment on column privado.rh_vacaciones.clave is 'Identificador interno de la persona titular';
comment on column privado.rh_vacaciones.inicio is 'Primer día de ausencia';
comment on column privado.rh_vacaciones.fin is 'Último día de ausencia inclusivo';
comment on column privado.rh_vacaciones.dias is 'Días hábiles disfrutados, sin reservas pendientes';
comment on column privado.rh_vacaciones.ciclo is 'Aniversario que inicia el ciclo vacacional';
comment on column privado.rh_vacaciones.control is 'Resultado validado del comprobante';
comment on column privado.rh_vacaciones.nota is 'Observación opcional del cierre';
comment on column privado.rh_salarios.folio is 'Identificador único del comprobante de origen';
comment on column privado.rh_salarios.clave is 'Identificador interno de la persona titular';
comment on column privado.rh_salarios.fecha is 'Fecha efectiva del movimiento';
comment on column privado.rh_salarios.sd is 'Salario diario vigente en MXN';
comment on column privado.rh_salarios.sbc is 'Salario base de cotización diario en MXN';
comment on column privado.rh_salarios.motivo is 'Alta inicial o cambio salarial';
comment on column privado.rh_salarios.documento is 'Referencia interna del movimiento';
comment on column privado.rh_salarios.acuse is 'Folio de recepción del movimiento';
comment on column privado.rh_salarios.recibido is 'Fecha del acuse';
comment on column privado.rh_salarios.resultado is 'Confirmación de que el movimiento fue operado';
comment on column privado.rh_salarios.constancia is 'Referencia al documento probatorio privado';
comment on column privado.rh_salarios.control is 'Resultado validado del comprobante';
comment on column privado.rh_creditos.folio is 'Identificador único del comprobante de origen';
comment on column privado.rh_creditos.clave is 'Identificador interno de la persona titular';
comment on column privado.rh_creditos.instituto is 'Instituto acreedor';
comment on column privado.rh_creditos.desde is 'Inicio inclusivo de la vigencia';
comment on column privado.rh_creditos.hasta is 'Fin inclusivo de la vigencia';
comment on column privado.rh_creditos.tipo is 'Modalidad de descuento o suspensión';
comment on column privado.rh_creditos.factor is 'Coeficiente según el aviso y el tipo de descuento';
comment on column privado.rh_creditos.aviso is 'Identificador del aviso de descuento';
comment on column privado.rh_creditos.esperado is 'Retención que corresponde al aviso en MXN';
comment on column privado.rh_creditos.retenido is 'Retención efectuada en MXN';
comment on column privado.rh_creditos.diferencia is 'Diferencia de conciliación en MXN, debe ser cero';
comment on column privado.rh_creditos.control is 'Resultado validado del comprobante';
comment on column privado.rh_patronal.folio is 'Identificador único del comprobante de origen';
comment on column privado.rh_patronal.concepto is 'Contribución patronal de la empresa';
comment on column privado.rh_patronal.entidad is 'Entidad asociada al pago patronal';
comment on column privado.rh_patronal.desde is 'Inicio inclusivo de la vigencia';
comment on column privado.rh_patronal.hasta is 'Fin inclusivo de la vigencia';
comment on column privado.rh_patronal.referencia is 'Referencia de liquidación';
comment on column privado.rh_patronal.base is 'Base gravada en MXN';
comment on column privado.rh_patronal.tasa is 'Tasa como fracción entre cero y uno';
comment on column privado.rh_patronal.fuente is 'Fundamento de la tasa efectiva';
comment on column privado.rh_patronal.calculado is 'Importe calculado en MXN al centavo';
comment on column privado.rh_patronal.enterado is 'Importe pagado por la empresa en MXN';
comment on column privado.rh_patronal.control is 'Resultado validado del comprobante';
