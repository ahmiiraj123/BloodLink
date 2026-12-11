alter table public.platform_tasks alter column created_by drop not null;
alter table public.platform_tasks drop constraint if exists platform_tasks_created_by_fkey;
alter table public.platform_tasks add constraint platform_tasks_created_by_fkey foreign key (created_by) references auth.users(id) on delete set null;