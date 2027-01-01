alter table public.sets enable row level security;
alter table public.set_parts enable row level security;

-- Sets policies
create policy "Users can view their own sets"
  on public.sets for select
  using ( auth.uid() = user_id );

create policy "Users can insert their own sets"
  on public.sets for insert
  with check ( auth.uid() = user_id );

create policy "Users can update their own sets"
  on public.sets for update
  using ( auth.uid() = user_id );

create policy "Users can delete their own sets"
  on public.sets for delete
  using ( auth.uid() = user_id );

-- Set parts policies
create policy "Users can view their own set parts"
  on public.set_parts for select
  using ( auth.uid() = user_id );

create policy "Users can insert their own set parts"
  on public.set_parts for insert
  with check ( auth.uid() = user_id );

create policy "Users can update their own set parts"
  on public.set_parts for update
  using ( auth.uid() = user_id );

create policy "Users can delete their own set parts"
  on public.set_parts for delete
  using ( auth.uid() = user_id );

-- Alt builds policies
alter table lego_app.alt_builds enable row level security;

create policy "Enable ALL for users based on user_id"
  on lego_app.alt_builds for all
  to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
