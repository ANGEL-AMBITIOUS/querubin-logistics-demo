-- Querubín Logistics: one transaction, preserve object identities, decisions and ledger.
set local lock_timeout='5s';
set local statement_timeout='45s';
select pg_advisory_xact_lock(46173,1);
comment on schema privado is 'Querubín Logistics · identidad y funciones no expuestas';
create table public.parametros_ley (
 clave text primary key, valor numeric(18,8), fecha date, texto text,
 concepto text not null, fuente text not null, vigencia date not null, origen text not null unique,
 check (num_nonnulls(valor,fecha,texto)=1),check(valor>0 and valor<'Infinity'::numeric),check(btrim(texto)<>'')
);
create table public.areas_cobertura(area text primary key, minimo_presentes integer not null check(minimo_presentes>=1));
create table public.dias_festivos(fecha date primary key,nombre text not null check(btrim(nombre)<>''));
create table public.tarifa_isr_quincenal(
 tramo integer primary key check(tramo>0),limite_inferior numeric(14,2) not null unique check(limite_inferior>0),
 limite_superior numeric(14,2) check(limite_superior>=limite_inferior),cuota_fija numeric(14,2) not null check(cuota_fija>=0),
 tasa_marginal numeric(12,8) not null check(tasa_marginal between 0 and 1),fuente text not null,
 exclude using gist(numrange(limite_inferior,limite_superior,'[]') with &&)
);
create table public.tabla_vacaciones_lft(
 anios_desde integer primary key check(anios_desde>0),anios_hasta integer not null check(anios_hasta>=anios_desde),
 dias_ley integer not null check(dias_ley>0),exclude using gist(int4range(anios_desde,anios_hasta,'[]') with &&)
);
-- Parametros_Ley B6:F28, B31:E41, B44:D52, H6:J10, H44:I48 and J14:J41.
insert into public.parametros_ley values
    ('Corte', null, '2026-12-18', null, 'Fecha de revisión', 'Escenario', '2026-01-01', 'Parametros_Ley!C6'),
    ('Udiaria', 117.31, null, null, 'UMA diaria', 'INEGI', '2026-02-01', 'Parametros_Ley!C7'),
    ('Umensual', 3566.22, null, null, 'UMA mensual', 'INEGI', '2026-02-01', 'Parametros_Ley!C8'),
    ('Uanual', 42794.64, null, null, 'UMA anual', 'INEGI', '2026-02-01', 'Parametros_Ley!C9'),
    ('Minimo', 315.04, null, null, 'Salario diario', 'CONASAMI', '2026-01-01', 'Parametros_Ley!C10'),
    ('DiasAnio', 365, null, null, 'Días del año', 'Escenario', '2026-01-01', 'Parametros_Ley!C11'),
    ('DiasPago', 15, null, null, 'Días de sueldo', 'Escenario', '2026-01-01', 'Parametros_Ley!C12'),
    ('DiasAgui', 15, null, null, 'Aguinaldo', 'LFT', '2026-01-01', 'Parametros_Ley!C13'),
    ('TasaPrima', 0.25, null, null, 'Prima vacacional', 'LFT', '2026-01-01', 'Parametros_Ley!C14'),
    ('ExAgui', 30, null, null, 'UMA exentas', 'LISR', '2026-01-01', 'Parametros_Ley!C15'),
    ('ExPrima', 15, null, null, 'UMA exentas', 'LISR', '2026-01-01', 'Parametros_Ley!C16'),
    ('LimSub', 11492.66, null, null, 'Umbral mensual', 'DOF · subsidio para el empleo 2026', '2026-01-01', 'Parametros_Ley!C17'),
    ('TasaSub', 0.1502, null, null, 'Subsidio', 'DOF · subsidio para el empleo 2026', '2026-01-01', 'Parametros_Ley!C18'),
    ('MesSub', 30.4, null, null, 'Divisor mensual', 'DOF · subsidio para el empleo 2026', '2026-01-01', 'Parametros_Ley!C19'),
    ('TopeSBC', 25, null, null, 'UMA por día', 'LSS', '2026-01-01', 'Parametros_Ley!C20'),
    ('CuotaBase', 0.02375, null, null, 'Tasa obrera', 'LSS', '2026-01-01', 'Parametros_Ley!C21'),
    ('UmbralEM', 3, null, null, 'UMA por día', 'LSS', '2026-01-01', 'Parametros_Ley!C22'),
    ('CuotaExtra', 0.004, null, null, 'Excedente', 'LSS', '2026-01-01', 'Parametros_Ley!C23'),
    ('Monedero', 300, null, null, 'Vales por pago', 'Escenario', '2026-01-01', 'Parametros_Ley!C24'),
    ('Cobertura', 1, null, null, 'Mínimo del área', 'Escenario', '2026-01-01', 'Parametros_Ley!C25'),
    ('AlertaDias', 30, null, null, 'Aviso en días', 'Escenario', '2026-01-01', 'Parametros_Ley!C26'),
    ('Plantilla', 10, null, null, 'Personas', 'Escenario', '2026-01-01', 'Parametros_Ley!C27'),
    ('PrimerAnio', 12, null, null, 'Días al año', 'LFT', '2026-01-01', 'Parametros_Ley!C28'),
    ('Bloque', 5, null, null, 'Años por bloque desde el sexto aniversario.', 'LFT art. 76', '2026-01-01', 'Parametros_Ley!C44'),
    ('Qordinaria', null, null, '2026-Q23', 'Sueldo ordinario de diciembre.', 'Escenario', '2026-01-01', 'Parametros_Ley!C45'),
    ('Qextra', null, null, '2026-Q24', 'Cierre proyectado con prima y aguinaldo.', 'Escenario', '2026-01-01', 'Parametros_Ley!C46'),
    ('DiasMes', 31, null, null, 'Cotización del mes natural, LSS art. 29.', 'LSS art. 29', '2026-01-01', 'Parametros_Ley!C47'),
    ('SubQuincena', 264.3, null, null, 'Tope por quincena, sin devolución en efectivo.', 'DOF · subsidio para el empleo 2026', '2026-01-01', 'Parametros_Ley!C48'),
    ('DesdeVac', null, '2026-12-21', null, 'Inicio de la ventana de solicitudes.', 'Escenario', '2026-01-01', 'Parametros_Ley!C51'),
    ('HastaVac', null, '2027-01-29', null, 'Fin de la ventana con feriados revisados.', 'Escenario', '2026-01-01', 'Parametros_Ley!C52'),
    ('Centavo', 0.01, null, null, 'MXN', 'Escenario', '2026-01-01', 'Parametros_Ley!I44'),
    ('MesesAnio', 12, null, null, 'Meses por año', 'Escenario', '2026-01-01', 'Parametros_Ley!I45'),
    ('AnioBase', 2026, null, null, 'Año de nómina', 'Escenario', '2026-01-01', 'Parametros_Ley!I46'),
    ('MesBase', 12, null, null, 'Mes de nómina', 'Escenario', '2026-01-01', 'Parametros_Ley!I47'),
    ('CamposTramo', 3, null, null, 'Datos por tramo', 'Escenario', '2026-01-01', 'Parametros_Ley!I48');
