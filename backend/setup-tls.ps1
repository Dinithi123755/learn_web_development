$ErrorActionPreference = 'Stop'
$backend = Split-Path -Parent $MyInvocation.MyCommand.Path
$project = Split-Path -Parent $backend
$certDir = Join-Path $backend 'certs'
$pinFile = Join-Path $project 'assets/notes_api_certificate.pem'
New-Item -ItemType Directory -Path $certDir -Force | Out-Null

$cert = New-SelfSignedCertificate `
  -Type Custom `
  -Subject 'CN=Learn Web Development Notes API' `
  -DnsName 'localhost' `
  -CertStoreLocation 'Cert:\CurrentUser\My' `
  -KeyAlgorithm RSA `
  -KeyLength 2048 `
  -HashAlgorithm SHA256 `
  -KeyExportPolicy Exportable `
  -NotAfter (Get-Date).AddYears(3)

$passwordBytes = New-Object byte[] 24
[Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($passwordBytes)
$password = [BitConverter]::ToString($passwordBytes).Replace('-', '')
$securePassword = ConvertTo-SecureString $password -AsPlainText -Force
Export-PfxCertificate -Cert $cert -FilePath (Join-Path $certDir 'server.pfx') -Password $securePassword | Out-Null

$base64 = [Convert]::ToBase64String($cert.RawData)
$lines = for ($offset = 0; $offset -lt $base64.Length; $offset += 64) {
  $length = [Math]::Min(64, $base64.Length - $offset)
  $base64.Substring($offset, $length)
}
$pem = "-----BEGIN CERTIFICATE-----`n$($lines -join "`n")`n-----END CERTIFICATE-----`n"
[IO.File]::WriteAllText($pinFile, $pem, [Text.UTF8Encoding]::new($false))
[IO.File]::WriteAllText((Join-Path $backend '.env'), "NOTES_API_PFX_PASSWORD=$password`n", [Text.UTF8Encoding]::new($false))
Write-Output 'Created the local HTTPS certificate and updated the app certificate pin.'
Write-Output 'The private key and password stay in ignored backend files.'