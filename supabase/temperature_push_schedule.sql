-- Prerequisites: pg_cron + pg_net enabled and Vault secrets named
-- temperature_project_url and temperature_monitor_secret already created.
-- Neither the secret nor an example credential belongs in this file.
do $$
declare job record;
begin
  if (select count(*) from vault.decrypted_secrets
      where name in ('temperature_project_url','temperature_monitor_secret')) <> 2 then
    raise exception 'Create both temperature monitoring Vault secrets first';
  end if;
  for job in select jobid from cron.job where jobname='feedsmart-temperature-push' loop
    perform cron.unschedule(job.jobid);
  end loop;
  perform cron.schedule('feedsmart-temperature-push','* * * * *',$job$
    select net.http_post(
      url := (select decrypted_secret from vault.decrypted_secrets where name='temperature_project_url') || '/functions/v1/temperature-push',
      headers := jsonb_build_object(
        'Content-Type','application/json',
        'Authorization','Bearer ' || (select decrypted_secret from vault.decrypted_secrets where name='temperature_monitor_secret')
      ),
      body := '{}'::jsonb
    );
  $job$);
end $$;