insert into public.areas_cobertura values
    ('Sector A', 1),
    ('Sector B', 1),
    ('Sector C', 1),
    ('Sector D', 1),
    ('Sector E', 1);
insert into public.dias_festivos values
    ('2026-12-25', 'Navidad'),
    ('2027-01-01', 'Año Nuevo');
insert into public.tarifa_isr_quincenal values
    (1, 0.01, 416.7, 0, 0.0192, 'SAT · Anexo 8 RMF 2026 B.IV · DOF 28/12/2025'),
    (2, 416.71, 3537.15, 7.95, 0.064, 'SAT · Anexo 8 RMF 2026 B.IV · DOF 28/12/2025'),
    (3, 3537.16, 6216.15, 207.75, 0.1088, 'SAT · Anexo 8 RMF 2026 B.IV · DOF 28/12/2025'),
    (4, 6216.16, 7225.95, 499.2, 0.16, 'SAT · Anexo 8 RMF 2026 B.IV · DOF 28/12/2025'),
    (5, 7225.96, 8651.4, 660.75, 0.1792, 'SAT · Anexo 8 RMF 2026 B.IV · DOF 28/12/2025'),
    (6, 8651.41, 17448.75, 916.2, 0.2136, 'SAT · Anexo 8 RMF 2026 B.IV · DOF 28/12/2025'),
    (7, 17448.76, 27501.6, 2795.25, 0.2352, 'SAT · Anexo 8 RMF 2026 B.IV · DOF 28/12/2025'),
    (8, 27501.61, 52505.25, 5159.7, 0.3, 'SAT · Anexo 8 RMF 2026 B.IV · DOF 28/12/2025'),
    (9, 52505.26, 70006.95, 12660.75, 0.32, 'SAT · Anexo 8 RMF 2026 B.IV · DOF 28/12/2025'),
    (10, 70006.96, 210020.7, 18261.3, 0.34, 'SAT · Anexo 8 RMF 2026 B.IV · DOF 28/12/2025'),
    (11, 210020.71, null, 65866.05, 0.35, 'SAT · Anexo 8 RMF 2026 B.IV · DOF 28/12/2025');
insert into public.tabla_vacaciones_lft values
    (1, 1, 12),
    (2, 2, 14),
    (3, 3, 16),
    (4, 4, 18),
    (5, 5, 20),
    (6, 10, 22),
    (11, 15, 24),
    (16, 20, 26),
    (21, 25, 28),
    (26, 30, 30),
    (31, 35, 32),
    (36, 40, 34),
    (41, 45, 36),
    (46, 50, 38),
    (51, 55, 40),
    (56, 60, 42),
    (61, 65, 44),
    (66, 70, 46),
    (71, 75, 48),
    (76, 80, 50),
    (81, 85, 52),
    (86, 90, 54),
    (91, 95, 56),
    (96, 100, 58);
-- Existing dependencies follow the OIDs. Do not recreate the operational rows.
alter table privado.empleados set schema public;
alter table public.empleados rename to tbl_empleados;
alter table privado.nomina set schema public;
alter table public.nomina rename to tbl_nomina_quincenal;
alter table privado.solicitudes rename to tbl_solicitudes_vac;
alter table privado.tbl_solicitudes_vac set schema public;
alter table privado.certificados rename to tbl_certificados;
alter table privado.tbl_certificados set schema public;
alter table privado.auditoria set schema public;
alter table public.auditoria rename to tbl_auditoria;
alter table public.tbl_auditoria rename column evento_id to id;
alter table privado.meta_carga set schema public;
drop policy bitacora_sin_cliente on public.tbl_auditoria;
drop policy lotes_sin_cliente on public.meta_carga;
-- Rebuild dependent projections, not the certificates. Preserve their public API types.
drop view public.cola_rh;
drop view public.resumen_rh;
drop view public.certificados;
alter table public.tbl_certificados alter column horas type integer using horas::integer;
alter table public.tbl_empleados drop constraint empleados_area_check,
 add constraint empleados_area_fk foreign key(area) references public.areas_cobertura(area) not valid,
 add column anios integer,add column derecho integer,add column laborados integer,
 add column factor numeric(18,10),add column sbc numeric(14,2);
