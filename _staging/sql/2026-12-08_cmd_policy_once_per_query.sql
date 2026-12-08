-- The cmd_* read policy called can_view_cmd() once per row, which made the large tables (cmd_dim_month, cmd_sku_month)
-- hit the statement timeout (HTTP 500). Wrapping the call in (select ...) makes Postgres evaluate it once per query.
-- Measured as the approver: cmd_dim_month count 4.53s -> 0.00s. Applied to the live project on 2026-12-08.
do $$
declare t text;
begin
  foreach t in array array['cmd_meta','cmd_cm','cmd_month','cmd_dim_month','cmd_week','cmd_cust','cmd_sku','cmd_sku_month','cmd_slip','cmd_ret_line','cmd_budget','cmd_mtd'] loop
    execute format('drop policy if exists cmd_viewer_read on %I', t);
    execute format('create policy cmd_viewer_read on %I for select to authenticated using ((select can_view_cmd()))', t);
  end loop;
end $$;
