# Prepares the RDS database for Database Migration Service. Run it on src-app as Administrator.
# bootstrap/database.sh prints the exact command. It needs the temporary database setup access.
# The migration password never comes here: only a one-way check value (SCRAM) is used.
param(
  [Parameter(Mandatory)][string]$AdminSecret,
  [Parameter(Mandatory)][ValidatePattern('^SCRAM-SHA-256\$\d+:[A-Za-z0-9+/=]+\$[A-Za-z0-9+/=]+:[A-Za-z0-9+/=]+$')][string]$Verifier,
  [string]$Region = 'ap-south-1',
  [string]$Server = 'db.shopdemo.internal',
  [string]$User = 'dms_migration'
)
$ErrorActionPreference = 'Stop'
try {
  try { $admin = (Get-SECSecretValue -SecretId $AdminSecret -Region $Region).SecretString | ConvertFrom-Json }
  catch { throw "Cannot read the administrator login. Is the temporary setup access on? $($_.Exception.Message)" }
  $pwd1 = [char]123 + $admin.password.Replace('}', '}}') + '}'

  # The role belongs to the whole server. Extensions and grants are needed in each database.
  $role = @"
DO `$`$ BEGIN IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = '$User') THEN CREATE ROLE $User LOGIN; END IF; END `$`$;
ALTER ROLE $User PASSWORD '$Verifier';
GRANT rds_replication TO $User;
"@
  $grants = @"
CREATE EXTENSION IF NOT EXISTS pglogical;
GRANT USAGE ON SCHEMA pglogical TO PUBLIC;
GRANT SELECT ON ALL TABLES IN SCHEMA pglogical TO $User;
GRANT USAGE ON SCHEMA public TO $User;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO $User;
GRANT SELECT ON ALL SEQUENCES IN SCHEMA public TO $User;
"@
  foreach ($db in 'postgres', 'orders') {
    $c = New-Object System.Data.Odbc.OdbcConnection ("Driver={PostgreSQL Unicode(x64)};Server=$Server;Port=5432;Database=$db;SSLmode=require;Uid=$($admin.username);Pwd=$pwd1;")
    $c.Open()
    try {
      $run = { param($sql) $cmd = $c.CreateCommand(); $cmd.CommandText = $sql; $cmd.ExecuteScalar() }
      if ($db -eq 'postgres') {
        "Logical replication: $(& $run 'SHOW rds.logical_replication')"
        "Loaded libraries:    $(& $run 'SHOW shared_preload_libraries')"
        [void](& $run $role)
      }
      [void](& $run $grants)
      "Database ${db}: pglogical $(& $run "SELECT extversion FROM pg_extension WHERE extname = 'pglogical'"), access granted"
      if ($db -eq 'orders') {
        "Products: $(& $run 'SELECT count(*) FROM products')  Orders: $(& $run 'SELECT count(*) FROM orders')  Last order: $(& $run 'SELECT max(order_id) FROM orders')"
      }
    } finally { $c.Close() }
  }
  'SOURCE READY'
} catch { "STOPPED: $($_.Exception.Message)"; exit 1 }