alter table public.tbl_empleados validate constraint empleados_area_fk;
alter table public.tbl_nomina_quincenal add column area text, add column tramo integer;
-- The sole source of the additional snapshot columns is the immutable raw batch.
update public.tbl_empleados e set anios=(r.dato->>'anios')::int,derecho=(r.dato->>'derecho')::int,
 laborados=(r.dato->>'laborados')::int,factor=(r.dato->>'factor')::numeric,sbc=(r.dato->>'sbc')::numeric
 from staging.registros r where r._origen='empleados' and e.emp_id=r.dato->>'emp_id';
update public.tbl_nomina_quincenal n set area=r.dato->>'area',tramo=(r.dato->>'tramo')::int
 from staging.registros r where r._origen='nomina' and n.emp_id=r.dato->>'emp_id' and n.periodo_id=r.dato->>'periodo_id';
alter table public.tbl_empleados alter column anios set not null,alter column derecho set not null,
 alter column laborados set not null,alter column factor set not null,alter column sbc set not null,
 add constraint empleados_bases check (anios>=0 and derecho>=0 and laborados>0 and factor>=1 and sbc>0) not valid;
alter table public.tbl_empleados validate constraint empleados_bases;
alter table public.tbl_nomina_quincenal alter column area set not null,alter column tramo set not null,
 drop constraint nomina_emp_id_fkey,add constraint nomina_persona_fk foreign key(emp_id,area) references public.tbl_empleados(emp_id,area) not valid,
 add constraint nomina_tramo_fk foreign key(tramo) references public.tarifa_isr_quincenal(tramo) not valid,
 add constraint nomina_no_negativos check(isr>=0 and neto>=0 and subsidio>=0) not valid;
alter table public.tbl_nomina_quincenal validate constraint nomina_tramo_fk;
alter table public.tbl_nomina_quincenal validate constraint nomina_persona_fk;
alter table public.tbl_nomina_quincenal validate constraint nomina_no_negativos;
create index nomina_persona on public.tbl_nomina_quincenal(emp_id,area);
create index nomina_tramo on public.tbl_nomina_quincenal(tramo);
-- One existing email identity plus at most one explicitly authorized Google identity per employee.
alter table privado.identidades drop constraint identidades_emp_id_key,
 add column proveedor text not null default 'email' check(proveedor in ('email','google')),
 add column correo_google text,add unique(emp_id,proveedor),
 add constraint origen_vinculo check((proveedor='google')=(correo_google is not null));
create table privado.correos_autorizados(
 email text primary key check(email=lower(btrim(email)) and email ~ '^[^[:space:]@]+@[^[:space:]@]+$'),
 emp_id text not null references public.tbl_empleados(emp_id),rol text not null check(rol in ('empleado','supervisor','rh')),
 activo boolean not null default true,creado_en timestamptz not null default now()
);
create index autorizados_persona on privado.correos_autorizados(emp_id);
create unique index autorizados_activos on privado.correos_autorizados(emp_id) where activo;
alter table privado.correos_autorizados enable row level security;
alter table privado.correos_autorizados force row level security;
revoke all on privado.correos_autorizados from public,anon,authenticated;
create policy correos_sin_cliente on privado.correos_autorizados as restrictive for all to anon,authenticated using(false) with check(false);
do $$ declare t text;
begin
 foreach t in array array['areas_cobertura','parametros_ley','dias_festivos','tarifa_isr_quincenal','tabla_vacaciones_lft'] loop
  execute format('alter table public.%I enable row level security',t);
  execute format('alter table public.%I force row level security',t);
  execute format('revoke all on public.%I from public,anon,authenticated',t);
  execute format('grant select on public.%I to authenticated',t);
  execute format('grant all on public.%I to service_role',t);
  execute format('create policy sesion_vigente on public.%I for select to authenticated using ((select (privado.contexto()).emp_id) is not null)',t);
 end loop;
 if not (select rolbypassrls from pg_roles where rolname=current_user) then
  foreach t in array array['public.areas_cobertura','public.parametros_ley','public.dias_festivos','public.tarifa_isr_quincenal','public.tabla_vacaciones_lft','public.tbl_nomina_quincenal','public.tbl_certificados','public.tbl_auditoria','public.meta_carga','staging.registros'] loop
    execute format('create policy lectura_propietario on %s for select to current_user using ((select auth.uid()) is not null)',t);
  end loop;
  alter policy directorio_propietario on public.tbl_empleados using ((select auth.uid()) is not null or pg_trigger_depth()>0);
  alter policy sesion_propietario on privado.identidades using ((select auth.uid()) is not null or pg_trigger_depth()>0);
  create policy oauth_propietario on privado.correos_autorizados for select to current_user using ((select auth.uid()) is not null or pg_trigger_depth()>0);
  create policy vinculo_propietario on privado.identidades for insert to current_user with check(pg_trigger_depth()>0 and proveedor='google');
 end if;
