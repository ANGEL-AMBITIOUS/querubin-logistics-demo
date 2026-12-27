-- Solo lectura para administración. Una fila por tabla o vista de la aplicación.
select n.nspname as esquema,c.relname as objeto,
 case when c.relkind='v' then 'Vista' else 'Tabla' end as tipo,
 case when c.relkind='v' and c.reloptions @> array['security_invoker=true'] then 'Invocador'
      when c.relrowsecurity and c.relforcerowsecurity then 'RLS forzada' else 'Revisar' end as acceso,
 (select count(*) from pg_policy where polrelid=c.oid) as politicas,
 (select count(*) from pg_constraint where conrelid=c.oid and contype='p') as pk,
 (select count(*) from pg_constraint where conrelid=c.oid and contype='f') as fk,
 count(*) as columnas, count(col_description(c.oid,a.attnum)) as descritas,
 obj_description(c.oid,'pg_class') as finalidad
from pg_class c join pg_namespace n on n.oid=c.relnamespace
join pg_attribute a on a.attrelid=c.oid and a.attnum>0 and not a.attisdropped
where n.nspname in ('public','privado','staging') and c.relkind in ('r','v')
group by n.nspname,c.oid,c.relname,c.relkind,c.reloptions,c.relrowsecurity,c.relforcerowsecurity
order by esquema,tipo,objeto;
