-- Exercise the owner-only boundary even on a fresh install with no payroll records.
begin;
do $$
declare
  fn regprocedure := 'privado.promover_revision_excel(text,jsonb,text)'::regprocedure;
  r text;
begin
  foreach r in array array['anon','authenticated','service_role'] loop
    assert not has_function_privilege(r,fn,'EXECUTE'), 'Client role can promote workbook revisions';
  end loop;
  assert not (select prosecdef from pg_proc where oid=fn), 'Workbook migration must run as invoker';
  begin
    perform privado.promover_revision_excel(repeat('0',64),'{}'::jsonb,'{}');
    raise exception 'Unverified workbook was accepted';
  exception when check_violation then null;
  end;
  begin
    insert into public.controles_excel(orden,referencia,nombre,resultado,unidad,clasificacion,libro_sha256)
      values (8,'Auditoria_Control!C8','Regression test',0,'Registros','conciliado',repeat('0',64));
    set constraints all immediate;
    raise exception 'Controls for a nonexistent batch were accepted';
  exception when foreign_key_violation then null;
  end;
end $$;
rollback;
