# Prints the SQL that creates the app's database login on Cloud SQL, with the same password as on AWS.
# Run it on src-app as Administrator. The password is never shown: PostgreSQL accepts a one-way check value.
param([string]$Config = 'C:\inetpub\orders\web.config', [string]$User = 'shopapp')
$ErrorActionPreference = 'Stop'
try {
  Add-Type -AssemblyName System.Configuration
  $map = New-Object System.Configuration.ExeConfigurationFileMap
  $map.ExeConfigFilename = $Config
  # Windows decrypts the connection string for an administrator of this machine only.
  $settings = [System.Configuration.ConfigurationManager]::OpenMappedExeConfiguration($map, [System.Configuration.ConfigurationUserLevel]::None)
  $text = $settings.ConnectionStrings.ConnectionStrings['Orders'].ConnectionString
  if ($text -notmatch "Uid=$User;Pwd=([0-9a-f]{48});") { throw "The login of $User was not found in $Config" }
  $password = $Matches[1]

  $salt = New-Object byte[] 16
  [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($salt)
  $rounds = 4096
  $salted = (New-Object Security.Cryptography.Rfc2898DeriveBytes ($password, $salt, $rounds, [Security.Cryptography.HashAlgorithmName]::SHA256)).GetBytes(32)
  function Sign($message) {
    $h = New-Object Security.Cryptography.HMACSHA256
    $h.Key = $salted
    , $h.ComputeHash([Text.Encoding]::ASCII.GetBytes($message))
  }
  $stored = [Security.Cryptography.SHA256]::Create().ComputeHash([byte[]](Sign 'Client Key'))
  $server = Sign 'Server Key'
  $check = 'SCRAM-SHA-256$' + $rounds + ':' + [Convert]::ToBase64String($salt) + '$' + [Convert]::ToBase64String($stored) + ':' + [Convert]::ToBase64String($server)

  "CREATE ROLE $User LOGIN PASSWORD '$check';"
  "GRANT USAGE ON SCHEMA public TO $User;"
  "GRANT SELECT ON products TO $User;"
  "GRANT SELECT, INSERT ON orders TO $User;"
  ''
  'APP LOGIN READY'
} catch { "STOPPED: $($_.Exception.Message)"; exit 1 }
