-- This revision changes workbook controls, not the 56 imported records. Never replace live decisions.
set local lock_timeout = '5s';
set local statement_timeout = '30s';

create index controles_excel_revision_idx on public.controles_excel (libro_sha256);
alter table public.controles_excel add constraint controles_revision_fk
  foreign key (libro_sha256) references public.meta_carga(lote) deferrable initially deferred;

-- Owner only. No client permission, no user creation and no change of RLS.
create function privado.promover_revision_excel(revision text, filas jsonb, complemento text)
returns text language plpgsql security invoker set search_path = '' as $$
declare
  anterior constant text := '34cfe896ae0211803ccc5fb02a7dc67bf5ffdafb2791270237241e8b083cff6d';
  nueva constant text := '018e99a38d65e1e36bb24b18c1b1b10b30b6e367ed11a19dd81a39c5c86ead0e';
  actual text;
  previo jsonb;
  doc jsonb;
  n integer;
begin
  if revision is distinct from nueva or
     encode(sha256(convert_to(filas::text,'UTF8')),'hex') is distinct from
       'f705d323a0bc1cf0451bb1d86896f58b3a5ab10e968aac03919f0dceb5edc6ea' or
     encode(sha256(convert_to(complemento,'UTF8')),'hex') is distinct from
       '0a006d21edb56c98dbe9b509c44e3c72f0a1d37c83e30e84489388f49ab7b466' then
    raise check_violation using message = 'Unverified workbook revision, projection or controls';
  end if;
  doc := complemento::jsonb;
  perform pg_advisory_xact_lock(46173,1);
  lock table public.meta_carga, staging.registros, public.tbl_empleados,
    public.tbl_nomina_quincenal, privado.rh_altas, public.libro_hojas,
    public.controles_excel, privado.historial_lotes in share row exclusive mode;
  select lote into strict actual from public.meta_carga;
  select jsonb_object_agg(f, items) into previo from (
    select _origen f, jsonb_agg(dato order by _fila) items
    from staging.registros where _lote=actual group by _origen
    having min(_fila)=2 and max(_fila)=count(*)+1
  ) s;
  if actual not in (anterior,nueva) or previo is distinct from filas
     or (select count(*) from staging.registros) <> 56
     or exists (select from staging.rechazos where _lote in (anterior,nueva))
     or (select count(*) from public.controles_excel) <> 33
     or (select jsonb_agg(to_jsonb(c)-'libro_sha256'-'orden' order by orden)
         from public.controles_excel c where libro_sha256=actual) is distinct from doc->'controles'
     or (select jsonb_agg(hoja order by orden) from public.libro_hojas) is distinct from doc->'hojas'
     or exists (select from jsonb_populate_recordset(null::privado.rh_altas,doc->'altas') x
                full join privado.rh_altas a using(clave) where a.* is distinct from x.*)
     or exists (select from jsonb_populate_recordset(null::public.tbl_empleados,filas->'empleados') x
                full join public.tbl_empleados e using(emp_id) where e.* is distinct from x.*)
     or exists (select from jsonb_populate_recordset(null::public.tbl_nomina_quincenal,filas->'nomina') x
                full join public.tbl_nomina_quincenal r using(emp_id,periodo_id) where r.* is distinct from x.*)
     or not exists (select from privado.control() where estado_global='GATE OK'
                    and diff::numeric=0 and recibos_recalculados=20) then
    raise check_violation using message = 'Revision is not a data-preserving rollover';
  end if;
  if actual=nueva then
    if not exists (select from privado.historial_lotes where lote=anterior and sustituido_por=nueva
                   and proyeccion=previo and comprobante->>'workbook_sha256'=anterior) then
      raise check_violation using message = 'Missing original evidence';
    end if;
    return 'repetido';
  end if;
  if exists (select from privado.historial_lotes where lote=nueva) then
    raise check_violation using message = 'Retired revision';
  end if;
  insert into privado.historial_lotes(lote,sustituido_por,comprobante,proyeccion)
    select anterior,nueva,to_jsonb(m),previo from public.meta_carga m where lote=anterior;
  update staging.registros set _lote=nueva where _lote=anterior;
  get diagnostics n = row_count;
  if n<>56 then raise check_violation using message = 'Incomplete lineage'; end if;
  update public.controles_excel set libro_sha256=nueva where libro_sha256=anterior;
  get diagnostics n = row_count;
  if n<>33 then raise check_violation using message = 'Incomplete workbook controls'; end if;
  update public.meta_carga set lote=nueva, workbook_sha256=nueva, fecha=statement_timestamp(),
    verificaciones=verificaciones || jsonb_build_object('anterior', anterior) where lote=anterior;
  if not found then raise check_violation using message = 'Missing batch receipt'; end if;
  return 'actualizado';
end $$;
revoke all on function privado.promover_revision_excel(text,jsonb,text) from public,anon,authenticated,service_role;
comment on function privado.promover_revision_excel(text,jsonb,text) is
  'Owner-only Excel rollover: verifies exact source rows, payslips, controls and prior receipt. Does not re-import or reset business records.';