end $$;
create policy historial_rh on public.tbl_auditoria for select to authenticated using ((select (privado.contexto()).rol)='rh');
create policy lote_rh on public.meta_carga for select to authenticated using ((select (privado.contexto()).rol)='rh');
revoke all on public.tbl_empleados,public.tbl_nomina_quincenal,public.tbl_solicitudes_vac,public.tbl_certificados,public.tbl_auditoria,public.meta_carga from public,anon,authenticated;
grant select(emp_id,alias,area,rol,ingreso,anios,derecho,laborados,factor,sbc) on public.tbl_empleados to authenticated;
grant select(emp_id,area,periodo_id,tramo,sueldo,aguinaldo,prima,vales,gravado,mensual,isr_bruto,subsidio,isr,sbc,cotizados,imss,neto) on public.tbl_nomina_quincenal to authenticated;
grant select on public.tbl_solicitudes_vac,public.tbl_certificados,public.tbl_auditoria,public.meta_carga to authenticated;

create or replace function privado.contexto() returns privado.sujeto
language plpgsql stable security definer set search_path='' as $$
declare claims jsonb:=(select auth.jwt()); sujeto privado.sujeto;
begin
 if claims->>'role' is distinct from 'authenticated' or claims->'is_anonymous' is distinct from 'false'::jsonb
    or pg_input_is_valid(claims->>'sub','uuid') is not true or pg_input_is_valid(claims->>'session_id','uuid') is not true then return null; end if;
 select e.emp_id,e.area,e.rol into sujeto from privado.identidades i join public.tbl_empleados e using(emp_id)
 join auth.sessions s on s.user_id=i.usuario_id and s.id=(claims->>'session_id')::uuid
 where i.usuario_id=(select auth.uid()) and claims->'app_metadata'->>'role'=e.rol
   and (s.not_after is null or s.not_after>statement_timestamp())
   and (i.proveedor='email' or exists(select from privado.correos_autorizados c where c.email=i.correo_google and c.emp_id=e.emp_id and c.rol=e.rol and c.activo));
 return sujeto;
end $$;
create function privado.vincular_oauth_autorizado() returns trigger language plpgsql security definer set search_path='' as $$
declare correo text; persona text; perfil text; enlace boolean:=tg_table_name='identities';
begin
 if enlace then
  if new.provider is distinct from 'google' then return new;end if;
  correo:=lower(new.identity_data->>'email');
  if new.identity_data->>'email_verified' is distinct from 'true' then raise exception using errcode='42501',message='correo_no_autorizado';end if;
 else
  if new.raw_app_meta_data->>'provider' is distinct from 'google' then return new;end if;
  correo:=lower(new.email);
 end if;
 select c.emp_id,c.rol into persona,perfil from privado.correos_autorizados c join public.tbl_empleados e on e.emp_id=c.emp_id and e.rol=c.rol
 where c.email=correo and c.activo;
 if not found then raise exception using errcode='42501',message='correo_no_autorizado';end if;
 if enlace then
  if not exists(select from privado.identidades i where i.usuario_id=new.user_id and i.emp_id=persona and i.proveedor='google' and i.correo_google=correo) then
    raise exception using errcode='42501',message='correo_no_autorizado';end if;
 elsif tg_when='BEFORE' then
  new.raw_app_meta_data:=jsonb_set(coalesce(new.raw_app_meta_data,'{}'),'{role}',to_jsonb(perfil),true);
 else
  insert into privado.identidades(usuario_id,emp_id,proveedor,correo_google) values(new.id,persona,'google',correo);
 end if;
 return new;
end $$;
comment on function privado.vincular_oauth_autorizado() is 'Solo altas de Google autorizadas; evita enlaces automáticos a cuentas distintas';
do $$ begin
 if has_table_privilege('auth.users','TRIGGER') then
  create trigger ql_google_admitir before insert on auth.users for each row execute function privado.vincular_oauth_autorizado();
  create trigger ql_google_vincular after insert on auth.users for each row execute function privado.vincular_oauth_autorizado();
 elsif to_regclass('auth.sessions') is not null or to_regclass('auth.identities') is not null then
  raise insufficient_privilege using message='No se pudo proteger Auth';
 end if;
 if to_regclass('auth.identities') is not null then
  create trigger ql_google_identidad before insert or update of identity_data,provider,user_id on auth.identities for each row execute function privado.vincular_oauth_autorizado();
 end if;
end $$;
create function privado.numero(k text) returns numeric language sql stable strict security invoker set search_path='' as $$
 select valor from public.parametros_ley where clave=k;
$$;
create function privado.fecha(k text) returns date language sql stable strict security invoker set search_path='' as $$
 select fecha from public.parametros_ley where clave=k;
$$;
create function privado.periodo(k text) returns text language sql stable strict security invoker set search_path='' as $$
 select texto from public.parametros_ley where clave=k;
$$;
comment on function privado.numero(text) is 'Parámetro numérico del libro, sin sustitutos implícitos';
comment on function privado.fecha(text) is 'Fecha del calendario de Parametros_Ley';
comment on function privado.periodo(text) is 'Identificador del periodo del libro';
create or replace function privado.derecho(anios integer) returns integer language sql stable strict security invoker set search_path='' as $$
 select case when anios=0 then 0 else (select dias_ley from public.tabla_vacaciones_lft where anios between anios_desde and anios_hasta) end;
$$;
create or replace function privado.habiles(inicio date,fin date) returns integer language sql stable strict security invoker set search_path='' as $$
 select count(*)::integer from generate_series(0,fin-inicio) d where extract(isodow from inicio+d)<=5
 and not exists(select from public.dias_festivos f where f.fecha=inicio+d);
