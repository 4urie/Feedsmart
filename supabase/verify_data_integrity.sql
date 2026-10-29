-- Read-only checks; safe to run without operating hardware or changing records.
select table_name, column_name, data_type
from information_schema.columns
where table_schema = 'public' and table_name = 'metric_history'
  and column_name in ('source_time', 'recorded_at');

select c.relname as source_table, t.tgname, t.tgenabled
from pg_trigger t join pg_class c on c.oid = t.tgrelid
join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and t.tgname in ('capture_metric_history', 'metric_history_immutable')
order by c.relname;

select source_table, count(*) as history_rows,
  max(recorded_at) as latest_recorded_utc,
  count(*) filter (where clock_warning) as source_clock_warnings,
  count(*) filter (where operation = 'baseline') as imported_baseline_rows
from public.metric_history group by source_table order by source_table;

select grantee, table_name, privilege_type
from information_schema.role_table_grants
where table_schema = 'public' and table_name in ('metric_history', 'backup_runs')
  and grantee in ('anon', 'authenticated') order by table_name, grantee;

select id, status, started_at, completed_at, expires_at, archive_bytes
from public.backup_runs order by started_at desc limit 10;
