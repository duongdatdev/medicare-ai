<#
Deploy the bank demo static site and nginx routing to the existing Oracle Compose host.
Run from PowerShell after reviewing this script. It does not commit or publish anything.
#>
[CmdletBinding()]
param(
    [switch]$Rollback,
    [switch]$UseLocalEnv,
    [switch]$ShowDemoCode,
    [string]$HostName = $env:CLINIC_SSH_HOST,
    [string]$KeyPath = $env:CLINIC_SSH_KEY,
    [string]$SandboxAccountNo = $env:SEPAY_SANDBOX_ACCOUNT_NO
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$configPath = Join-Path $PSScriptRoot 'clinic.local.json'
if (Test-Path -LiteralPath $configPath) {
    $local = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
    if (-not $HostName) { $HostName = $local.HostName }
    if (-not $KeyPath) { $KeyPath = $local.KeyPath }
    if (-not $SandboxAccountNo) { $SandboxAccountNo = $local.SandboxAccountNo }
}
if (-not $HostName -or $HostName.StartsWith('-') -or -not $KeyPath) {
    throw 'Set CLINIC_SSH_HOST and CLINIC_SSH_KEY or configure tool/clinic.local.json.'
}
if (-not (Test-Path -LiteralPath $KeyPath -PathType Leaf)) { throw 'SSH key not found.' }
if ($ShowDemoCode) {
    $apiFile = Join-Path $repo 'api.local.json'
    if (Test-Path -LiteralPath $apiFile) {
        $api = (Get-Content -LiteralPath $apiFile -Raw | ConvertFrom-Json).API_BASE
        if ($api) { Write-Host ("Bank demo URL: " + $api.TrimEnd('/') + "/bank/") }
    }
    Write-Host 'BANK_DEMO_KEY:'
    & ssh.exe -i $KeyPath -o BatchMode=yes $HostName "grep -m1 '^BANK_DEMO_KEY=' ~/dacn-clinic/backend/.env | cut -d= -f2-"
    if ($LASTEXITCODE -ne 0) { throw 'Could not read the demo code.' }
    return
}
if ($SandboxAccountNo -and $SandboxAccountNo -notmatch '^[0-9A-Za-z]+$') { throw 'Invalid sandbox account number.' }
$bankDir = Join-Path $repo 'backend/bank-web'
if (-not $Rollback) {
    foreach ($name in @('index.html', 'style.css', 'app.js')) {
        if (-not (Test-Path (Join-Path $bankDir $name) -PathType Leaf)) {
            throw "Missing $name in $bankDir. Finish the bank-web files before deploying."
        }
    }
}


$id = Get-Date -Format 'yyyyMMdd-HHmmss'
$stage = ".bank-web-stage-$id"
$remotePy = Join-Path $env:TEMP "bank-deploy-$id.py"
$remoteScript = @'
import json, os, pathlib, re, secrets, shutil, sys, time

ROOT = pathlib.Path.home() / "dacn-clinic"
DATA = json.load(sys.stdin)
mode = DATA.get("mode", "deploy")
if mode == "rollback":
    backups = sorted((ROOT / "releases").glob("bank-*"), reverse=True)
    if not backups:
        raise SystemExit("No bank deployment backup was found")
    backup = backups[0]
    for name in ("edge.conf", "compose.override.yaml"):
        shutil.copy2(backup / name, ROOT / name)
    target = ROOT / "backend" / "bank-web"
    if target.exists(): shutil.rmtree(target)
    if (backup / "bank-web").exists(): shutil.copytree(backup / "bank-web", target)
    if (backup / "backend.env").exists():
        shutil.copy2(backup / "backend.env", ROOT / "backend" / ".env")
        os.chmod(ROOT / "backend" / ".env", 0o600)
    import subprocess
    subprocess.run(["sudo", "-n", "docker", "compose", "exec", "-T", "edge", "nginx", "-t"], cwd=ROOT, check=True)
    subprocess.run(["sudo", "-n", "docker", "compose", "up", "-d", "--no-deps", "edge", "api"], cwd=ROOT, check=True)
    print("Restored static/nginx/compose files from " + backup.name)
    raise SystemExit(0)

stage = ROOT / DATA["stage"]
if not DATA["stage"].startswith(".bank-web-stage-") or stage.parent != ROOT:
    raise SystemExit("Unsafe staging path; refusing to continue")
source = stage
if not source.is_dir(): raise SystemExit("Uploaded bank-web staging directory is missing")
if any(path.name.lower().startswith(".env") for path in source.rglob("*")):
    raise SystemExit("Staging tree contains an .env file; refusing to publish it")
for name in ("index.html", "style.css", "app.js"):
    if not (source / name).is_file(): raise SystemExit("Staged frontend is missing " + name)

stamp = time.strftime("%Y%m%d-%H%M%S")
backup = ROOT / "releases" / ("bank-" + stamp)
backup.mkdir(parents=True, mode=0o700)
for name in ("edge.conf", "compose.override.yaml"):
    shutil.copy2(ROOT / name, backup / name)
current = ROOT / "backend" / "bank-web"
if current.exists(): shutil.copytree(current, backup / "bank-web")
env = ROOT / "backend" / ".env"
if env.exists(): shutil.copy2(env, backup / "backend.env"); os.chmod(backup / "backend.env", 0o600)

edge_path = ROOT / "edge.conf"
edge = edge_path.read_text()
marker = "# bank demo routes"
block = '''# bank demo routes
 location ^~ /bank/api/ {
  limit_req zone=general burst=30 nodelay;
  proxy_pass $backend;
  proxy_set_header Host $host;
  proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
  proxy_set_header X-Forwarded-Proto $scheme;
 }
 location = /bank {
  absolute_redirect off;
  return 301 /bank/;
 }
 location ^~ /bank/ {
  alias /srv/bank/;
  index index.html;
  add_header Content-Security-Policy "frame-ancestors 'none'" always;
  add_header Cache-Control "private, no-store" always;
  add_header X-Content-Type-Options nosniff always;
 }
'''
if marker in edge:
    edge = edge[:edge.index(marker)] + block + edge[edge.rfind("}"):]
else:
    pos = edge.rfind("}")
    if pos < 0: raise SystemExit("Could not find the closing nginx server block")
    edge = edge[:pos] + block + edge[pos:]
edge_path.write_text(edge)

override_path = ROOT / "compose.override.yaml"
override = override_path.read_text()
mount = '"./backend/bank-web:/srv/bank:ro"'
if mount not in override:
    old = 'volumes: ["./edge.conf:/etc/nginx/conf.d/default.conf:ro"]'
    if old not in override: raise SystemExit("Unexpected edge volume declaration; refusing to rewrite compose.override.yaml")
    override = override.replace(old, 'volumes: ["./edge.conf:/etc/nginx/conf.d/default.conf:ro", ' + mount + ']')
override_path.write_text(override)

current.parent.mkdir(parents=True, exist_ok=True)
if current.exists(): shutil.rmtree(current)
shutil.move(str(source), str(current))
shutil.rmtree(stage, ignore_errors=True)
for path in current.rglob("*"):
    os.chmod(path, 0o755 if path.is_dir() else 0o644)
os.chmod(current, 0o755)

# Secrets arrive only on SSH stdin, never in argv or shell history. Preserve all
# existing backend settings and retain an existing SePay token when input is blank.
values = {}
if DATA.get("accountNo"):
    values["SEPAY_SANDBOX_ACCOUNT_NO"] = DATA["accountNo"]
token = DATA.get("sepayToken", "")
lines = env.read_text().splitlines() if env.exists() else []
existing = {}
for line in lines:
    if "=" in line and not line.lstrip().startswith("#"):
        key, value = line.split("=", 1); existing[key] = value
if not existing.get("BANK_DEMO_KEY"):
    values["BANK_DEMO_KEY"] = secrets.token_hex(6)
if token:
    values["SEPAY_SANDBOX_TOKEN"] = token
keys = set(values)
lines = [line for line in lines if not ("=" in line and line.split("=", 1)[0] in keys)]
lines.extend(key + "=" + value for key, value in values.items())
env.write_text("\n".join(lines) + "\n")
os.chmod(env, 0o600)

import subprocess
try:
    subprocess.run(["sudo", "-n", "docker", "compose", "exec", "-T", "edge", "nginx", "-t"], cwd=ROOT, check=True)
    subprocess.run(["sudo", "-n", "docker", "compose", "up", "-d", "--build", "--no-deps", "edge", "api"], cwd=ROOT, check=True)
except Exception:
    shutil.copy2(backup / "edge.conf", edge_path)
    shutil.copy2(backup / "compose.override.yaml", override_path)
    if (backup / "backend.env").exists(): shutil.copy2(backup / "backend.env", env); os.chmod(env, 0o600)
    if current.exists(): shutil.rmtree(current)
    if (backup / "bank-web").exists(): shutil.copytree(backup / "bank-web", current)
    subprocess.run(["sudo", "-n", "docker", "compose", "up", "-d", "--build", "--no-deps", "edge", "api"], cwd=ROOT, check=False)
    raise
print("Bank site deployed. Backup: " + str(backup))
'@

try {
    if (-not $Rollback) {
        $remoteStagePath = "dacn-clinic/$stage"
        & scp -i $KeyPath -r $bankDir "${HostName}:$remoteStagePath"
        if ($LASTEXITCODE -ne 0) { throw 'SCP upload failed.' }
    }

    Set-Content -LiteralPath $remotePy -Value $remoteScript -Encoding utf8
    & scp -i $KeyPath $remotePy "${HostName}:/tmp/bank-deploy-$id.py"
    if ($LASTEXITCODE -ne 0) { throw 'Could not copy the deployment helper.' }

    $token = ''
    if (-not $Rollback) {
        if ($UseLocalEnv) {
            $localEnv = Join-Path $repo 'backend/.env'
            if (Test-Path $localEnv -PathType Leaf) {
                $token = (& node "--env-file=$localEnv" -e 'process.stdout.write(process.env.SEPAY_SANDBOX_TOKEN || "")')
                if ($LASTEXITCODE -ne 0) { throw 'Could not read SEPAY_SANDBOX_TOKEN from backend/.env.' }
            }
        } else {
            $secureToken = Read-Host 'Optional SePay sandbox token (press Enter to keep the server value)' -AsSecureString
            if ($secureToken.Length -gt 0) {
                $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureToken)
                try { $token = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr) }
                finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
            }
        }
    }
    $payload = @{ mode = $(if ($Rollback) { 'rollback' } else { 'deploy' }); stage = $stage; accountNo = $SandboxAccountNo; sepayToken = $token } | ConvertTo-Json -Compress
    $payload | & ssh -i $KeyPath -o BatchMode=yes $HostName "python3 /tmp/bank-deploy-$id.py"
    if ($LASTEXITCODE -ne 0) { throw 'Remote deployment/rollback failed. Inspect the server and backup before retrying.' }
}
finally {
    Remove-Item -LiteralPath $remotePy -Force -ErrorAction SilentlyContinue
    $token = $null
}