$$;
create function privado.bases_laborales() returns table(emp_id text,area text,sd numeric,anios integer,derecho integer,laborados integer,factor numeric,sbc numeric)
language sql stable security invoker set search_path='' as $$
 with p as materialized (select privado.numero('DiasAnio')::int as dias,privado.numero('DiasAgui') as aguinaldo,
 privado.numero('TasaPrima') as prima,privado.numero('TopeSBC')*privado.numero('Udiaria') as tope,privado.fecha('Corte') as corte,
 (select dias_ley from public.tabla_vacaciones_lft where anios_desde=1) as inicial),
 personal as (select e.emp_id,e.area,e.sd,extract(year from age(p.corte,e.ingreso))::int as anios,
 least(p.dias,make_date(extract(year from p.corte)::int+1,1,1)-e.ingreso) as laborados,p.* from public.tbl_empleados e cross join p),
 factores as (select a.*,t.dias_ley,(dias+aguinaldo+greatest(inicial,t.dias_ley)*prima) as integracion
 from personal a left join public.tabla_vacaciones_lft t on a.anios between t.anios_desde and t.anios_hasta)
 select f.emp_id,f.area,f.sd,f.anios,case when f.anios=0 then 0 else f.dias_ley end,f.laborados,
 round(f.integracion/f.dias,10),round(least(f.tope,f.sd*f.integracion/f.dias),2) from factores f;
$$;
comment on function privado.bases_laborales() is 'Recálculo desde la fecha de ingreso, antigüedad, LFT y parámetros de integración, sin usar saldos almacenados';
create or replace function privado.calcular_nomina() returns setof public.tbl_nomina_quincenal language sql stable security invoker set search_path='' as $$
 with p as materialized (select privado.numero('DiasPago') as pago,privado.numero('DiasMes') as mes,privado.numero('DiasAgui') as dias_agui,
 privado.numero('DiasAnio') as dias,privado.numero('TasaPrima') as tasa_prima,privado.numero('Udiaria') as uma,
 privado.numero('ExAgui') as ex_agui,privado.numero('ExPrima') as ex_prima,privado.numero('Minimo') as smg,
 privado.numero('CuotaBase') as cuota,privado.numero('UmbralEM') as umbral,privado.numero('CuotaExtra') as extra,
 privado.numero('LimSub') as limite,privado.numero('Umensual')*privado.numero('TasaSub')/privado.numero('MesSub') as sub_dia,
 privado.numero('Monedero') as vales,privado.periodo('Qordinaria') as ordinaria,privado.periodo('Qextra') as cierre),
 pagos as (select e.*,p.*,q.periodo_id,q.cotizados::bigint,e.sd*p.pago as sueldo,
 case when q.periodo_id=p.cierre then round(e.sd*p.dias_agui*e.laborados/p.dias,2) else 0 end as aguinaldo,
 case when q.periodo_id=p.cierre then round(e.sd*e.derecho*p.tasa_prima,2) else 0 end as prima
 from privado.bases_laborales() e cross join p cross join lateral(values(p.ordinaria,p.pago),(p.cierre,p.mes-p.pago)) q(periodo_id,cotizados)),
 bases as (select pagos.*,sueldo+greatest(0,aguinaldo-ex_agui*uma)+greatest(0,prima-ex_prima*uma) as gravado,
 case when sd=smg then 0 else round(cotizados*(sbc*cuota+greatest(0,sbc-umbral*uma)*extra),2) end as imss from pagos),
 cuotas as (select b.*,t.tramo,sum(gravado) over(partition by emp_id) as mensual,
 case when sd=smg then 0 else round(t.cuota_fija+(gravado-t.limite_inferior)*t.tasa_marginal,2) end as isr_bruto
 from bases b join public.tarifa_isr_quincenal t on b.gravado>=t.limite_inferior and (t.limite_superior is null or b.gravado<=t.limite_superior)),
 creditos as (select cuotas.*,case when mensual<=limite then least(isr_bruto,round(sub_dia*pago,2)) else 0 end as subsidio from cuotas)
 select emp_id,periodo_id,sd,sueldo,aguinaldo,prima,vales,gravado,mensual,isr_bruto,subsidio,isr_bruto-subsidio,sbc,cotizados,imss,
 sueldo+aguinaldo+prima-isr_bruto+subsidio-imss,area,tramo from creditos;
$$;


-- The non-bypass owner in the isolated harness must be able to load only through the admin role.
do $$ declare t text;begin
 if not (select rolbypassrls from pg_roles where rolname=current_user) then
  foreach t in array array['public.tbl_empleados','public.tbl_nomina_quincenal','public.tbl_certificados','public.tbl_solicitudes_vac','public.tbl_auditoria','public.meta_carga','public.parametros_ley','public.dias_festivos','public.tabla_vacaciones_lft','public.areas_cobertura','public.tarifa_isr_quincenal','staging.registros','staging.rechazos'] loop
   execute format('create policy carga_propietario on %s for all to current_user using (current_setting(''role'',true)=''service_role'') with check(current_setting(''role'',true)=''service_role'')',t);
  end loop;
 end if;
end $$;
create or replace function privado.registrar() returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
    if tg_op='UPDATE' and new is not distinct from old then
        return new;
    end if;
    insert into public.tbl_auditoria (sol_id,actor,anterior,nuevo)
    values (new.sol_id,(select auth.uid()),to_jsonb(old),to_jsonb(new));
    return new;
