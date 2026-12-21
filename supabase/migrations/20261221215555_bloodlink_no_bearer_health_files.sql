-- Health files always need an authenticated, currently authorised session.
-- Restrictive policy intersects with existing ownership and consent policies.
create policy bloodlink_health_objects_session_only on storage.objects
  as restrictive for all to anon, authenticated
  using (bucket_id <> 'health-records' or (select storage.allow_any_operation(array[
    'object.get_authenticated','object.get_authenticated_info',
    'object.list','object.list_v2','object.upload',
    'object.upload_update','object.delete_many'
  ])))
  with check (bucket_id <> 'health-records' or (select storage.allow_any_operation(array[
    'object.upload','object.upload_update'
  ])));