end;
$$;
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
    if usados+dias > derecho then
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
create or replace function privado.cargar(lote text, datos jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
    origen text := 'lote';
    fila bigint := 0;
    previo jsonb;
    registro record;
    solicitud public.tbl_solicitudes_vac;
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
                insert into public.tbl_empleados (emp_id,alias,rfc,area,rol,ingreso,sd,anios,derecho,laborados,factor,sbc)
                select emp_id,alias,rfc,area,rol,ingreso,sd,anios,derecho,laborados,factor,sbc
                from jsonb_to_record(registro.dato)
                    e(emp_id text,alias text,rfc text,area text,rol text,ingreso date,sd numeric,anios int,derecho int,laborados int,factor numeric,sbc numeric);
            elsif origen='solicitudes' then
                insert into public.tbl_solicitudes_vac (sol_id,emp_id,area,inicio,fin,estado,dias,validacion_cierre)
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
                insert into public.tbl_certificados(folio,emp_id,area,curso,norma,horas,vence)
                select folio,emp_id,area,curso,norma,horas,vence
                from jsonb_to_record(registro.dato)
                    c(folio text,emp_id text,area text,curso text,norma text,horas integer,vence date);
            end if;
        end loop;
        origen := 'empleados';
        fila := 0;
        if (select count(distinct area) from public.tbl_empleados) <> (select count(*) from public.areas_cobertura)
           or exists (select from public.tbl_empleados group by area
                      having count(*) <> 2 or count(*) filter (where rol='supervisor') <> 1)
           or (select count(*) from public.tbl_empleados where rol='rh') <> 1 then
            raise check_violation using message = 'Distribución de puestos incorrecta';
        end if;

        if exists(select from public.tbl_empleados e left join privado.bases_laborales() b using(emp_id)
           where (e.anios,e.derecho,e.laborados,e.factor,e.sbc) is distinct from (b.anios,b.derecho,b.laborados,b.factor,b.sbc)) then
            raise check_violation using message='Bases laborales no conciliadas';
        end if;
        origen := 'nomina';
        insert into public.tbl_nomina_quincenal select * from privado.calcular_nomina();
        for registro in select _fila,dato from staging.registros
                        where _lote=lote and _origen='nomina' loop
            fila := registro._fila;
            if not exists (
                select from public.tbl_nomina_quincenal n join public.tbl_empleados e using (emp_id)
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
            select * into strict solicitud from public.tbl_solicitudes_vac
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
        insert into public.meta_carga
            (lote,workbook_sha256,empleados,areas,nomina,solicitudes,certificados,verificaciones)
        select lote,lote,(select count(*) from public.tbl_empleados),
               (select count(distinct area) from public.tbl_empleados),count(*),
               (select count(*) from public.tbl_solicitudes_vac),(select count(*) from public.tbl_certificados),
               jsonb_build_object(
                   'recibos_conciliados',count(*),
                   'neto_q23',(sum(n.neto) filter (where n.periodo_id=privado.periodo('Qordinaria')))::text,
                   'neto_q24',(sum(n.neto) filter (where n.periodo_id=privado.periodo('Qextra')))::text,
                   'deposito',sum(n.neto)::text,'vales',sum(n.vales)::text,
                   'diff',sum(abs(n.neto-(r.dato->>'neto')::numeric))::numeric(14,2)::text
               )
        from public.tbl_nomina_quincenal n join staging.registros r
          on r._lote=lote and r._origen='nomina'
         and n.emp_id=r.dato->>'emp_id' and n.periodo_id=r.dato->>'periodo_id'
        having sum(n.neto) filter (where n.periodo_id=privado.periodo('Qordinaria')) = 118752.93
           and sum(n.neto) filter (where n.periodo_id=privado.periodo('Qextra')) = 270781.12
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
-- This overload imports the reconciliation receipt, not a second copy of the payroll.
create function privado.cargar(p_lote text,p_datos jsonb,p_oraculos jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare base jsonb; previo jsonb; recibo text;
begin
 if p_oraculos is null or jsonb_typeof(p_oraculos)<>'object' or p_oraculos->>'workbook_sha256' is distinct from p_lote
 or not (p_oraculos @> '{"conceptos":12,"comparaciones":720,"recibos_recalculados":20,"diff":"0.00","estado_global":"GATE OK","diff_maximo_absoluto_mxn":{"Decimal":"0.00","DuckDB":"0.00","PostgREST":"0.00"}}')
 or p_oraculos - array['workbook_sha256','conceptos','comparaciones','recibos_recalculados','diff','estado_global','diff_maximo_absoluto_mxn'] <> '{}'::jsonb
 or (p_oraculos->'diff_maximo_absoluto_mxn') - array['Decimal','DuckDB','PostgREST'] <> '{}'::jsonb then
  raise check_violation using message='Verificación incompleta o con diferencias';
 end if;
 base:=privado.cargar(p_lote,p_datos);
 if base->>'ok' is distinct from 'true' or (select count(*) from public.tbl_nomina_quincenal)<>20
 or exists(select * from public.tbl_nomina_quincenal except all select * from privado.calcular_nomina())
 or exists(select * from privado.calcular_nomina() except all select * from public.tbl_nomina_quincenal) then
   raise check_violation using message='Divergencia al vincular la conciliación';
 end if;
 select verificaciones->'oraculos' into strict previo from public.meta_carga where lote=p_lote for update;
 if previo is null then
  update public.meta_carga set verificaciones=jsonb_set(verificaciones,'{oraculos}',p_oraculos) where lote=p_lote;
  recibo:='cargado';
 elsif previo=p_oraculos then recibo:='repetido';
 else raise check_violation using message='Verificación distinta para el mismo lote';end if;
 return jsonb_build_object('ok',true,'lote',base->>'estado','verificacion',recibo);
end $$;
comment on function privado.cargar(text,jsonb,jsonb) is 'Vincula una sola conciliación de cuatro motores al lote comprobado sin sustituir decisiones';
revoke all on function privado.cargar(text,jsonb,jsonb) from public,anon,authenticated;
grant execute on function privado.cargar(text,jsonb,jsonb) to service_role;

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
create or replace view public.mi_perfil with (security_invoker=true) as
select emp_id,alias,area,rol from public.tbl_empleados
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
from public.tbl_nomina_quincenal n join public.tbl_empleados e using (emp_id);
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
           extract(year from age(privado.fecha('Corte'),ingreso))::integer as anios
    from public.tbl_empleados
), calendario as (
    select p.*,privado.derecho(p.anios) as derecho,
           coalesce((select sum(s.dias) from public.tbl_solicitudes_vac s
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
       (select e.alias from public.tbl_empleados e where e.emp_id=s.emp_id) as alias,
       s.area,s.inicio,s.fin,s.estado,s.dias,
       case when s.estado='Pendiente' then privado.estado_folio(s.sol_id)
            else s.validacion_cierre end as validacion,s.motivo,s.actualizado
from public.tbl_solicitudes_vac s;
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
select c.folio,c.emp_id,e.alias,c.area,c.curso,c.norma,c.horas::bigint as horas,c.vence,
       c.vence-privado.fecha('Corte') as restan,
       case when c.vence<privado.fecha('Corte') then 'Vencida'
            when c.vence<=privado.fecha('Corte')+privado.numero('AlertaDias')::int then 'Por vencer'
            else 'Vigente' end as alerta
from public.tbl_certificados c join public.tbl_empleados e using (emp_id);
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
select (select count(*) from public.tbl_empleados) as empleados,
       (select sum(neto)::numeric(14,2)::text from public.tbl_nomina_quincenal) as deposito,
       (select sum(neto)::numeric(14,2)::text from public.tbl_nomina_quincenal where periodo_id=privado.periodo('Qordinaria')) as neto_q23,
       (select sum(neto)::numeric(14,2)::text from public.tbl_nomina_quincenal where periodo_id=privado.periodo('Qextra')) as neto_q24,
       (select count(*) from public.tbl_solicitudes_vac where estado='Pendiente') as pendientes,
       (select count(*) from public.certificados where restan<=privado.numero('AlertaDias')) as alertas,
       (select sum(horas) from public.tbl_certificados) as horas,
       (select max(actualizado) from public.tbl_solicitudes_vac) as actualizado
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
    select privado.fecha('DesdeVac') + i as fecha
    from generate_series(0,privado.fecha('HastaVac')-privado.fecha('DesdeVac')) i
    where privado.habiles(privado.fecha('DesdeVac')+i,privado.fecha('DesdeVac')+i)=1
), equipos as (
    select area,count(*)::integer as plantilla from public.tbl_empleados group by area
), medidas as (
    select e.area,a.fecha,e.plantilla,
           (select count(distinct s.emp_id)::integer from public.tbl_solicitudes_vac s
            where s.area=e.area and s.estado='Aprobada' and a.fecha between s.inicio and s.fin) as ausentes
    from equipos e cross join agenda a
    where (select (privado.contexto()).rol) in ('supervisor','rh')
)
select m.*,plantilla-ausentes as presentes,a.minimo_presentes as minimo,plantilla-ausentes-a.minimo_presentes as margen
from medidas m join public.areas_cobertura a using(area);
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
    from public.certificados where restan<=privado.numero('AlertaDias')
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

-- RLS on the view is invoker-based. Only this aggregate may inspect RFC and SD.
create function privado.control() returns table(estado_global text,diff text,recibos_recalculados integer,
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
comment on function privado.control() is 'Compuertas agregadas de RH, con comparación de cada recibo completo y sin exponer SD ni RFC';
create view public.v_auditoria_control with(security_invoker=true) as select * from privado.control();
revoke all on public.v_auditoria_control from public,anon,authenticated;
grant select on public.v_auditoria_control to authenticated;
revoke all on all functions in schema privado from public,anon,authenticated;
grant execute on function privado.numero(text),privado.fecha(text),privado.periodo(text),privado.control() to authenticated;
grant execute on function privado.numero(text),privado.fecha(text),privado.periodo(text),privado.bases_laborales() to service_role;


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
comment on table public.parametros_ley is 'Parametros_Ley · valores tipados del ejercicio certificado';
comment on column public.parametros_ley.clave is 'Nombre en el modelo de cálculo';
comment on column public.parametros_ley.valor is 'Magnitud decimal sin conversión binaria';
comment on column public.parametros_ley.fecha is 'Fecha de corte o de ventana';
comment on column public.parametros_ley.texto is 'Clave de quincena en el libro';
comment on column public.parametros_ley.concepto is 'Descripción de la hoja de parámetros';
comment on column public.parametros_ley.fuente is 'Institución, norma o criterio del escenario';
comment on column public.parametros_ley.vigencia is 'Inicio de aplicación en el ejercicio';
comment on column public.parametros_ley.origen is 'Celda del libro vinculada al lote';
comment on table public.areas_cobertura is 'Mínimos efectivos por área de almacén';
comment on column public.areas_cobertura.area is 'Área operativa única';
comment on column public.areas_cobertura.minimo_presentes is 'Personas requeridas cada día hábil';
comment on table public.tarifa_isr_quincenal is 'Tarifa SAT de quince días, Anexo 8 RMF 2026 B.IV';
comment on column public.tarifa_isr_quincenal.tramo is 'Orden del tramo de ISR';
comment on column public.tarifa_isr_quincenal.limite_inferior is 'MXN, inclusive';
comment on column public.tarifa_isr_quincenal.limite_superior is 'MXN, inclusive; nulo indica en adelante';
comment on column public.tarifa_isr_quincenal.cuota_fija is 'ISR fijo en pesos';
comment on column public.tarifa_isr_quincenal.tasa_marginal is 'Fracción sobre excedente del límite inferior';
comment on column public.tarifa_isr_quincenal.fuente is 'Publicación del SAT en el DOF';
comment on table public.tabla_vacaciones_lft is 'LFT art. 76 · días de vacaciones por aniversario';
comment on column public.tabla_vacaciones_lft.anios_desde is 'Primer aniversario del rango inclusive';
comment on column public.tabla_vacaciones_lft.anios_hasta is 'Último aniversario del rango inclusive';
comment on column public.tabla_vacaciones_lft.dias_ley is 'Días hábiles del derecho anual';
comment on table public.dias_festivos is 'Días no laborables en la ventana del libro; no es un calendario nacional exhaustivo';
comment on column public.dias_festivos.fecha is 'Día excluido del cómputo';
comment on column public.dias_festivos.nombre is 'Motivo declarado en Parametros_Ley';
comment on column privado.identidades.proveedor is 'Origen de la cuenta autorizada';
comment on column privado.identidades.correo_google is 'Correo verificado requerido solo para Google';
comment on table privado.correos_autorizados is 'Admisión explícita de identidades Google por persona';
comment on column privado.correos_autorizados.email is 'Correo verificado normalizado';
comment on column privado.correos_autorizados.emp_id is 'Persona del padrón';
comment on column privado.correos_autorizados.rol is 'Debe coincidir con el padrón vigente';
comment on column privado.correos_autorizados.activo is 'Permite acceso mientras la sesión es válida';
comment on column privado.correos_autorizados.creado_en is 'Instante de alta de la autorización';
comment on column public.tbl_empleados.anios is 'Aniversarios al corte';
comment on column public.tbl_empleados.derecho is 'Días ganados según LFT';
comment on column public.tbl_empleados.laborados is 'Días laborados del año proyectado';
comment on column public.tbl_empleados.factor is 'Factor de integración a diez decimales';
comment on column public.tbl_empleados.sbc is 'Salario base de cotización diario en MXN';
comment on column public.tbl_nomina_quincenal.area is 'Área del titular en el lote';
comment on column public.tbl_nomina_quincenal.tramo is 'Tarifa aplicable al gravado de la quincena';
comment on view public.v_auditoria_control is 'Auditoria_Control · compuertas vivas solo para RH';
comment on column public.v_auditoria_control.estado_global is 'GATE OK solo con todas las desviaciones en cero';
comment on column public.v_auditoria_control.diff is 'Suma de diferencias absolutas por recibo en MXN';
comment on column public.v_auditoria_control.recibos_recalculados is 'Recibos idénticos al recálculo completo en PostgreSQL';
comment on column public.v_auditoria_control.plantilla is 'Diferencia absoluta de personas';
comment on column public.v_auditoria_control.claves is 'RFC o claves omitidas o repetidas';
comment on column public.v_auditoria_control.salarios is 'Sueldos diarios inferiores al mínimo';
comment on column public.v_auditoria_control.periodos is 'Quincenas faltantes o divergentes';
comment on column public.v_auditoria_control.credito_fiscal is 'Subsidios fuera del ISR causado';
comment on column public.v_auditoria_control.aprobadas is 'Inviabilidad de aprobadas o error de calendario';
comment on column public.v_auditoria_control.cobertura is 'Días y áreas bajo mínimo';
comment on column public.v_auditoria_control.huerfanos is 'Filas operativas sin adscripción coincidente';
comment on column public.v_auditoria_control.bases_laborales is 'Bases sin paridad con LFT y salario';
comment on column public.v_auditoria_control.parametros is 'Inconsistencias en las referencias de cálculo';
comment on column public.v_auditoria_control.expedientes is 'Constancias incompletas';


do $$ begin
 if exists(select from public.meta_carga) and (
  (select count(*) from public.tbl_nomina_quincenal)<>20 or (select count(*) from public.tbl_empleados)<>10
  or (select count(*) from public.tbl_solicitudes_vac)<>13 or (select count(*) from public.tbl_certificados)<>13
  or (select count(*) from staging.registros)<>56 or exists(select from staging.rechazos)
  or exists(select * from public.tbl_nomina_quincenal except all select * from privado.calcular_nomina())
  or exists(select * from privado.calcular_nomina() except all select * from public.tbl_nomina_quincenal)
  or exists(select from public.meta_carga where workbook_sha256<>'f722945d3e9e3b274372b3594a815d1bccd814d3cd073fa95596d1637ca24d45')) then
   raise exception 'El origen o el recálculo no coincide, se cancela la evolución';
 end if;
end $$;
notify pgrst,'reload schema';
